#include "dictation_bar.h"

#include <flutter_windows.h>
#include <objidl.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <utility>

// Some Windows SDK versions use unqualified min/max in GDI+ headers.
using std::max;
using std::min;
#include <gdiplus.h>

namespace {
using namespace Gdiplus;
constexpr wchar_t kClass[] = L"IslandBot.DictationBar";
constexpr UINT_PTR kFrame = 1;
constexpr UINT_PTR kLeave = 2;
constexpr int kWidth = 260;
constexpr int kHeight = 78;
constexpr float kCenter = kWidth * .5f;
constexpr float kRow = 60;
constexpr float kCenters[] = {110, 165, 204};
constexpr float kWidths[] = {66, 34, 34};

void Capsule(Graphics& g, float x, float y, float width, float height,
             Color fill, Color border) {
  GraphicsPath path;
  path.AddArc(x - width / 2, y - height / 2, height, height, 90.f, 180.f);
  path.AddArc(x + width / 2 - height, y - height / 2, height, height,
              270.f, 180.f);
  path.CloseFigure();
  SolidBrush brush(fill);
  Pen edge(border, 1.f);
  g.FillPath(&brush, &path);
  g.DrawPath(&edge, &path);
}

void Icon(Graphics& g, int button, BYTE alpha) {
  const auto state = g.Save();
  g.TranslateTransform(kCenters[button], kRow);
  const Color ink(alpha, 251, 250, 255);
  Pen pen(ink, 1.7f);
  pen.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
  pen.SetLineJoin(LineJoinRound);
  if (button == 0) {
    Capsule(g, 0, -2, 5, 10, ink, ink);
    g.DrawArc(&pen, -6.f, -7.f, 12.f, 13.f, 0.f, 180.f);
    g.DrawLine(&pen, 0, 6, 0, 8);
  } else if (button == 1) {
    g.DrawRectangle(&pen, -6, -6, 12, 14);
    Capsule(g, 0, -6, 6, 3, Color(alpha, 32, 31, 35), ink);
    g.DrawLine(&pen, -2, 0, 2, 0);
    g.DrawLine(&pen, -2, 4, 0, 4);
  } else {
    const Point outline[] = {{-7, -6}, {7, -6}, {7, 2}, {2, 7}, {-7, 7}};
    g.DrawPolygon(&pen, outline, 5);
    g.DrawLine(&pen, 2, 7, 2, 2);
    g.DrawLine(&pen, 2, 2, 7, 2);
    g.DrawLine(&pen, -3, -2, 3, -2);
    g.DrawLine(&pen, -3, 1, -1, 1);
  }
  g.Restore(state);
}

void Tooltip(Graphics& g, int button, bool english, bool failed) {
  const wchar_t* labels[] = {
      english ? L"Windows voice typing   Win + H" : L"Голосовой ввод Windows   Win + H",
      english ? L"Clipboard history" : L"История буфера",
      english ? L"Notes" : L"Заметки"};
  const auto* text = failed ? (english ? L"Try Win + H in an editor"
                                       : L"Нажмите Win + H в редакторе")
                            : labels[button];
  const float width = button == 0 ? 238.f : (button == 1 ? 135.f : 85.f);
  const float x = std::clamp(kCenters[button], width / 2 + 1,
                             kWidth - width / 2 - 1);
  Capsule(g, x, 19, width, 29, Color(251, 12, 12, 15), Color(100, 148, 143, 153));
  Font font(L"Segoe UI", 12.f, FontStyleRegular, UnitPixel);
  StringFormat format;
  format.SetAlignment(StringAlignmentCenter);
  format.SetLineAlignment(StringAlignmentCenter);
  SolidBrush white(Color(255, 251, 250, 255));
  g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
  g.DrawString(text, -1, &font, PointF(x, 18.f), &format, &white);
}
}  // namespace

bool DictationBar::Create(HWND owner, bool english,
                          std::function<void(bool)> open_panel) {
  Gdiplus::GdiplusStartupInput input;
  if (Gdiplus::GdiplusStartup(&gdiplus_, &input, nullptr) != Gdiplus::Ok)
    return false;
  english_ = english;
  open_panel_ = std::move(open_panel);
  WNDCLASSW wc{};
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
  wc.lpszClassName = kClass;
  if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
    return false;
  hwnd_ = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST |
                             WS_EX_LAYERED,
                         kClass, L"IslandBot", WS_POPUP, 0, 0, 1, 1, owner,
                         nullptr, wc.hInstance, this);
  if (!hwnd_ || !Render()) return false;
  Show(IsWindowVisible(owner) != FALSE);
  return true;
}

DictationBar::~DictationBar() {
  if (hwnd_) DestroyWindow(hwnd_);
  if (gdiplus_) Gdiplus::GdiplusShutdown(gdiplus_);
}

void DictationBar::Show(bool visible) {
  if (!hwnd_) return;
  KillTimer(hwnd_, kFrame);
  KillTimer(hwnd_, kLeave);
  opening_ = failed_ = false;
  progress_ = 0;
  hover_ = pressed_ = -1;
  if (visible) Render();
  ShowWindow(hwnd_, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
}

void DictationBar::SetEnglish(bool english) {
  english_ = english;
  if (hover_ >= 0) Render();
}

bool DictationBar::Render() {
  if (!hwnd_) return false;
  const auto monitor = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) return false;
  scale_ = static_cast<float>(FlutterDesktopGetDpiForMonitor(monitor)) / 96.f;
  SIZE size{std::lround(kWidth * scale_), std::lround(kHeight * scale_)};
  const auto& work = info.rcWork;
  POINT origin{work.left + (work.right - work.left - size.cx) / 2,
               work.bottom - size.cy - std::lround(8 * scale_)};
  BITMAPINFO dib{};
  dib.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  dib.bmiHeader.biWidth = size.cx;
  dib.bmiHeader.biHeight = -size.cy;
  dib.bmiHeader.biPlanes = 1;
  dib.bmiHeader.biBitCount = 32;
  void* pixels = nullptr;
  HDC dc = CreateCompatibleDC(nullptr);
  if (!dc) return false;
  HBITMAP bitmap = CreateDIBSection(dc, &dib, DIB_RGB_COLORS, &pixels, nullptr, 0);
  if (!bitmap) {
    DeleteDC(dc);
    return false;
  }
  auto old = SelectObject(dc, bitmap);
  {
    using namespace Gdiplus;
    Bitmap surface(size.cx, size.cy, size.cx * 4, PixelFormat32bppPARGB,
                   static_cast<BYTE*>(pixels));
    Graphics g(&surface);
    g.Clear(Color(0, 0, 0, 0));
    g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.ScaleTransform(scale_, scale_);
    const float p = progress_ * progress_ * (3 - 2 * progress_);
    const BYTE alpha = static_cast<BYTE>(255 * p);
    if (p < 1) {
      const auto a = static_cast<BYTE>(185 * (1 - p));
      Capsule(g, kCenter, 72 - p * 12, 48 + p * 97, 8 + p * 24,
              Color(a, 15, 14, 21), Color(a, 192, 187, 207));
    }
    if (p > 0) {
      for (int i = 0; i < 3; ++i) {
        const float x = kCenter + (kCenters[i] - kCenter) * p;
        const bool active = i == hover_;
        const Color fill = active
            ? (pressed_ == i ? Color(alpha, 95, 72, 147) : Color(alpha, 53, 49, 62))
            : Color(alpha, 16, 15, 20);
        Capsule(g, x, kRow + 12 * (1 - p), kWidths[i] * p, 34 * p, fill,
                active ? Color(alpha, 142, 128, 173) : Color(alpha, 69, 67, 75));
        if (p > .65f) Icon(g, i, static_cast<BYTE>(255 * ((p - .65f) / .35f)));
      }
      if (hover_ >= 0 && progress_ == 1)
        Tooltip(g, hover_, english_, failed_);
    }
  }
  POINT zero{};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  const auto sent = UpdateLayeredWindow(hwnd_, nullptr, &origin, &size, dc,
                                        &zero, 0, &blend, ULW_ALPHA);
  SelectObject(dc, old);
  DeleteObject(bitmap);
  DeleteDC(dc);
  return sent != FALSE;
}

int DictationBar::Button(POINT cursor) const {
  if (progress_ < 1) return -1;
  const float x = static_cast<float>(cursor.x) / scale_;
  const float y = static_cast<float>(cursor.y) / scale_;
  for (int i = 0; i < 3; ++i) {
    const float dx = max(0.f, std::abs(x - kCenters[i]) - (kWidths[i] - 34) / 2);
    if (dx * dx + (y - kRow) * (y - kRow) <= 17 * 17) return i;
  }
  return -1;
}

void DictationBar::Animate(bool opening) {
  if (opening == opening_) return;
  opening_ = opening;
  last_tick_ = GetTickCount64();
  SetTimer(hwnd_, kFrame, 15, nullptr);
}

void DictationBar::Hover(int button) {
  if (hover_ == button) return;
  hover_ = button;
  failed_ = false;
  Render();
}

void DictationBar::Click(int button) {
  if (button != 0) {
    open_panel_(button == 2);
    return;
  }
  // Never interfere with a chord already being held by the user.
  constexpr int modifiers[] = {VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN, 'H'};
  for (const int key : modifiers) {
    if (GetAsyncKeyState(key) & 0x8000) {
      failed_ = true;
      return;
    }
  }
  INPUT keys[4]{};
  for (int i = 0; i < 4; ++i) {
    keys[i].type = INPUT_KEYBOARD;
    keys[i].ki.wVk = (i == 0 || i == 3) ? VK_LWIN : 'H';
    if (i >= 2) keys[i].ki.dwFlags = KEYEVENTF_KEYUP;
  }
  failed_ = SendInput(4, keys, sizeof(INPUT)) != 4;
}

LRESULT CALLBACK DictationBar::WindowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_NCCREATE) {
    auto create = reinterpret_cast<CREATESTRUCTW*>(lp);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* bar = reinterpret_cast<DictationBar*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (!bar || !bar->hwnd_) return DefWindowProcW(hwnd, msg, wp, lp);
  const POINT cursor{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
  switch (msg) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_MOUSEMOVE: {
      TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE, hwnd, 0};
      TrackMouseEvent(&track);
      KillTimer(hwnd, kLeave);
      bar->Animate(true);
      bar->Hover(bar->Button(cursor));
      return 0;
    }
    case WM_MOUSELEAVE:
      // Allow travel through the transparent gaps between the buttons.
      SetTimer(hwnd, kLeave, 170, nullptr);
      return 0;
    case WM_TIMER:
      if (wp == kLeave) {
        // The glass gaps in a layered window pass clicks through. Keep the
        // row open when it grows around a stationary pointer in such a gap.
        POINT pt{};
        if (GetCursorPos(&pt) && ScreenToClient(hwnd, &pt) &&
            pt.x >= 77.0 * bar->scale_ && pt.x <= 221.0 * bar->scale_ &&
            pt.y >= 43.0 * bar->scale_ && pt.y <= 77.0 * bar->scale_) {
          bar->Hover(bar->Button(pt));
          return 0;
        }
        KillTimer(hwnd, kLeave);
        bar->Hover(-1);
        bar->Animate(false);
      } else if (wp == kFrame) {
        const auto now = GetTickCount64();
        const float delta = static_cast<float>(now - bar->last_tick_) / 170.f;
        bar->last_tick_ = now;
        bar->progress_ = std::clamp(bar->progress_ + (bar->opening_ ? delta : -delta),
                                     0.f, 1.f);
        if (bar->progress_ == (bar->opening_ ? 1.f : 0.f)) {
          KillTimer(hwnd, kFrame);
          POINT pt{};
          if (bar->opening_ && GetCursorPos(&pt) && ScreenToClient(hwnd, &pt))
            bar->hover_ = bar->Button(pt);
        }
        bar->Render();
      }
      return 0;
    case WM_LBUTTONDOWN:
      bar->pressed_ = bar->Button(cursor);
      if (bar->pressed_ >= 0) {
        SetCapture(hwnd);
        bar->Render();
      }
      return 0;
    case WM_LBUTTONUP: {
      const int button = bar->pressed_;
      if (GetCapture() == hwnd) ReleaseCapture();
      if (button >= 0 && button == bar->Button(cursor)) bar->Click(button);
      bar->Render();
      return 0;
    }
    case WM_CAPTURECHANGED:
      bar->pressed_ = -1;
      bar->Render();
      return 0;
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
    case WM_DPICHANGED:
      bar->Render();
      return 0;
    case WM_NCDESTROY:
      bar->hwnd_ = nullptr;
      break;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}
