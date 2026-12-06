#include "codex_paste.h"

#include <appmodel.h>
#include <initializer_list>
#include <uiautomation.h>
#include <wrl/client.h>
#include "utils.h"

namespace {
using Microsoft::WRL::ComPtr;

// Match the signed Windows package, not the window title or the CLI process.
bool IsCodex(HWND window) {
  wchar_t klass[80]{};
  if (!IsWindowVisible(window) || IsIconic(window) || !IsWindowEnabled(window) ||
      GetWindow(window, GW_OWNER) || !GetClassNameW(window, klass, 80) ||
      wcscmp(klass, L"Chrome_WidgetWin_1") != 0) return false;
  DWORD pid = 0;
  GetWindowThreadProcessId(window, &pid);
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return false;
  wchar_t family[PACKAGE_FAMILY_NAME_MAX_LENGTH + 1]{};
  UINT32 size = ARRAYSIZE(family);
  const LONG result = GetPackageFamilyName(process, &size, family);
  CloseHandle(process);
  return result == ERROR_SUCCESS &&
         _wcsicmp(family, L"OpenAI.Codex_2p2nqsd0c76g0") == 0;
}

BOOL CALLBACK FindCodex(HWND window, LPARAM param) {
  if (!IsCodex(window)) return TRUE;
  auto& target = *reinterpret_cast<HWND*>(param);
  if (target) return FALSE;  // Ambiguous. Let the user paste manually.
  target = window;
  return TRUE;
}

bool HasCaretOnly(IUIAutomationElement* editor) {
  ComPtr<IUIAutomationTextPattern> text;
  ComPtr<IUIAutomationTextRangeArray> ranges;
  ComPtr<IUIAutomationTextRange> range;
  int length = 0, distance = 0;
  return SUCCEEDED(editor->GetCurrentPatternAs(UIA_TextPatternId, IID_PPV_ARGS(&text))) &&
         text && SUCCEEDED(text->GetSelection(&ranges)) && ranges &&
         SUCCEEDED(ranges->get_Length(&length)) && length == 1 &&
         SUCCEEDED(ranges->GetElement(0, &range)) && range &&
         SUCCEEDED(range->CompareEndpoints(TextPatternRangeEndpoint_Start,
             range.Get(), TextPatternRangeEndpoint_End, &distance)) && distance == 0;
}

bool NoModifiers() {
  for (int key : {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN, 0x56}) {
    if (GetAsyncKeyState(key) & 0x8000) return false;
  }
  return true;
}
}  // namespace

bool IsCodexWindow(HWND window) { return IsCodex(window); }

std::string ReadSelectedText(HWND foreground) {
  if (!foreground || GetForegroundWindow() != foreground) return {};
  ComPtr<IUIAutomation2> ui;
  if (FAILED(CoCreateInstance(CLSID_CUIAutomation8, nullptr, CLSCTX_INPROC_SERVER,
                             IID_PPV_ARGS(&ui)))) return {};
  ui->put_ConnectionTimeout(500);
  ui->put_TransactionTimeout(650);
  ComPtr<IUIAutomationElement> focused;
  BOOL password = TRUE;
  ComPtr<IUIAutomationTextPattern> text;
  ComPtr<IUIAutomationTextRangeArray> ranges;
  ComPtr<IUIAutomationTextRange> range;
  int count = 0;
  if (FAILED(ui->GetFocusedElement(&focused)) || !focused ||
      FAILED(focused->get_CurrentIsPassword(&password)) || password ||
      FAILED(focused->GetCurrentPatternAs(UIA_TextPatternId, IID_PPV_ARGS(&text))) ||
      !text || FAILED(text->GetSelection(&ranges)) || !ranges ||
      FAILED(ranges->get_Length(&count)) || count != 1 ||
      FAILED(ranges->GetElement(0, &range)) || !range ||
      GetForegroundWindow() != foreground) return {};
  BSTR raw = nullptr;
  const HRESULT read = range->GetText(16001, &raw);
  const auto selected = SUCCEEDED(read) && raw && SysStringLen(raw) <= 16000 &&
                                GetForegroundWindow() == foreground
                            ? Utf8FromUtf16(raw)
                            : std::string{};
  SysFreeString(raw);
  return selected;
}

bool PasteIntoCodex(HWND owner, DWORD sequence) {
  HWND target = nullptr;
  if (!EnumWindows(FindCodex, reinterpret_cast<LPARAM>(&target)) || !target ||
      !NoModifiers()) return false;
  const HWND initial = GetForegroundWindow();
  if (initial != owner && initial != target) return false;

  // Search only this external application's accessibility tree. Do not read
  // draft text, chat titles, message history or other windows' contents.
  ComPtr<IUIAutomation2> ui;
  if (FAILED(CoCreateInstance(CLSID_CUIAutomation8, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&ui)))) return false;
  ui->put_ConnectionTimeout(800);
  ui->put_TransactionTimeout(1200);
  ComPtr<IUIAutomationElement> root, editor, focused;
  ComPtr<IUIAutomationCondition> condition;
  ComPtr<IUIAutomationElementArray> matches;
  VARIANT value{};
  value.vt = VT_I4;
  value.lVal = UIA_EditControlTypeId;
  int count = 0;
  if (FAILED(ui->CreatePropertyCondition(UIA_ControlTypePropertyId, value, &condition)) ||
      FAILED(ui->ElementFromHandle(target, &root)) || !root ||
      FAILED(root->FindAll(TreeScope_Descendants, condition.Get(), &matches)) ||
      !matches || FAILED(matches->get_Length(&count))) return false;
  for (int i = 0; i < count; ++i) {
    ComPtr<IUIAutomationElement> candidate;
    BSTR name = nullptr;
    BOOL hidden = TRUE;
    if (FAILED(matches->GetElement(i, &candidate)) || !candidate ||
        FAILED(candidate->get_CurrentIsOffscreen(&hidden)) || hidden ||
        FAILED(candidate->get_CurrentClassName(&name)) || !name) continue;
    // The editor adds ProseMirror-focused to its class list on focus.
    const bool composer = wcscmp(name, L"ProseMirror") == 0 ||
                          wcscmp(name, L"ProseMirror ProseMirror-focused") == 0;
    SysFreeString(name);
    if (!composer) continue;
    if (editor) return false;
    editor = candidate;
  }
  if (!editor) return false;
  BOOL offscreen = TRUE, enabled = FALSE, same = FALSE;
  CONTROLTYPEID type = 0;
  if (FAILED(editor->get_CurrentControlType(&type)) || type != UIA_EditControlTypeId ||
      FAILED(editor->get_CurrentIsOffscreen(&offscreen)) || offscreen ||
      FAILED(editor->get_CurrentIsEnabled(&enabled)) || !enabled ||
      GetForegroundWindow() != initial || !IsCodex(target) ||
      GetClipboardSequenceNumber() != sequence) return false;
  if (initial != target && !SetForegroundWindow(target)) return false;
  if (GetForegroundWindow() != target || FAILED(editor->SetFocus()) ||
      FAILED(ui->GetFocusedElement(&focused)) || !focused ||
      FAILED(ui->CompareElements(editor.Get(), focused.Get(), &same)) || !same ||
      !HasCaretOnly(editor.Get())) return false;

  INPUT keys[4]{};
  for (int i = 0; i < 4; ++i) {
    keys[i].type = INPUT_KEYBOARD;
    keys[i].ki.wVk = (i == 0 || i == 3) ? VK_CONTROL : 'V';
    keys[i].ki.dwFlags = i >= 2 ? KEYEVENTF_KEYUP : 0;
  }
  if (!NoModifiers() || GetClipboardSequenceNumber() != sequence ||
      GetForegroundWindow() != target) return false;
  return SendInput(4, keys, sizeof(INPUT)) == 4;
}
