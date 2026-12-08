#include "clipboard_bridge.h"
#include "codex_paste.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <wincodec.h>
#include <winrt/base.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;
using Bytes = std::vector<uint8_t>;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;
constexpr UINT kCompleted = WM_APP + 61;
constexpr UINT_PTR kPollClipboard = WM_APP + 62;
constexpr UINT_PTR kAwaitFocus = WM_APP + 63;
constexpr size_t kMaxText = 4 * 1024 * 1024;
constexpr size_t kMaxPng = 16 * 1024 * 1024;
constexpr size_t kMaxPixels = 16 * 1024 * 1024;
constexpr size_t kMaxPaths = 100;
constexpr size_t kPathBudget = 256 * 1024;

template <class T>
const T* Field(const Map& map, const char* key) {
  auto it = map.find(Value(key));
  return it == map.end() ? nullptr : std::get_if<T>(&it->second);
}

class ClipboardLock {
 public:
  explicit ClipboardLock(HWND window) : held_(OpenClipboard(window) != FALSE) {}
  ~ClipboardLock() { if (held_) CloseClipboard(); }
  explicit operator bool() const { return held_; }
 private:
  bool held_;
};

class LockedMemory {
 public:
  explicit LockedMemory(HGLOBAL handle)
      : handle_(handle), data_(handle ? GlobalLock(handle) : nullptr) {}
  ~LockedMemory() { if (data_) GlobalUnlock(handle_); }
  const void* data() const { return data_; }
  size_t size() const { return data_ ? GlobalSize(handle_) : 0; }
 private:
  HGLOBAL handle_;
  void* data_;
};

std::wstring Application(DWORD pid, bool require_unelevated = false) {
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return {};
  wchar_t path[32768];
  DWORD size = ARRAYSIZE(path);
  bool ok = QueryFullProcessImageNameW(process, 0, path, &size) != FALSE;
  if (ok && require_unelevated) {
    HANDLE token = nullptr;
    TOKEN_ELEVATION elevation{};
    DWORD returned = 0;
    ok = OpenProcessToken(process, TOKEN_QUERY, &token) &&
         GetTokenInformation(token, TokenElevation, &elevation,
                             sizeof(elevation), &returned) &&
         !elevation.TokenIsElevated;
    if (token) CloseHandle(token);
  }
  CloseHandle(process);
  if (!ok) return {};
  const wchar_t* last = wcsrchr(path, L'\\');
  return last ? last + 1 : path;
}

bool Excluded(const std::wstring& source) {
  for (const auto* app : {L"1Password.exe", L"1Password-BrowserSupport.exe",
                          L"KeePass.exe", L"KeePassXC.exe", L"Bitwarden.exe",
                          L"Dashlane.exe", L"LastPass.exe", L"ProtonPass.exe",
                          L"Enpass.exe", L"NordPass.exe", L"Keeper.exe"}) {
    if (_wcsicmp(source.c_str(), app) == 0) return true;
  }
  // Check the producers' opt-out formats *before* asking for a payload.
  for (const auto* name : {L"ExcludeClipboardContentFromMonitorProcessing",
                           L"Clipboard Viewer Ignore", L"ClipboardManagerIgnore",
                           L"org.nspasteboard.ConcealedType",
                           L"application/x-keepassxc", L"CF_CLIPBOARD_VIEWER_IGNORE"}) {
    if (IsClipboardFormatAvailable(RegisterClipboardFormatW(name))) return true;
  }
  for (const auto* name : {L"CanIncludeInClipboardHistory", L"CanUploadToCloudClipboard"}) {
    const UINT format = RegisterClipboardFormatW(name);
    if (!IsClipboardFormatAvailable(format)) continue;
    LockedMemory flag(GetClipboardData(format));
    if (flag.size() < sizeof(DWORD) ||
        *static_cast<const DWORD*>(flag.data()) == 0) return true;
  }
  return false;
}

bool LocalPath(const std::wstring& path) {
  if (path.size() < 3 || path.size() > 32767 || path[1] != L':' ||
      path[2] != L'\\' || path.find(L'\0') != std::wstring::npos ||
      path.find_first_of(L":/", 2) != std::wstring::npos ||
      !((path[0] >= L'A' && path[0] <= L'Z') ||
        (path[0] >= L'a' && path[0] <= L'z'))) return false;
  const UINT drive = GetDriveTypeW(path.substr(0, 3).c_str());
  return drive == DRIVE_FIXED || drive == DRIVE_REMOVABLE || drive == DRIVE_RAMDISK;
}

bool Dimensions(UINT w, UINT h) {
  return w && h && w <= 16384 && h <= 16384 &&
         static_cast<uint64_t>(w) * h <= kMaxPixels;
}

// Windows clipboard bitmaps have no BITMAPFILEHEADER. Reconstruct only the
// missing header and let WIC deal with row padding, masks and orientation.
bool AsBmp(Bytes& bytes) {
  if (bytes.size() < sizeof(BITMAPINFOHEADER)) return false;
  BITMAPINFOHEADER info{};
  std::memcpy(&info, bytes.data(), sizeof(info));
  if ((info.biSize != sizeof(info) && info.biSize != sizeof(BITMAPV4HEADER) &&
       info.biSize != sizeof(BITMAPV5HEADER)) || info.biPlanes != 1 ||
      info.biWidth <= 0 || info.biHeight == LONG_MIN ||
      !Dimensions(info.biWidth, std::abs(info.biHeight)) ||
      (info.biCompression != BI_RGB && info.biCompression != BI_BITFIELDS) ||
      info.biBitCount == 0 || info.biBitCount > 32) return false;
  size_t offset = info.biSize;
  if (info.biSize == sizeof(info) && info.biCompression == BI_BITFIELDS)
    offset += 3 * sizeof(DWORD);
  const DWORD palette = info.biClrUsed ? info.biClrUsed :
      (info.biBitCount <= 8 ? 1u << info.biBitCount : 0u);
  if (palette > 65536) return false;
  offset += sizeof(RGBQUAD) * palette;
  const size_t stride = ((static_cast<size_t>(info.biWidth) * info.biBitCount + 31) / 32) * 4;
  if (offset + stride * std::abs(info.biHeight) > bytes.size()) return false;
  BITMAPFILEHEADER file{};
  file.bfType = 0x4d42;
  file.bfSize = static_cast<DWORD>(sizeof(file) + bytes.size());
  file.bfOffBits = static_cast<DWORD>(sizeof(file) + offset);
  bytes.insert(bytes.begin(), sizeof(file), 0);
  std::memcpy(bytes.data(), &file, sizeof(file));
  return true;
}

struct Image {
  UINT width = 0, height = 0;
  Bytes pixels;
};

Image Decode(IWICImagingFactory* factory, Bytes& bytes, bool png) {
  if (bytes.empty() || (png && bytes.size() > kMaxPng) ||
      (!png && !AsBmp(bytes))) return {};
  ComPtr<IWICStream> stream;
  ComPtr<IWICBitmapDecoder> decoder;
  ComPtr<IWICBitmapFrameDecode> frame;
  ComPtr<IWICFormatConverter> converter;
  Image image;
  if (FAILED(factory->CreateStream(&stream)) ||
      FAILED(stream->InitializeFromMemory(bytes.data(), static_cast<DWORD>(bytes.size()))) ||
      FAILED(factory->CreateDecoder(png ? GUID_ContainerFormatPng : GUID_ContainerFormatBmp,
                                    &GUID_VendorMicrosoft, &decoder)) ||
      FAILED(decoder->Initialize(stream.Get(), WICDecodeMetadataCacheOnDemand)) ||
      FAILED(decoder->GetFrame(0, &frame)) ||
      FAILED(frame->GetSize(&image.width, &image.height)) ||
      !Dimensions(image.width, image.height) ||
      FAILED(factory->CreateFormatConverter(&converter)) ||
      FAILED(converter->Initialize(frame.Get(), GUID_WICPixelFormat32bppBGRA,
                                   WICBitmapDitherTypeNone, nullptr, 0,
                                   WICBitmapPaletteTypeCustom))) return {};
  image.pixels.resize(static_cast<size_t>(image.width) * image.height * 4);
  if (FAILED(converter->CopyPixels(nullptr, image.width * 4,
                                  static_cast<UINT>(image.pixels.size()),
                                  image.pixels.data()))) return {};
  return image;
}

Bytes Encode(IWICImagingFactory* factory, Image& image) {
  if (image.pixels.empty()) return {};
  ComPtr<IStream> stream;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  WICPixelFormatGUID fmt = GUID_WICPixelFormat32bppBGRA;
  STATSTG stat{};
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) ||
      FAILED(factory->CreateEncoder(GUID_ContainerFormatPng, &GUID_VendorMicrosoft, &encoder)) ||
      FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache)) ||
      FAILED(encoder->CreateNewFrame(&frame, nullptr)) ||
      FAILED(frame->Initialize(nullptr)) ||
      FAILED(frame->SetSize(image.width, image.height)) ||
      FAILED(frame->SetPixelFormat(&fmt)) || fmt != GUID_WICPixelFormat32bppBGRA ||
      FAILED(frame->WritePixels(image.height, 4 * image.width,
                                 static_cast<UINT>(image.pixels.size()), image.pixels.data())) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit()) ||
      FAILED(stream->Stat(&stat, STATFLAG_NONAME)) ||
      !stat.cbSize.QuadPart || stat.cbSize.QuadPart > kMaxPng ||
      FAILED(stream->Seek({}, STREAM_SEEK_SET, nullptr))) return {};
  Bytes result(stat.cbSize.LowPart);
  ULONG read = 0;
  if (FAILED(stream->Read(result.data(), stat.cbSize.LowPart, &read)) ||
      read != stat.cbSize.LowPart) return {};
  return result;
}

struct Snapshot {
  Map item;
  Bytes encoded;
  bool png = false;
};

// Windows Forms and some GDI applications publish CF_BITMAP only. Its handle
// is an HBITMAP owned by the clipboard, not a moveable global memory block.
// Copy pixels while the clipboard is open; never retain or delete the handle.
Bytes BitmapDib(HBITMAP bitmap) {
  BITMAP object{};
  if (!bitmap || GetObjectW(bitmap, sizeof(object), &object) != sizeof(object) ||
      object.bmWidth <= 0 || object.bmHeight <= 0 ||
      !Dimensions(object.bmWidth, object.bmHeight)) return {};
  BITMAPINFO info{};
  auto& header = info.bmiHeader;
  header.biSize = sizeof(header);
  header.biWidth = object.bmWidth;
  header.biHeight = -object.bmHeight;
  header.biPlanes = 1;
  header.biBitCount = 32;
  header.biCompression = BI_RGB;
  header.biSizeImage = 4u * object.bmWidth * object.bmHeight;
  Bytes result(sizeof(header) + header.biSizeImage);
  HDC dc = CreateCompatibleDC(nullptr);
  if (!dc) return {};
  const int lines = GetDIBits(dc, bitmap, 0, object.bmHeight,
                              result.data() + sizeof(header), &info, DIB_RGB_COLORS);
  DeleteDC(dc);
  if (lines != object.bmHeight) return {};
  std::memcpy(result.data(), &header, sizeof(header));
  return result;
}

List FilePaths(HDROP drop) {
  if (!drop || GlobalSize(drop) < sizeof(DROPFILES) ||
      GlobalSize(drop) > 2 * kPathBudget + sizeof(DROPFILES)) return {};
  const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  if (!count || count > kMaxPaths) return {};
  List paths;
  for (UINT i = 0; i < count; ++i) {
    const UINT n = DragQueryFileW(drop, i, nullptr, 0);
    if (!n || n > 32767) return {};
    std::wstring path(n + 1, L'\0');
    if (DragQueryFileW(drop, i, path.data(), n + 1) != n) return {};
    path.resize(n);
    if (!LocalPath(path)) return {};
    paths.emplace_back(winrt::to_string(path));
  }
  return paths;
}

std::string Utf8Text(const LockedMemory& data) {
  if (!data.size()) return {};
  const auto* begin = static_cast<const char*>(data.data());
  const size_t limit = std::min(data.size(), 4 * kMaxText + 1);
  const auto* end = std::find(begin, begin + limit, '\0');
  if (end - begin >= 3 && !std::memcmp(begin, "\xef\xbb\xbf", 3)) begin += 3;
  if (end == begin || static_cast<size_t>(end - begin) > 4 * kMaxText) return {};
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, begin,
                                         static_cast<int>(end - begin), nullptr, 0);
  if (length <= 0 || static_cast<size_t>(length) > kMaxText) return {};
  return std::string(begin, end);
}

Snapshot ReadOpenClipboard(bool& retry) {
  retry = false;
  DWORD pid = 0;
  const HWND producer = GetClipboardOwner();
  if (producer) GetWindowThreadProcessId(producer, &pid);
  if (pid == GetCurrentProcessId()) return {};
  const std::wstring app = pid ? Application(pid) : L"";
  if ((pid && app.empty()) || Excluded(app)) return {};
  Snapshot result;
  auto& item = result.item;
  item[Value("source")] = Value(winrt::to_string(app));
  if (IsClipboardFormatAvailable(CF_HDROP)) {
    const auto drop = static_cast<HDROP>(GetClipboardData(CF_HDROP));
    auto paths = FilePaths(drop);
    if (!paths.empty()) {
      item[Value("kind")] = Value("files");
      item[Value("paths")] = Value(std::move(paths));
      return result;
    }
    retry = !drop;
  }
  const UINT png = RegisterClipboardFormatW(L"PNG");
  const UINT mime_png = RegisterClipboardFormatW(L"image/png");
  // Windows can synthesize DIBs from bitmaps and vice versa. Prefer whichever
  // format the producer actually advertised first, after lossless PNG.
  UINT first = 0;
  while ((first = EnumClipboardFormats(first)) != 0) {
    if (first == CF_BITMAP || first == CF_DIB || first == CF_DIBV5) break;
  }
  for (const UINT fmt : {png, mime_png, first, UINT(CF_DIB), UINT(CF_DIBV5), UINT(CF_BITMAP)}) {
    if (!fmt || !IsClipboardFormatAvailable(fmt)) continue;
    if (fmt == CF_BITMAP) {
      result.encoded = BitmapDib(static_cast<HBITMAP>(GetClipboardData(CF_BITMAP)));
      if (result.encoded.empty()) {
        retry = true;
        continue;
      }
      return result;
    }
    LockedMemory data(GetClipboardData(fmt));
    if (!data.size()) { retry = true; continue; }
    const bool is_png = fmt == png || fmt == mime_png;
    if (data.size() > (is_png ? kMaxPng : 4 * kMaxPixels + 262144)) continue;
    const auto* begin = static_cast<const uint8_t*>(data.data());
    if (is_png && (data.size() < 8 || std::memcmp(begin, "\x89PNG\r\n\x1a\n", 8)))
      continue;
    result.encoded.assign(begin, begin + data.size());
    result.png = is_png;
    return result;
  }
  if (IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    LockedMemory data(GetClipboardData(CF_UNICODETEXT));
    if (data.size() >= sizeof(wchar_t)) {
      const auto* text = static_cast<const wchar_t*>(data.data());
      const size_t limit = std::min(data.size() / sizeof(wchar_t), kMaxText + 1);
      const auto* end = std::find(text, text + limit, L'\0');
      if (end == text + limit) return {};
      if (end != text) {
        item[Value("kind")] = Value("text");
        item[Value("text")] = Value(winrt::to_string(std::wstring_view(text, end - text)));
        return result;
      }
    }
    retry = true;
  }
  for (const auto* name : {L"text/plain;charset=utf-8", L"text/plain",
                           L"HTML Format", L"text/html"}) {
    const UINT format = RegisterClipboardFormatW(name);
    if (!format || !IsClipboardFormatAvailable(format)) continue;
    LockedMemory data(GetClipboardData(format));
    auto text = Utf8Text(data);
    if (text.empty()) {
      if (!data.size() || !*static_cast<const char*>(data.data())) retry = true;
      continue;
    }
    const bool html = !wcscmp(name, L"HTML Format") || !wcscmp(name, L"text/html");
    item[Value("kind")] = Value(html ? "html" : "text");
    item[Value("text")] = Value(std::move(text));
    return result;
  }
  return {};
}

ComPtr<IWICImagingFactory> Factory() {
  ComPtr<IWICImagingFactory> factory;
  winrt::check_hresult(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                       CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)));
  return factory;
}

struct Block {
  UINT format;
  HGLOBAL memory;
  Block(UINT id, const void* data, size_t size, size_t prefix = 0)
      : format(id), memory(id ? GlobalAlloc(GHND, size + prefix) : nullptr) {
    if (memory) {
      if (void* raw = GlobalLock(memory)) {
        std::memcpy(static_cast<uint8_t*>(raw) + prefix, data, size);
        GlobalUnlock(memory);
      } else {
        GlobalFree(memory);
        memory = nullptr;
      }
    }
  }
  Block(const Block&) = delete;
  Block& operator=(const Block&) = delete;
  ~Block() { if (memory) GlobalFree(memory); }
  bool Publish() {
    if (!SetClipboardData(format, memory)) return false;
    memory = nullptr;
    return true;
  }
};
using Output = std::deque<Block>;

// Prepare the entire selection before touching the user's current clipboard.
bool Prepare(const Map& item, Output& out) {
  if (const auto* files = Field<List>(item, "paths"); files && !files->empty()) {
    if (files->size() > kMaxPaths) return false;
    std::wstring names;
    for (const auto& value : *files) {
      const auto* utf8 = std::get_if<std::string>(&value);
      if (!utf8 || utf8->size() > 4 * 32767) return false;
      const std::wstring path(winrt::to_hstring(*utf8));
      if (!LocalPath(path) || names.size() + path.size() + 2 > kPathBudget ||
          GetFileAttributesW(path.c_str()) == INVALID_FILE_ATTRIBUTES) return false;
      names.append(path);
      names.push_back(0);
    }
    out.emplace_back(CF_HDROP, names.c_str(), (names.size() + 1) * sizeof(wchar_t),
                     sizeof(DROPFILES));
    if (!out.front().memory) return false;
    auto* header = static_cast<DROPFILES*>(GlobalLock(out.front().memory));
    if (!header) return false;
    header->pFiles = sizeof(DROPFILES);
    header->fWide = TRUE;
    GlobalUnlock(out.front().memory);
    const DWORD effect = DROPEFFECT_COPY;
    out.emplace_back(RegisterClipboardFormatW(CFSTR_PREFERREDDROPEFFECT),
                     &effect, sizeof(effect));
  } else if (const auto* bytes = Field<Bytes>(item, "bytes"); bytes && !bytes->empty()) {
    if (bytes->size() > kMaxPng) return false;
    auto factory = Factory();
    auto png = *bytes;
    auto image = Decode(factory.Get(), png, true);
    if (image.pixels.empty()) return false;
    out.emplace_back(RegisterClipboardFormatW(L"PNG"), png.data(), png.size());
    // Provide a DIB as well for editors that do not understand the PNG format.
    out.emplace_back(CF_DIB, image.pixels.data(), image.pixels.size(), sizeof(BITMAPINFOHEADER));
    if (!out.back().memory) return false;
    auto* dib = static_cast<BITMAPINFOHEADER*>(GlobalLock(out.back().memory));
    if (!dib) return false;
    dib->biSize = sizeof(*dib);
    dib->biWidth = static_cast<LONG>(image.width);
    dib->biHeight = -static_cast<LONG>(image.height);
    dib->biPlanes = 1;
    dib->biBitCount = 32;
    dib->biSizeImage = static_cast<DWORD>(image.pixels.size());
    GlobalUnlock(out.back().memory);
  } else {
    const auto* text = Field<std::string>(item, "text");
    if (!text || text->empty() || text->size() > kMaxText * 4 ||
        text->find('\0') != std::string::npos) return false;
    auto wide = winrt::to_hstring(*text);
    if (wide.size() > kMaxText) return false;
    out.emplace_back(CF_UNICODETEXT, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t));
  }
  return std::all_of(out.begin(), out.end(), [](const Block& b) { return b.memory; });
}

bool ModifiersHeld() {
  for (const int key : {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN, 0x56})
    if (GetAsyncKeyState(key) & 0x8000) return true;
  return false;
}

// VK_PACKET sends UTF-16 code units independently of the keyboard layout, including
// surrogate pairs. Never synthesize a physical Enter or Tab from speech.
std::vector<INPUT> VoiceInput(const std::wstring& text) {
  std::vector<INPUT> keys(text.size() * 2);
  size_t index = 0;
  for (wchar_t ch : text) {
    INPUT down{};
    down.type = INPUT_KEYBOARD;
    down.ki.wScan = ch < L' ' || ch == 0x7f ? L' ' : ch;
    down.ki.dwFlags = KEYEVENTF_UNICODE;
    keys[index++] = down;
    down.ki.dwFlags |= KEYEVENTF_KEYUP;
    keys[index++] = down;
  }
  return keys;
}

struct Target {
  HWND window = nullptr;
  HWND focus = nullptr;
  DWORD pid = 0;
  DWORD thread = 0;

  bool Valid() const {
    DWORD current = 0;
    return window && thread && focus && IsWindowVisible(window) &&
           IsWindowEnabled(window) && !IsIconic(window) &&
           GetWindowThreadProcessId(window, &current) == thread && current == pid &&
           IsWindow(focus) && GetAncestor(focus, GA_ROOT) == window;
  }

  bool Activate(HWND owner, DWORD sequence) const {
    const HWND foreground = GetForegroundWindow();
    if (!sequence || (foreground != owner && foreground != window) || !Valid() ||
        Application(pid, true).empty() || GetClipboardSequenceNumber() != sequence ||
        GetForegroundWindow() != foreground) return false;
    return foreground == window || SetForegroundWindow(window);
  }

  bool Focused() const {
    if (!Valid() || Application(pid, true).empty()) return false;
    GUITHREADINFO info{sizeof(GUITHREADINFO)};
    return GetGUIThreadInfo(thread, &info) && info.hwndFocus == focus &&
           info.hwndActive == window && GetForegroundWindow() == window;
  }

  bool Paste(DWORD sequence) const {
    if (!Focused() || ModifiersHeld()) return false;
    INPUT keys[4]{};
    for (int i = 0; i < 4; ++i) {
      keys[i].type = INPUT_KEYBOARD;
      keys[i].ki.wVk = i == 0 || i == 3 ? VK_CONTROL : 'V';
      keys[i].ki.dwFlags = i >= 2 ? KEYEVENTF_KEYUP : 0;
    }
    return sequence == GetClipboardSequenceNumber() && GetForegroundWindow() == window &&
           SendInput(4, keys, sizeof(INPUT)) == 4;
  }
};

struct Work {
  DWORD sequence = 0;
  uint64_t generation = 0;
  bool writing = false;
  bool paste = false;
  Target target;
  Map item;
  Output out;
};

struct Mailbox {
  HWND owner;
  std::mutex mutex;
  std::atomic<uint64_t> generation = 0;
  std::deque<std::unique_ptr<Work>> ready;
};

// A thread-pool thread can arrive without an existing COM apartment.
struct WorkerApartment {
  const HRESULT status = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  ~WorkerApartment() { if (SUCCEEDED(status)) CoUninitialize(); }
};

Map Capture(Mailbox& box, Work& job) {
  // Give the producer a chance to flush delayed OLE formats before opening.
  Sleep(25);
  Snapshot snapshot;
  for (int i = 0; i < 5; ++i) {
    if (box.generation != job.generation || GetClipboardSequenceNumber() != job.sequence)
      return {};
    {
      ClipboardLock lock(nullptr);
      if (lock) {
        if (box.generation != job.generation || GetClipboardSequenceNumber() != job.sequence)
          return {};
        bool retry = false;
        snapshot = ReadOpenClipboard(retry);
        if (!retry || !snapshot.item.empty()) break;
      }
    }
    // Delayed OLE providers may be transiently busy, especially while an
    // image is being flushed. Never sleep holding a system clipboard lock.
    if (i < 4) Sleep(20 * (i + 1));
  }
  if (snapshot.encoded.empty()) return std::move(snapshot.item);
  auto factory = Factory();
  auto image = Decode(factory.Get(), snapshot.encoded, snapshot.png);
  auto bytes = Encode(factory.Get(), image);
  if (bytes.empty()) return {};
  auto& item = snapshot.item;
  item[Value("kind")] = Value("image");
  item[Value("width")] = Value(static_cast<int>(image.width));
  item[Value("height")] = Value(static_cast<int>(image.height));
  item[Value("bytes")] = Value(std::move(bytes));
  return std::move(item);
}

// Only the mailbox crosses threads, never a Flutter object, HWND-owned pointer
// or method result. The UI thread dismisses work from earlier opt-in sessions.
winrt::fire_and_forget Run(std::shared_ptr<Mailbox> box, std::unique_ptr<Work> job) {
  try {
    co_await winrt::resume_background();
    const WorkerApartment apartment;
    if (job->writing) {
      if (!Prepare(job->item, job->out)) job->out.clear();
      job->item.clear();
    } else {
      job->item = Capture(*box, *job);
    }
  } catch (...) {
    job->item.clear();
    job->out.clear();
  }
  std::lock_guard lock(box->mutex);
  if (box->owner) {
    box->ready.push_back(std::move(job));
    PostMessage(box->owner, kCompleted, 0, 0);
  }
}
}  // namespace

struct ClipboardBridge::State {
  HWND owner;
  flutter::MethodChannel<Value> channel;
  std::shared_ptr<Mailbox> box = std::make_shared<Mailbox>();
  bool enabled = false;
  DWORD last = 0;
  DWORD pending = 0;
  unsigned captures = 0;
  Target target;
  Target voice_target;
  std::wstring voice_text;
  bool voice_copy = false;
  DWORD voice_sequence = 0;
  int voice_retries = 0;
  Reply reply;
  Target destination;
  DWORD paste_sequence = 0;
  ULONGLONG deadline = 0;

  State(flutter::BinaryMessenger* messenger, HWND window)
      : owner(window), channel(messenger, "island/clipboard",
                               &flutter::StandardMethodCodec::GetInstance()) {
    box->owner = owner;
  }

  bool Enable(bool on) {
    if (on == enabled) return true;
    if (on && !AddClipboardFormatListener(owner)) return false;
    if (on) {
      // Some delayed providers update the sequence after their notification.
      SetTimer(owner, kPollClipboard, 450, nullptr);
    } else {
      KillTimer(owner, kPollClipboard);
      RemoveClipboardFormatListener(owner);
      if (paste_sequence) Finish("copied");
    }
    enabled = on;
    ++box->generation;
    pending = 0;
    // Never read the pre-existing clipboard, including on resume.
    last = on ? GetClipboardSequenceNumber() : 0;
    return true;
  }

  void Read(DWORD seq) {
    if (captures >= 2) {
      pending = seq;
      return;
    }
    ++captures;
    auto job = std::make_unique<Work>();
    job->sequence = seq;
    job->generation = box->generation.load();
    Run(box, std::move(job));
  }

  void Finish(const char* status) {
    if (paste_sequence || !voice_text.empty()) KillTimer(owner, kAwaitFocus);
    paste_sequence = 0;
    voice_text.clear();
    auto result = std::move(reply);
    if (result) result->Success(Value(status));
  }

  void PollVoice() {
    // The mouse or hotkey can still be down when a short phrase finishes.
    // Never switch windows, steal focus, or paste into a changed control.
    if (destination.window && (!destination.Valid() ||
        GetForegroundWindow() != destination.window || GetTickCount64() > deadline)) {
      destination = {};
    }
    if (destination.window) {
      GUITHREADINFO info{sizeof(GUITHREADINFO)};
      if (!GetGUIThreadInfo(destination.thread, &info) ||
          (info.hwndActive && info.hwndActive != destination.window) ||
          (info.hwndFocus && info.hwndFocus != destination.focus)) {
        destination = {};
      } else if (!info.hwndActive || !info.hwndFocus || ModifiersHeld()) {
        return;
      }
    }
    DWORD copied = 0;
    if (voice_copy && voice_sequence == GetClipboardSequenceNumber()) {
      Block block(CF_UNICODETEXT, voice_text.c_str(),
                  (voice_text.size() + 1) * sizeof(wchar_t));
      {
        ClipboardLock lock(owner);
        if (!lock && voice_retries-- > 0) return;
        if (lock && block.memory && voice_sequence == GetClipboardSequenceNumber() &&
            EmptyClipboard() && block.Publish()) copied = GetClipboardSequenceNumber();
      }
      if (copied && GetClipboardOwner() == owner) {
        last = copied = GetClipboardSequenceNumber();
      } else {
        copied = 0;
      }
    }
    if (copied) {
      Finish(destination.Paste(copied) ? "pasted" : "copied");
      return;
    }
    // Opting out of backup must leave arbitrary clipboard formats untouched.
    // A concurrent clipboard operation must not prevent direct insertion either.
    if (!destination.window) return Finish("failed");
    // VK_PACKET cannot reliably insert line breaks into arbitrary apps.
    // Keep multiline dictation in Review when clipboard paste is unavailable.
    if (voice_text.find_first_of(L"\r\n") != std::wstring::npos)
      return Finish("failed");
    auto keys = VoiceInput(voice_text);
    const auto count = static_cast<UINT>(keys.size());
    const bool sent = destination.Focused() && !ModifiersHeld() &&
                      SendInput(count, keys.data(), sizeof(INPUT)) == count;
    Finish(sent ? (voice_copy ? "pastedOnly" : "pasted") : "failed");
  }

  void PollFocus() {
    if (!voice_text.empty()) return PollVoice();
    if (!paste_sequence) return;
    const HWND foreground = GetForegroundWindow();
    const auto& expected = target;
    if (GetTickCount64() > deadline || !destination.Valid() ||
        destination.window != expected.window || destination.focus != expected.focus ||
        destination.pid != expected.pid || destination.thread != expected.thread ||
        GetClipboardSequenceNumber() != paste_sequence || GetClipboardOwner() != owner ||
        (foreground && foreground != owner && foreground != destination.window)) {
      Finish("copied");
      return;
    }
    // Cross-thread activation is asynchronous. Wait only while Windows is
    // transferring focus. A different focused control cancels the paste.
    if (foreground != destination.window) return;
    GUITHREADINFO info{sizeof(GUITHREADINFO)};
    if (!GetGUIThreadInfo(destination.thread, &info) ||
        (info.hwndActive && info.hwndActive != destination.window) ||
        (info.hwndFocus && info.hwndFocus != destination.focus)) {
      Finish("copied");
      return;
    }
    if (!info.hwndActive || !info.hwndFocus) return;
    Finish(destination.Paste(paste_sequence) ? "pasted" : "copied");
  }

  const char* Publish(Work& job) {
    if (job.out.empty() || job.generation != box->generation) return "failed";
    {
      ClipboardLock lock(owner);
      if (!lock || GetClipboardSequenceNumber() != job.sequence || !EmptyClipboard())
        return "failed";
      for (auto& block : job.out)
        if (!block.Publish()) return "failed";
    }
    // Closing the clipboard can itself advance the sequence number. Only
    // accept the post-close value if the clipboard still belongs to us.
    const DWORD sequence = GetClipboardSequenceNumber();
    if (!sequence || GetClipboardOwner() != owner) return "failed";
    last = sequence;
    if (!job.paste || !job.target.Activate(owner, sequence)) return "copied";
    if (!SetTimer(owner, kAwaitFocus, 10, nullptr)) return "copied";
    destination = job.target;
    paste_sequence = sequence;
    deadline = GetTickCount64() + 150;
    return nullptr;
  }

  void Complete() {
    std::deque<std::unique_ptr<Work>> jobs;
    {
      std::lock_guard lock(box->mutex);
      jobs.swap(box->ready);
    }
    for (auto& job : jobs) {
      if (job->writing) {
        if (const char* status = Publish(*job)) Finish(status);
      } else {
        --captures;
        if (enabled && job->generation == box->generation && !job->item.empty()) {
          channel.InvokeMethod("item", std::make_unique<Value>(std::move(job->item)));
        } else if (enabled && job->generation == box->generation &&
                   job->sequence == last && GetClipboardOwner() != owner) {
          channel.InvokeMethod("skipped", nullptr);
        }
      }
    }
    if (pending && captures < 2) {
      const DWORD seq = pending;
      pending = 0;
      if (enabled && seq == last) Read(seq);
    }
  }
};

ClipboardBridge::ClipboardBridge(flutter::BinaryMessenger* messenger, HWND owner)
    : state_(std::make_unique<State>(messenger, owner)) {
  state_->channel.SetMethodCallHandler([this](const auto& call, Reply reply) {
    auto& s = *state_;
    const auto* arg = call.arguments();
    const auto& name = call.method_name();
    if (name == "enable") {
      const auto* value = arg ? std::get_if<bool>(arg) : nullptr;
      reply->Success(Value(value && s.Enable(*value)));
    } else if (name == "targetName") {
      reply->Success(Value(TargetName()));
    } else if (name == "copy" || name == "paste" || name == "dictate") {
      const auto* item = arg ? std::get_if<Map>(arg) : nullptr;
      if (!item || s.reply) {
        reply->Success(Value("failed"));
        return;
      }
      if (name == "dictate") {
        const auto* text = Field<std::string>(*item, "text");
        const auto* copy = Field<bool>(*item, "copy");
        const auto* codex = Field<bool>(*item, "codex");
        if (!text || text->empty() || text->size() > 65536 ||
            text->find('\0') != std::string::npos) {
          reply->Success(Value("failed"));
          return;
        }
        try {
          s.voice_text = winrt::to_hstring(*text);
        } catch (...) {
          reply->Success(Value("failed"));
          return;
        }
        s.destination = s.voice_target;
        if (codex && *codex && !IsCodexWindow(s.destination.window)) s.destination = {};
        s.voice_copy = !copy || *copy;
        s.voice_sequence = s.voice_copy ? GetClipboardSequenceNumber() : 0;
        s.voice_retries = 6;
        s.deadline = GetTickCount64() + 2500;
        s.reply = std::move(reply);
        if (!SetTimer(s.owner, kAwaitFocus, 10, nullptr)) return s.Finish("failed");
        s.PollVoice();
        return;
      }
      auto job = std::make_unique<Work>();
      job->writing = true;
      job->paste = name == "paste";
      job->sequence = GetClipboardSequenceNumber();
      job->generation = s.box->generation.load();
      job->target = s.target;
      job->item = *item;
      s.reply = std::move(reply);
      Run(s.box, std::move(job));
    } else {
      reply->NotImplemented();
    }
  });
}

ClipboardBridge::~ClipboardBridge() {
  state_->Enable(false);
  KillTimer(state_->owner, kAwaitFocus);
  state_->channel.SetMethodCallHandler(nullptr);
  std::lock_guard lock(state_->box->mutex);
  state_->box->owner = nullptr;
  state_->box->ready.clear();
}

void ClipboardBridge::Changed() {
  auto& s = *state_;
  if (!s.enabled) return;
  const DWORD seq = GetClipboardSequenceNumber();
  if (!seq || seq == s.last) return;
  s.last = seq;
  s.Read(seq);
}

void ClipboardBridge::Open() {
  state_->channel.InvokeMethod("openClipboard", nullptr);
}

void ClipboardBridge::RememberVoiceTarget() {
  const auto previous = state_->target;
  state_->target = {};
  RememberTarget(GetForegroundWindow());
  state_->voice_target = state_->target;
  state_->target = previous;
}

void ClipboardBridge::RememberTarget(HWND window) {
  if (window == state_->owner) return;
  state_->target = {};
  if (!window || window != GetForegroundWindow()) return;
  Target target;
  target.window = window;
  target.thread = GetWindowThreadProcessId(window, &target.pid);
  GUITHREADINFO info{sizeof(GUITHREADINFO)};
  if (!target.thread || target.pid == GetCurrentProcessId() ||
      !GetGUIThreadInfo(target.thread, &info) || info.hwndActive != window) return;
  target.focus = info.hwndFocus;
  if (target.Valid()) state_->target = target;
}

std::string ClipboardBridge::TargetName() const {
  const auto& target = state_->target;
  return target.Valid() ? winrt::to_string(Application(target.pid, true)) : "";
}

bool ClipboardBridge::HandleMessage(UINT message, WPARAM wparam) {
  if (message == WM_TIMER && wparam == kPollClipboard) {
    Changed();
    return true;
  }
  if (message == WM_TIMER && wparam == kAwaitFocus) {
    state_->PollFocus();
    return true;
  }
  if (message != kCompleted) return false;
  state_->Complete();
  return true;
}
