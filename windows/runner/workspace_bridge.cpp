#include "workspace_bridge.h"
#include "codex_paste.h"

#include <flutter/standard_method_codec.h>
#include <ole2.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <winrt/base.h>
#include <wrl/client.h>
#include <wrl/implements.h>

#include <cstring>
#include <string>

namespace {
using Microsoft::WRL::ComPtr;
using Channel = flutter::MethodChannel<>;
using Value = flutter::EncodableValue;
using Files = flutter::EncodableList;

// Keep file transfers on mounted local volumes. Check every ancestor so a
// network junction or symbolic link cannot turn a local path into a remote one.
bool LocalFile(const std::wstring& path, bool allow_new = false) {
  if (path.size() < 4 || path[1] != L':' || path[2] != L'\\' ||
      !((path[0] >= L'A' && path[0] <= L'Z') ||
        (path[0] >= L'a' && path[0] <= L'z')) ||
      path.find_first_of(L":/", 2) != std::wstring::npos ||
      path.find(L'\0') != std::wstring::npos) return false;
  const UINT kind = GetDriveTypeW(path.substr(0, 3).c_str());
  if (kind != DRIVE_FIXED && kind != DRIVE_REMOVABLE && kind != DRIVE_CDROM &&
      kind != DRIVE_RAMDISK) return false;
  for (size_t start = 3;;) {
    const auto end = path.find(L'\\', start);
    const auto part = path.substr(start, end - start);
    if (part.empty() || part.back() == L'.' || part.back() == L' ') return false;
    const DWORD flags = GetFileAttributesW(path.substr(0, end).c_str());
    if (flags == INVALID_FILE_ATTRIBUTES) {
      return allow_new && end == std::wstring::npos &&
             GetLastError() == ERROR_FILE_NOT_FOUND;
    }
    if (flags & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DEVICE)) return false;
    if (end == std::wstring::npos) return !(flags & FILE_ATTRIBUTE_DIRECTORY);
    if (!(flags & FILE_ATTRIBUTE_DIRECTORY)) return false;
    start = end + 1;
  }
}

std::wstring FileName(IShellItem* item) {
  PWSTR name = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &name))) return {};
  std::wstring path(name);
  CoTaskMemFree(name);
  return path;
}

constexpr DWORD kDialogOptions = FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST |
    FOS_NOCHANGEDIR | FOS_DONTADDTORECENT | FOS_NODEREFERENCELINKS;

Files PickFiles(HWND window) {
  ComPtr<IFileOpenDialog> dialog;
  winrt::check_hresult(CoCreateInstance(CLSID_FileOpenDialog, nullptr,
      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)));
  winrt::check_hresult(dialog->SetOptions(kDialogOptions | FOS_ALLOWMULTISELECT |
                                         FOS_FILEMUSTEXIST));
  const HRESULT shown = dialog->Show(window);
  if (shown == HRESULT_FROM_WIN32(ERROR_CANCELLED)) return {};
  winrt::check_hresult(shown);
  ComPtr<IShellItemArray> items;
  winrt::check_hresult(dialog->GetResults(&items));
  DWORD count = 0;
  winrt::check_hresult(items->GetCount(&count));
  Files files;
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    if (FAILED(items->GetItemAt(i, &item))) continue;
    const auto path = FileName(item.Get());
    if (LocalFile(path)) files.emplace_back(winrt::to_string(path));
  }
  return files;
}

Value SaveZip(HWND window) {
  ComPtr<IFileSaveDialog> dialog;
  winrt::check_hresult(CoCreateInstance(CLSID_FileSaveDialog, nullptr,
      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)));
  const COMDLG_FILTERSPEC zip{L"ZIP (*.zip)", L"*.zip"};
  winrt::check_hresult(dialog->SetFileTypes(1, &zip));
  winrt::check_hresult(dialog->SetDefaultExtension(L"zip"));
  winrt::check_hresult(dialog->SetFileName(L"Pocket.zip"));
  winrt::check_hresult(dialog->SetOptions(kDialogOptions | FOS_STRICTFILETYPES |
                                         FOS_NOTESTFILECREATE));
  const HRESULT shown = dialog->Show(window);
  if (shown == HRESULT_FROM_WIN32(ERROR_CANCELLED)) return Value();
  winrt::check_hresult(shown);
  ComPtr<IShellItem> item;
  winrt::check_hresult(dialog->GetResult(&item));
  const auto path = FileName(item.Get());
  if (!LocalFile(path, true) || path.size() < 5 ||
      _wcsicmp(path.c_str() + path.size() - 4, L".zip") != 0) {
    throw winrt::hresult_invalid_argument();
  }
  // The caller creates the archive with exclusive access. Never touch it here.
  return Value(winrt::to_string(path));
}

bool Reveal(const std::wstring& path) {
  PIDLIST_ABSOLUTE pidl = nullptr;
  if (FAILED(SHParseDisplayName(path.c_str(), nullptr, &pidl, 0, nullptr))) {
    return false;
  }
  const HRESULT result = SHOpenFolderAndSelectItems(pidl, 0, nullptr, 0);
  CoTaskMemFree(pidl);
  return SUCCEEDED(result);
}

// Ownership passes to the clipboard or shell only on successful publication.
class TransferBlock {
 public:
  TransferBlock(CLIPFORMAT format, const void* bytes, size_t length)
      : format_(format) {
    const size_t prefix = format == CF_HDROP ? sizeof(DROPFILES) : 0;
    handle_ = GlobalAlloc(GHND, prefix + length);
    if (!handle_) return;
    auto* buffer = static_cast<BYTE*>(GlobalLock(handle_));
    if (!buffer) {
      GlobalFree(handle_);
      handle_ = nullptr;
      return;
    }
    if (format == CF_HDROP) {
      auto* drop = reinterpret_cast<DROPFILES*>(buffer);
      drop->pFiles = sizeof(DROPFILES);
      drop->fWide = TRUE;
    }
    std::memcpy(buffer + prefix, bytes, length);
    GlobalUnlock(handle_);
  }
  TransferBlock(const TransferBlock&) = delete;
  TransferBlock& operator=(const TransferBlock&) = delete;
  ~TransferBlock() {
    if (handle_) GlobalFree(handle_);
  }
  bool ready() const { return format_ && handle_; }
  bool Publish() {
    if (!SetClipboardData(format_, handle_)) return false;
    handle_ = nullptr;
    return true;
  }
  bool Attach(IDataObject* data) {
    STGMEDIUM medium{};
    medium.tymed = TYMED_HGLOBAL;
    medium.hGlobal = handle_;
    FORMATETC descriptor{format_, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    if (FAILED(data->SetData(&descriptor, &medium, TRUE))) return false;
    handle_ = nullptr;
    return true;
  }

 private:
  CLIPFORMAT format_;
  HGLOBAL handle_ = nullptr;
};

bool TransferFiles(HWND window, const Files* files, DWORD* clipboard_sequence) {
  if (!files || files->empty() || files->size() > 100) return false;
  if (!clipboard_sequence && !(GetAsyncKeyState(VK_LBUTTON) & 0x8000)) return false;

  // CF_HDROP carries absolute paths, including selections from different
  // folders. Each name ends with a NUL, followed by an extra list terminator.
  std::wstring names;
  for (const auto& value : *files) {
    const auto* file = std::get_if<std::string>(&value);
    if (!file || file->empty() || file->size() > 32767 * 4) return false;
    const std::wstring path(winrt::to_hstring(*file));
    if (path.size() > 32767 || !LocalFile(path)) return false;
    names.append(path);
    names.push_back(L'\0');
  }
  const auto preferred = static_cast<CLIPFORMAT>(
      RegisterClipboardFormatW(CFSTR_PREFERREDDROPEFFECT));
  const DWORD desired = DROPEFFECT_COPY;
  TransferBlock paths(CF_HDROP, names.c_str(), (names.size() + 1) * sizeof(wchar_t));
  TransferBlock action(preferred, &desired, sizeof(desired));
  if (!paths.ready() || !action.ready()) return false;
  if (clipboard_sequence) {
    // Prepare both blocks before touching the clipboard. Keep file paste
    // unambiguous for editors that would otherwise prefer plain text.
    if (!OpenClipboard(window)) return false;
    const bool copied = EmptyClipboard() && paths.Publish() && action.Publish();
    if (copied) *clipboard_sequence = GetClipboardSequenceNumber();
    return CloseClipboard() && copied;
  }
  ComPtr<IDataObject> data;
  if (FAILED(SHCreateDataObject(nullptr, 0, nullptr, nullptr, IID_PPV_ARGS(&data))) ||
      !paths.Attach(data.Get()) || !action.Attach(data.Get())) {
    return false;
  }
  if (!(GetAsyncKeyState(VK_LBUTTON) & 0x8000)) return false;
  DWORD effect = DROPEFFECT_NONE;
  const HRESULT result = SHDoDragDrop(window, data.Get(), nullptr,
                                      DROPEFFECT_COPY, &effect);
  return result == DRAGDROP_S_DROP && (effect & DROPEFFECT_COPY) != 0;
}

class FileTarget final : public Microsoft::WRL::RuntimeClass<
    Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, IDropTarget> {
 public:
  explicit FileTarget(std::weak_ptr<Channel> channel) : channel_(channel) {}

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD, POINTL,
                                      DWORD* effect) override {
    supported_ = data && data->QueryGetData(&format_) == S_OK;
    *effect &= supported_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL, DWORD* effect) override {
    *effect &= supported_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    supported_ = false;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL,
                                 DWORD* effect) override {
    const bool allowed = supported_ && (*effect & DROPEFFECT_COPY);
    *effect = DROPEFFECT_NONE;
    supported_ = false;
    STGMEDIUM storage{};
    if (!allowed || !data || FAILED(data->GetData(&format_, &storage))) return S_OK;
    try {
      Files files;
      if (storage.tymed == TYMED_HGLOBAL && storage.hGlobal) {
        const auto drop = reinterpret_cast<HDROP>(storage.hGlobal);
        const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
        for (UINT i = 0; i < count; ++i) {
          const UINT length = DragQueryFileW(drop, i, nullptr, 0);
          if (!length || length > 32767) continue;
          std::wstring path(length + 1, L'\0');
          if (DragQueryFileW(drop, i, path.data(), length + 1) != length) continue;
          path.resize(length);
          if (LocalFile(path)) files.emplace_back(winrt::to_string(path));
        }
      }
      if (auto channel = channel_.lock(); channel && !files.empty()) {
        channel->InvokeMethod("filesDropped", std::make_unique<Value>(std::move(files)));
        *effect = DROPEFFECT_COPY;
      }
    } catch (...) {
      ReleaseStgMedium(&storage);
      return E_FAIL;
    }
    ReleaseStgMedium(&storage);
    return S_OK;
  }

 private:
  std::weak_ptr<Channel> channel_;
  FORMATETC format_{CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  bool supported_ = false;
};
}  // namespace

WorkspaceBridge::WorkspaceBridge(flutter::BinaryMessenger* messenger, HWND owner,
                                 HWND view)
    : owner_(owner), view_(view),
      channel_(std::make_shared<Channel>(messenger, "island/workspace",
                                         &flutter::StandardMethodCodec::GetInstance())) {
  hotkey_ = RegisterHotKey(owner_, kHotkey, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
                          'I') != FALSE;
  const auto target = Microsoft::WRL::Make<FileTarget>(channel_);
  if (target) {
    owner_registered_ = SUCCEEDED(RegisterDragDrop(owner_, target.Get()));
    view_registered_ = SUCCEEDED(RegisterDragDrop(view_, target.Get()));
  }
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "hotkeyReady") {
      result->Success(Value(hotkey_));
      return;
    }
    if (busy_) {
      result->Error("workspace_busy", "A file operation is already in progress.");
      return;
    }
    busy_ = true;
    try {
      if (method == "pickFiles") {
        result->Success(Value(PickFiles(owner_)));
      } else if (method == "saveZip") {
        result->Success(SaveZip(owner_));
      } else if (method == "copyFiles" || method == "dragFiles" ||
                 method == "pasteToCodex") {
        DWORD sequence = 0;
        const bool ok = TransferFiles(owner_, std::get_if<Files>(call.arguments()),
                                      method == "dragFiles" ? nullptr : &sequence);
        if (method == "pasteToCodex") {
          const bool pasted = ok && sequence && PasteIntoCodex(owner_, sequence);
          result->Success(Value(std::string(!ok ? "failed" : pasted ? "pasted" : "copied")));
        } else {
          result->Success(Value(ok));
        }
      } else if (method == "dragFile") {
        const Files single{call.arguments() ? *call.arguments() : Value()};
        result->Success(Value(TransferFiles(owner_, &single, nullptr)));
      } else if (method == "reveal") {
        const auto* arg = std::get_if<std::string>(call.arguments());
        const std::wstring path = arg ? std::wstring(winrt::to_hstring(*arg)) : L"";
        result->Success(Value(LocalFile(path) && Reveal(path)));
      } else {
        result->NotImplemented();
      }
    } catch (...) {
      result->Error("workspace_file_error", "Unable to use this local file.");
    }
    busy_ = false;
  });
}

void WorkspaceBridge::Open() {
  channel_->InvokeMethod("openWorkspace", nullptr);
}

WorkspaceBridge::~WorkspaceBridge() {
  channel_->SetMethodCallHandler(nullptr);
  if (hotkey_) UnregisterHotKey(owner_, kHotkey);
  if (view_registered_) RevokeDragDrop(view_);
  if (owner_registered_) RevokeDragDrop(owner_);
}
