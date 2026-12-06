#pragma once
#include <string>
#include <windows.h>

// Returns true only when the paste keystroke was dispatched. No Enter key.
bool IsCodexWindow(HWND window);
std::string ReadSelectedText(HWND foreground);
bool PasteIntoCodex(HWND owner, DWORD clipboard_sequence);
