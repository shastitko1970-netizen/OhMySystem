"""Exercise the actual Windows DLL on a public sample without microphone access."""
import ctypes as c
import hashlib
import pathlib
import sys
import time
import wave

work = pathlib.Path(__file__).resolve().parents[1] / ".tools" / "voice59"
sample = work / "jfk.wav"
stage = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else work / "dist"
assert hashlib.sha256(sample.read_bytes()).hexdigest() == (
    "59dfb9a4acb36fe2a2affc14bacbee2920ff435cb13cc314a08c13f66ba7860e"
)
with wave.open(str(sample)) as f:
    assert (f.getnchannels(), f.getframerate(), f.getsampwidth()) == (1, 16000, 2)
    raw = f.readframes(f.getnframes())

lib = c.CDLL(str(stage / "island_voice.dll"))
lib.island_voice_init.argtypes = [c.c_wchar_p]
lib.island_voice_start.argtypes = [c.c_char_p]
lib.island_voice_push.argtypes = [c.c_void_p, c.c_size_t]
lib.island_voice_text.restype = c.c_char_p


def read():
    return lib.island_voice_text().decode("utf-8")


assert lib.island_voice_init(str(work / "nonexisting")) == -2
assert lib.island_voice_finish() == -4
start = time.perf_counter()
assert lib.island_voice_init(str(stage)) == 0
print(f"Load: {time.perf_counter()-start:.3f}s")
try:
    assert lib.island_voice_start(b"de") == -1
    assert lib.island_voice_start(b"ru") == 0
    assert lib.island_voice_start(b"ru") == -4
    assert lib.island_voice_push(None, 1) == -1
    assert lib.island_voice_push(bytes(32000), 16000) == 0
    assert lib.island_voice_finish() == 0
    assert not read()
    assert lib.island_voice_start(b"uk") == 0
    assert lib.island_voice_cancel() == 0
    assert not read()
    for lang in (b"en", b"", b"ru-en", b"uk-en"):
        start = time.perf_counter()
        assert lib.island_voice_start(lang) == 0
        partials = set()
        for pos in range(0, len(raw), 3840):
            block = raw[pos:pos + 3840]
            assert lib.island_voice_push(block, len(block) // 2) == 0
            if read():
                partials.add(read())
        assert len(partials) >= 2
        stop = time.perf_counter()
        assert lib.island_voice_finish() == 0
        end = time.perf_counter()
        text = read()
        print(f"{lang or b'auto'}: {len(partials)} partials, "
              f"{end-start:.3f}s total, {end-stop:.3f}s finalization. {text}")
        # Check the last clause too. A partial transcript can contain both
        # "ask" and "country" while missing the end of the recording.
        assert text.lower().count("ask") >= 2
        assert text.lower().rstrip(".!? ").endswith("do for your country")
        assert lib.island_voice_cancel() == 0
        assert not read()
finally:
    assert lib.island_voice_shutdown() == 0
