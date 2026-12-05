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
constexpr UINT_PTR kTip = 3;
constexpr UINT_PTR kResult = 4;
constexpr int kWidth = 220;
constexpr int kHeight = 64;
constexpr float kCenter = kWidth * .5f;
constexpr float kRow = 48;
constexpr float kSide = 36;

void Capsule(Graphics& g, float x, float y, float width, float height,
             Color fill, Color border) {
  const float l = x - width / 2, t = y - height / 2;
  const float d = min(width, height);
  GraphicsPath path;
  if (width == height) {
    path.AddEllipse(l, t, d, d);
  } else if (width > height) {
    path.AddArc(l, t, d, d, 90.f, 180.f);
    path.AddArc(l + width - d, t, d, d, 270.f, 180.f);
  } else {
    path.AddArc(l, t, d, d, 180.f, 180.f);
    path.AddArc(l, t + height - d, d, d, 0.f, 180.f);
  }
  path.CloseFigure();
  if (width >= 20 && height >= 6) {
    const auto lift = [&](BYTE amount) {
      return Color(fill.GetA(), static_cast<BYTE>(min(255, fill.GetR() + amount)),
                   static_cast<BYTE>(min(255, fill.GetG() + amount)),
                   static_cast<BYTE>(min(255, fill.GetB() + amount + 4)));
    };
    LinearGradientBrush glass(PointF(x, t), PointF(x, t + height), lift(39), lift(14));
    Color stops[] = {lift(39), lift(17), fill, lift(4), lift(14)};
    REAL positions[] = {0.f, .18f, .6f, .84f, 1.f};
    glass.SetInterpolationColors(stops, positions, 5);
    g.FillPath(&glass, &path);
  } else {
    SolidBrush brush(fill);
    g.FillPath(&brush, &path);
  }
  if (border.GetA()) {
    Pen edge(border, .85f);
    g.DrawPath(&edge, &path);
  }
}

void Icon(Graphics& g, int button, BYTE alpha, bool active, bool processing) {
  const auto state = g.Save();
  g.TranslateTransform(kCenter + (button == 0 ? 0 : button == 1 ? -kSide : kSide), kRow);
  const Color ink(alpha, 245, 244, 251);
  Pen pen(ink, 1.45f);
  pen.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
  pen.SetLineJoin(LineJoinRound);
  if (active && button == 1) {
    g.DrawLine(&pen, -3.5f, -3.5f, 3.5f, 3.5f);
    g.DrawLine(&pen, -3.5f, 3.5f, 3.5f, -3.5f);
  } else if (active && processing) {
    Pen arc(Color(alpha, 182, 172, 254), 1.9f);
    arc.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
    g.DrawArc(&arc, -5.f, -5.f, 10.f, 10.f,
              static_cast<float>(GetTickCount64() % 900) * .4f, 255.f);
  } else if (active) {
    SolidBrush fill(Color(alpha, 255, 139, 147));
    g.FillRectangle(&fill, -4, -4, 8, 8);
  } else if (button == 0) {
    Capsule(g, 0, -2, 5, 9, ink, Color(0, 0, 0, 0));
    g.DrawArc(&pen, -5.f, -5.f, 10.f, 10.f, 0.f, 180.f);
    g.DrawLine(&pen, 0, 5, 0, 7);
    g.DrawLine(&pen, -2, 7, 2, 7);
  } else if (button == 1) {
    g.DrawRectangle(&pen, -5, -5, 10, 11);
    Capsule(g, 0, -5, 5, 3, Color(alpha, 32, 31, 35), ink);
    g.DrawLine(&pen, -2, 0, 2, 0);
    g.DrawLine(&pen, -2, 3, 0, 3);
  } else {
    const Point outline[] = {{-5, -5}, {6, -5}, {6, 1}, {1, 6}, {-5, 6}};
    g.DrawPolygon(&pen, outline, 5);
    g.DrawLine(&pen, 1, 6, 1, 1);
    g.DrawLine(&pen, 1, 1, 6, 1);
    g.DrawLine(&pen, -2, -2, 3, -2);
    g.DrawLine(&pen, -2, 1, -1, 1);
  }
  g.Restore(state);
}

void Label(Graphics& g, const std::wstring& text, float y, float size, Color ink,
           bool bubble = false) {
  Font font(L"Segoe UI", size, FontStyleRegular, UnitPixel);
  StringFormat format;
  format.SetAlignment(StringAlignmentCenter);
  format.SetLineAlignment(StringAlignmentCenter);
  format.SetFormatFlags(StringFormatFlagsNoWrap);
  format.SetTrimming(StringTrimmingEllipsisCharacter);
  SolidBrush brush(ink);
  g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
  RectF measured;
  g.MeasureString(text.c_str(), -1, &font, PointF(0.f, 0.f), &measured);
  const float w = min(kWidth - 4.f, measured.Width + 14.f);
  if (bubble) {
    Capsule(g, kCenter, y, w, 22.f, Color(250, 14, 14, 18), Color(78, 180, 175, 195));
  }
  g.DrawString(text.c_str(), -1, &font, RectF(kCenter - w / 2, y - 11, w, 22),
               &format, &brush);
}
}  // namespace

bool DictationBar::Busy() const {
  return state_ == "recording" || state_ == "processing" || state_ == "starting";
}

void DictationBar::SetShortcut(const std::string& text) {
  shortcut_.assign(text.begin(), text.end());
  if (tooltip_) Render();
}

void DictationBar::SetState(const std::string& state, double level) {
  if (!hwnd_) return;
  const bool changed = state != state_;
  if (changed) {
    KillTimer(hwnd_, kResult);
    KillTimer(hwnd_, kTip);
    tooltip_ = false;
    hover_ = pressed_ = -1;
    if (state == "recording" || state == "idle") samples_.fill(0);
    if (state == "recording") recorded_at_ = GetTickCount64();
    state_ = state;
  }
  if (state == "recording") {
    std::move(samples_.begin() + 1, samples_.end(), samples_.begin());
    samples_.back() = std::isfinite(level)
        ? std::sqrt(std::clamp(static_cast<float>(level), 0.f, 1.f)) : 0.f;
  }
  if (changed) {
    if (state == "idle") {
      Animate(false);
      if (!visible_) Show(false);
    } else {
      if (!IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
      Animate(true);
      if (state == "processing" || state == "starting") {
        SetTimer(hwnd_, kFrame, 30, nullptr);
      } else if (!Busy()) {
        SetTimer(hwnd_, kResult, 1800, nullptr);
      }
    }
  }
  if (changed || state == "recording") Render();
}

void DictationBar::Paint(Graphics& g) {
  const float p = progress_ * progress_ * (3 - 2 * progress_);
  const float y = kRow + 10.f * (1 - p);
  const bool processing = state_ == "processing" || state_ == "starting";
  const bool result = state_ != "idle" && !Busy();
  const float w = result ? 158.f : state_ == "recording" ? 154.f : 104.f;
  const auto alpha = static_cast<BYTE>(255 * p);
  const BYTE opacity = static_cast<BYTE>(160 + 94 * p);
  const Color edge = state_ == "recording" ? Color(182, 245, 132, 164)
                                           : Color(128, 166, 162, 186);
  Capsule(g, kCenter, y, 36 + (w - 36) * p, 6 + 22 * p,
          Color(opacity, 12, 16, 24), edge);
  if (p < .5f) return;
  const BYTE iconAlpha = static_cast<BYTE>(255 * (p - .5f) * 2);
  if (result) {
    const wchar_t* message =
        state_ == "done" ? (language_ == "uk" ? L"✓  Готово" : language_ == "ru" ? L"✓  Готово" : L"✓  Done") :
        state_ == "saved" ? (language_ == "uk" ? L"✓  У буфері" : language_ == "ru" ? L"✓  В буфере" : L"✓  In clipboard") :
        state_ == "silence" ? (language_ == "uk" ? L"Мовлення не виявлено" : language_ == "ru" ? L"Речь не распознана" : L"No speech detected") :
        state_ == "microphone" ? (language_ == "uk" ? L"Перевірте мікрофон" : language_ == "ru" ? L"Проверьте микрофон" : L"Check microphone") :
        state_ == "engine" ? (language_ == "uk" ? L"Модель недоступна" : language_ == "ru" ? L"Модель недоступна" : L"Model unavailable") :
                             (language_ == "uk" ? L"Помилка диктування" : language_ == "ru" ? L"Ошибка диктовки" : L"Dictation failed");
    Label(g, message, y, 11.f, (state_ == "done" || state_ == "saved")
        ? Color(iconAlpha, 160, 242, 205) : Color(iconAlpha, 255, 183, 160));
    return;
  }
  if (Busy()) {
    if (processing) {
      Label(g, L"TinyASR", y, 10.f, Color(alpha, 210, 201, 249));
    } else {
      const auto seconds = (GetTickCount64() - recorded_at_) / 1000;
      const auto elapsed = std::to_wstring(seconds / 60) + L":" +
                           (seconds % 60 < 10 ? L"0" : L"") + std::to_wstring(seconds % 60);
      const auto saved = g.Save();
      g.TranslateTransform(57.f, 0.f);
      Label(g, elapsed, y, 10.f, Color(iconAlpha, 248, 240, 249));
      g.Restore(saved);
      SolidBrush dot(Color(iconAlpha, 255, 100, 139));
      g.FillEllipse(&dot, kCenter - 62.f, y - 3.f, 6.f, 6.f);
      Pen halo(Color(static_cast<BYTE>(iconAlpha / 6), 255, 76, 128), 4.f);
      halo.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
      Pen wave(Color(iconAlpha, 255, 121, 156), 2.f);
      wave.SetLineCap(LineCapRound, LineCapRound, DashCapRound);
      for (size_t i = 0; i < samples_.size(); ++i) {
        const float x = kCenter + (static_cast<float>(i) - 8.f) * 2.8f;
        const float height = .5f + samples_[i] * 8.f;
        g.DrawLine(&halo, x, y - height, x, y + height);
        g.DrawLine(&wave, x, y - height, x, y + height);
      }
    }
  }
  for (int i = 0; i < 3; ++i) {
    if (Busy() && i == 0) continue;
    const float x = kCenter + (i == 0 ? 0 : i == 1 ? -kSide : kSide);
    if (i == 0 || hover_ == i || (Busy() && i == 2 && !processing)) {
      const auto fill = pressed_ == i ? Color(iconAlpha, 89, 77, 126) :
          hover_ == i ? Color(iconAlpha, 59, 53, 74) :
          Busy() ? Color(iconAlpha, 65, 32, 43) : Color(iconAlpha, 40, 38, 51);
      Capsule(g, x, kRow, i == 0 ? 40.f : 22.f, 22.f, fill, Color(0, 0, 0, 0));
    }
    Icon(g, i, iconAlpha, Busy(), processing);
  }
  if (tooltip_ && hover_ >= 0 && p == 1) {
    std::wstring text;
    if (Busy()) {
      if (hover_ == 1) text = language_ == "uk" ? L"Скасувати" : language_ == "ru" ? L"Отмена" : L"Cancel";
      else if (!processing) text = language_ == "uk" ? L"Завершити" : language_ == "ru" ? L"Завершить" : L"Stop";
    } else if (hover_ == 0) {
      text = language_ == "uk" ? L"Диктувати" : language_ == "ru" ? L"Диктовка" : L"Dictate";
      if (!shortcut_.empty()) text += L"   " + shortcut_;
    } else if (hover_ == 1) text = language_ == "uk" ? L"Буфер обміну" : language_ == "ru" ? L"Буфер" : L"Clipboard";
    else text = language_ == "uk" ? L"Нотатки" : language_ == "ru" ? L"Заметки" : L"Notes";
    if (!text.empty()) Label(g, text, 16.f, 11.f, Color(255, 248, 247, 255), true);
  }
}

bool DictationBar::Create(HWND owner, const std::string& language,
                          std::function<void(std::string)> action) {
  Gdiplus::GdiplusStartupInput input;
  if (Gdiplus::GdiplusStartup(&gdiplus_, &input, nullptr) != Gdiplus::Ok)
    return false;
  language_ = language;
  action_ = std::move(action);
  WNDCLASSW wc{};
  wc.lpfnWndProc = WindowProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
  wc.lpszClassName = kClass;
  if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
    return false;
  hwnd_ = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST |
                             WS_EX_LAYERED,
                         kClass, L"Oh My System", WS_POPUP, 0, 0, 1, 1, nullptr,
                         nullptr, wc.hInstance, this);
  if (!hwnd_ || !Render()) return false;
  Show(IsWindowVisible(owner) != FALSE);
  return true;
}

void DictationBar::ReleaseFrame() {
  if (frame_dc_ && previous_bitmap_) SelectObject(frame_dc_, previous_bitmap_);
  if (frame_bitmap_) DeleteObject(frame_bitmap_);
  if (frame_dc_) DeleteDC(frame_dc_);
  frame_dc_ = nullptr;
  frame_bitmap_ = nullptr;
  previous_bitmap_ = nullptr;
  pixels_ = nullptr;
}

DictationBar::~DictationBar() {
  ReleaseFrame();
  if (hwnd_) DestroyWindow(hwnd_);
  if (gdiplus_) Gdiplus::GdiplusShutdown(gdiplus_);
}

void DictationBar::Show(bool visible) {
  if (!hwnd_) return;
  visible_ = visible;
  if (state_ != "idle") return;
  KillTimer(hwnd_, kTip);
  KillTimer(hwnd_, kFrame);
  KillTimer(hwnd_, kLeave);
  opening_ = tooltip_ = false;
  progress_ = 0;
  hover_ = pressed_ = -1;
  if (visible) Render();
  ShowWindow(hwnd_, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
}

void DictationBar::SetLanguage(const std::string& language) {
  language_ = language;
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
  // Retain one premultiplied surface across voice samples and animation frames.
  if (!frame_dc_ || frame_size_.cx != size.cx || frame_size_.cy != size.cy) {
    ReleaseFrame();
    BITMAPINFO dib{};
    dib.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    dib.bmiHeader.biWidth = size.cx;
    dib.bmiHeader.biHeight = -size.cy;
    dib.bmiHeader.biPlanes = 1;
    dib.bmiHeader.biBitCount = 32;
    frame_dc_ = CreateCompatibleDC(nullptr);
    if (!frame_dc_) return false;
    frame_bitmap_ = CreateDIBSection(frame_dc_, &dib, DIB_RGB_COLORS, &pixels_, nullptr, 0);
    if (!frame_bitmap_) { ReleaseFrame(); return false; }
    previous_bitmap_ = SelectObject(frame_dc_, frame_bitmap_);
    if (!previous_bitmap_) { ReleaseFrame(); return false; }
    frame_size_ = size;
  }
  {
    using namespace Gdiplus;
    Bitmap surface(size.cx, size.cy, size.cx * 4, PixelFormat32bppPARGB,
                   static_cast<BYTE*>(pixels_));
    Graphics g(&surface);
    g.Clear(Color(0, 0, 0, 0));
    g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.ScaleTransform(scale_, scale_);
    Paint(g);
  }
  POINT zero{};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  const auto sent = UpdateLayeredWindow(hwnd_, nullptr, &origin, &size, frame_dc_,
                                        &zero, 0, &blend, ULW_ALPHA);

  return sent != FALSE;
}

int DictationBar::Button(POINT cursor) const {
  if (progress_ < .95f || (state_ != "idle" && !Busy())) return -1;
  const float x = static_cast<float>(cursor.x) / scale_ - kCenter;
  const float y = static_cast<float>(cursor.y) / scale_ - kRow;
  if (std::abs(y) > 14 || std::abs(x) > 52) return -1;
  if (x <= -22) return 1;
  if (x >= 22) return Busy() && state_ != "recording" ? -1 : 2;
  return Busy() ? -1 : 0;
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
  tooltip_ = false;
  KillTimer(hwnd_, kTip);
  if (button >= 0) SetTimer(hwnd_, kTip, 350, nullptr);
  Render();
}

void DictationBar::Click(int button) {
  if (Busy()) {
    if (button == 1) action_("cancel");
    if (button == 2 && state_ == "recording") action_("toggle");
  } else if (state_ == "idle") {
    action_(button == 0 ? "toggle" : button == 1 ? "clipboard" : "notes");
  }
}

void DictationBar::Frame() {
  const auto now = GetTickCount64();
  const float delta = static_cast<float>(now - last_tick_) / 155.f;
  last_tick_ = now;
  progress_ = std::clamp(progress_ + (opening_ ? delta : -delta), 0.f, 1.f);
  if (progress_ == (opening_ ? 1.f : 0.f) &&
      state_ != "processing" && state_ != "starting") {
    KillTimer(hwnd_, kFrame);
    POINT pt{};
    if (opening_ && GetCursorPos(&pt) && ScreenToClient(hwnd_, &pt)) {
      Hover(Button(pt));
    }
  }
  Render();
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
      SetTimer(hwnd, kLeave, 170, nullptr);
      return 0;
    case WM_TIMER:
      if (wp == kLeave) {
        KillTimer(hwnd, kLeave);
        bar->Hover(-1);
        if (bar->state_ == "idle") bar->Animate(false);
      } else if (wp == kFrame) {
        bar->Frame();
      } else if (wp == kTip) {
        KillTimer(hwnd, kTip);
        bar->tooltip_ = true;
        bar->Render();
      } else if (wp == kResult) {
        bar->SetState("idle");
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
