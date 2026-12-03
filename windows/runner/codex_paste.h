#pragma once
#include <windows.h>

// Returns true only when the paste keystroke was dispatched. No Enter key.
bool PasteIntoCodex(HWND owner, DWORD clipboard_sequence);
