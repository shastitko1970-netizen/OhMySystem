//! Windows bridge. One owner thread calls the ABI, copies UTF-8 immediately,
//! and calls shutdown before unloading this DLL. No filesystem writes.
use std::{
    ffi::{CStr, CString, OsString, c_char},
    os::windows::ffi::OsStringExt,
    panic::{AssertUnwindSafe, catch_unwind},
    path::PathBuf,
    sync::{
        Mutex,
        mpsc::{Receiver, SyncSender, sync_channel},
    },
    thread::{self, JoinHandle},
};
use tinyasr::{Event, Files, Models, Options, Session, Word};

const ARG: i32 = -1;
const IO: i32 = -2;
const MODEL: i32 = -3;
const STATE: i32 = -4;
const FAILURE: i32 = -5;
const LIMIT: i32 = -6;
const RATE: usize = tinyasr::SAMPLE_RATE as usize;
type Reply = Result<CString, i32>;

enum Request {
    Start(String),
    Audio(Vec<f32>),
    Finish,
    Cancel,
}

#[derive(Default)]
struct Transcript {
    committed: String,
    partial: String,
}

fn append(out: &mut String, words: impl Iterator<Item = Word>) {
    for w in words {
        if !w.join && !out.is_empty() && !w.text.is_empty() {
            out.push(' ');
        }
        out.push_str(&w.text);
    }
}

impl Transcript {
    fn apply(&mut self, events: Vec<Event>) -> Reply {
        for event in events {
            match event {
                Event::Commit(words) => {
                    self.partial.clear();
                    append(&mut self.committed, words.into_iter());
                }
                Event::Partial { open, tail } => {
                    self.partial.clear();
                    append(&mut self.partial, open.into_iter().chain(tail));
                }
                _ => {}
            }
        }
        let mut text = self.committed.clone();
        if !text.is_empty() && !self.partial.is_empty() {
            text.push(' ');
        }
        text.push_str(&self.partial);
        CString::new(text).map_err(|_| FAILURE)
    }
}

fn load(path: PathBuf) -> Result<Models, i32> {
    let read = |name: &str, max| {
        let file = path.join(name);
        let len = file.metadata().map_err(|_| IO)?.len();
        if !(1..=max).contains(&len) {
            return Err(MODEL);
        }
        std::fs::read(file).map_err(|_| IO)
    };
    let asr = read("en-ru-uk.tzf", 64 << 20)?;
    let vad = read("silero_vad.onnx", 4 << 20)?;
    let mut models = Models::load(Files {
        asr: &asr,
        vad: &vad,
    })
    .map_err(|_| MODEL)?;
    if !["ru", "en", "uk"]
        .iter()
        .all(|lang| models.langs().contains(lang))
    {
        return Err(MODEL);
    }
    // Auto runs a full pass for each supported language. Parallelize the
    // independent matrix rows while leaving CPU headroom for the desktop.
    let cpus = thread::available_parallelism().map_or(1, usize::from);
    models.set_threads((cpus / 2).clamp(1, 4));
    Ok(models)
}

// Keep the borrowed Session and its Models on the same stack. The rendezvous
// channel bounds memory to one submitted block; no raw pointers cross threads.
fn serve(path: PathBuf, rx: Receiver<Request>, tx: SyncSender<Reply>) {
    let models = match load(path) {
        Ok(m) => m,
        Err(e) => {
            let _ = tx.send(Err(e));
            return;
        }
    };
    if tx.send(Ok(CString::default())).is_err() {
        return;
    }
    let mut session = None;
    let mut transcript = Transcript::default();
    let mut samples = 0;
    for request in rx {
        let result = match request {
            Request::Start(lang) if session.is_none() => {
                let allowed = match lang.as_str() {
                    "" => vec![],
                    "ru-en" => vec!["ru", "en"],
                    "uk-en" => vec!["uk", "en"],
                    single => vec![single],
                };
                let mut options = Options::default();
                if let Some(start) = lang.strip_suffix("-en") {
                    options.start_lang = start.into();
                }
                session = Some(Session::new(&models, &allowed, options));
                transcript = Transcript::default();
                samples = 0;
                Ok(CString::default())
            }
            Request::Cancel => {
                session = None;
                transcript = Transcript::default();
                Ok(CString::default())
            }
            Request::Audio(pcm) if session.is_some() => {
                samples += pcm.len();
                if samples > RATE * 360 {
                    Err(LIMIT)
                } else {
                    transcript.apply(session.as_mut().unwrap().push(&pcm))
                }
            }
            Request::Finish if session.is_some() => {
                let result = transcript.apply(session.take().unwrap().finish());
                transcript = Transcript::default();
                result
            }
            _ => Err(STATE),
        };
        if tx.send(result).is_err() {
            break;
        }
    }
}

struct Engine {
    input: SyncSender<Request>,
    output: Receiver<Reply>,
    handle: JoinHandle<()>,
    text: CString,
}
static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

fn invoke(f: impl FnOnce(&mut Option<Engine>) -> Result<(), i32>) -> i32 {
    match catch_unwind(AssertUnwindSafe(|| {
        let mut engine = ENGINE.lock().map_err(|_| FAILURE)?;
        f(&mut engine)
    })) {
        Ok(Ok(())) => 0,
        Ok(Err(code)) => code,
        Err(_) => FAILURE,
    }
}

fn command(req: Request) -> i32 {
    invoke(|slot| {
        let client = slot.as_mut().ok_or(STATE)?;
        client.text = CString::default();
        client.input.send(req).map_err(|_| FAILURE)?;
        client.text = client.output.recv().map_err(|_| FAILURE)??;
        Ok(())
    })
}

/// # Safety
/// Pass a readable, NUL-terminated UTF-16 directory path.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn island_voice_init(directory: *const u16) -> i32 {
    invoke(|slot| {
        if slot.is_some() {
            return Ok(());
        }
        if directory.is_null() {
            return Err(ARG);
        }
        let n = (0..32768)
            .find(|i| unsafe { *directory.add(*i) } == 0)
            .ok_or(ARG)?;
        if n == 0 {
            return Err(ARG);
        }
        let path = PathBuf::from(OsString::from_wide(unsafe {
            std::slice::from_raw_parts(directory, n)
        }));
        let (input, rx) = sync_channel(0);
        let (tx, output) = sync_channel(0);
        let handle = thread::Builder::new()
            .name("island-asr".into())
            .stack_size(8 << 20)
            .spawn(move || serve(path, rx, tx))
            .map_err(|_| FAILURE)?;
        if let Err(code) = output.recv().unwrap_or(Err(FAILURE)) {
            let _ = handle.join();
            return Err(code);
        }
        *slot = Some(Engine {
            input,
            output,
            handle,
            text: CString::default(),
        });
        Ok(())
    })
}

/// # Safety
/// Pass a readable NUL-terminated UTF-8 language code, "ru-en", "uk-en" or an empty string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn island_voice_start(lang: *const c_char) -> i32 {
    if lang.is_null() {
        return ARG;
    }
    match unsafe { CStr::from_ptr(lang) }.to_str() {
        Ok(s @ ("" | "ru" | "uk" | "en" | "ru-en" | "uk-en")) => command(Request::Start(s.into())),
        _ => ARG,
    }
}

/// # Safety
/// pcm must point to samples initialized, aligned mono i16 values at 16 kHz.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn island_voice_push(pcm: *const i16, samples: usize) -> i32 {
    if pcm.is_null() || !(1..=RATE).contains(&samples) {
        return ARG;
    }
    let data = unsafe { std::slice::from_raw_parts(pcm, samples) };
    command(Request::Audio(
        data.iter().map(|&v| f32::from(v) / 32768.).collect(),
    ))
}

#[unsafe(no_mangle)]
pub extern "C" fn island_voice_finish() -> i32 {
    command(Request::Finish)
}
#[unsafe(no_mangle)]
pub extern "C" fn island_voice_cancel() -> i32 {
    command(Request::Cancel)
}

/// Valid until the next call on this single-owner ABI. Never free the pointer.
#[unsafe(no_mangle)]
pub extern "C" fn island_voice_text() -> *const c_char {
    ENGINE
        .lock()
        .ok()
        .and_then(|s| s.as_ref().map(|c| c.text.as_ptr()))
        .unwrap_or(c"".as_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn island_voice_shutdown() -> i32 {
    invoke(|slot| {
        if let Some(engine) = slot.take() {
            drop(engine.input);
            drop(engine.output);
            engine.handle.join().map_err(|_| FAILURE)?;
        }
        Ok(())
    })
}
