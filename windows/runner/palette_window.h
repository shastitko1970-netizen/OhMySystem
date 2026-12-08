#pragma once
#include "edge_region.h"
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <algorithm>
#include <memory>

// Standalone rendering host. Requests travel only over the parent-owned
// anonymous pipes. The host owns no system integrations or global keys.
class PaletteWindow {
  using Value = flutter::EncodableValue;
  using Channel = flutter::MethodChannel<Value>;
  HWND window_ = nullptr;
  HWND child_ = nullptr;
  HWND previous_ = nullptr;
  DWORD parent_pid_ = 0;
  bool attached_ = false;
  int size_index_ = 1;
  int edge_size_ = 0;
  int voice_offset_ = 0;
  bool ready_ = false;
  bool shown_ = false;
  bool pending_ = false;
  static constexpr UINT kCheckFocus = WM_APP + 1;
  static constexpr UINT_PTR kMove = 1;
  ULONGLONG move_start_ = 0;
  POINT move_from_{}, move_to_{};
  std::unique_ptr<flutter::FlutterViewController> view_;
  std::unique_ptr<Channel> bridge_;
  static LRESULT CALLBACK Proc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_NCCREATE) SetWindowLongPtr(h, GWLP_USERDATA,
      reinterpret_cast<LONG_PTR>(reinterpret_cast<CREATESTRUCT*>(l)->lpCreateParams));
    auto* self = reinterpret_cast<PaletteWindow*>(GetWindowLongPtr(h, GWLP_USERDATA));
    if (self) {
      if (m == WM_TIMER && w == kMove) {
        self->StepMove();
        return 0;
      }
      if (m == WM_CLOSE) {
        self->Hide(true);
        return 0;
      }
      if (m == WM_ACTIVATE && LOWORD(w) == WA_INACTIVE && self->shown_)
        PostMessageW(h, kCheckFocus, 0, 0);
      if (m == kCheckFocus) {
        // SetWindowRgn and the child view can emit intermediate activation
        // changes while the attached Launcher opens a full-size panel.
        const HWND foreground = GetForegroundWindow();
        if (self->shown_ && foreground && foreground != h &&
            GetAncestor(foreground, GA_ROOTOWNER) != h)
          self->Hide(false);
        return 0;
      }
      if (m == WM_SETFOCUS && self->child_) SetFocus(self->child_);
      if (m == WM_ERASEBKGND) return 1;
      if (self->view_) {
        auto handled = self->view_->HandleTopLevelWindowProc(h,m,w,l);
        if (handled) return *handled;
      }
    }
    return DefWindowProc(h,m,w,l);
  }
  void Release() {
    if (bridge_) bridge_->SetMethodCallHandler(nullptr);
    bridge_.reset();
    child_ = nullptr;
    ready_ = false;
    auto old = std::move(view_);
    old.reset();
  }
  void StepMove() {
    const double t = (std::min)(1.0, (GetTickCount64() - move_start_) / 180.0);
    const double eased = 1 - (1 - t) * (1 - t) * (1 - t);
    SetWindowPos(window_, nullptr,
        move_from_.x + static_cast<int>((move_to_.x - move_from_.x) * eased),
        move_from_.y + static_cast<int>((move_to_.y - move_from_.y) * eased),
        0, 0, SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOSIZE);
    if (t >= 1) KillTimer(window_, kMove);
  }
  void Place(bool animate = false) {
    KillTimer(window_, kMove);
    POINT p{};
    if (!attached_) GetCursorPos(&p);
    MONITORINFO mi{sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST), &mi);
    auto r = mi.rcWork;
    const bool new_monitor = MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST) !=
        MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST);
    if (new_monitor) {
      SetWindowPos(window_,nullptr,r.left+8,r.top+8,0,0,SWP_NOACTIVATE|SWP_NOSIZE|SWP_NOZORDER);
    }
    int dpi = static_cast<int>(GetDpiForWindow(window_));
    constexpr int widths[] = {514, 696, 816, 960};
    constexpr int heights[] = {248, 456, 540, 640};
    const int size = attached_ ? edge_size_ : size_index_ + 1;
    const int offset = attached_ ? MulDiv(voice_offset_, dpi, 96) : 0;
    const int w = (std::min)(MulDiv(widths[size], dpi, 96),
                             static_cast<int>(r.right-r.left)-24);
    const int h = (std::min)(MulDiv(heights[size], dpi, 96),
                             static_cast<int>(r.bottom-r.top)-24-offset);
    const int top = attached_ ? r.top + offset : (r.top+r.bottom-h)/2;
    const int left = (r.left+r.right-w)/2;
    RECT old{};
    GetWindowRect(window_, &old);
    if (child_ && old.left == left && old.top == top &&
        old.right-old.left == w && old.bottom-old.top == h) return;
    BOOL motion = FALSE;
    if (animate && !new_monitor && shown_)
      SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &motion, 0);
    const bool move = motion && (old.left != left || old.top != top);
    SetWindowPos(window_,HWND_TOPMOST,move ? old.left : left,
                 move ? old.top : top,w,h,SWP_NOACTIVATE);
    const int corner=MulDiv(36,dpi,96);
    const int lip=MulDiv(13,dpi,96);
    auto region=attached_ && !offset ? OmsEdge(lip,w-2*lip,h,dpi/96.,lip)
                                    : CreateRoundRectRgn(0,0,w+1,h+1,corner,corner);
    if (!SetWindowRgn(window_,region,TRUE)) DeleteObject(region);
    if (child_) SetWindowPos(child_, nullptr, 0, 0, w, h,
                            SWP_NOACTIVATE | SWP_NOZORDER);
    if (move) {
      move_from_ = {old.left, old.top};
      move_to_ = {left, top};
      move_start_ = GetTickCount64();
      if (!SetTimer(window_, kMove, 15, nullptr))
        SetWindowPos(window_, nullptr, left, top, 0, 0,
                     SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOSIZE);
    }
  }
 public:
  ~PaletteWindow() {
    if (!window_) return;
    SetWindowLongPtr(window_,GWLP_USERDATA,0);
    Release();
    DestroyWindow(window_);
  }
  bool active() const { return pending_ || shown_; }
  void Hide(bool restore) {
    if(!active()) return;
    shown_=pending_=false;
    KillTimer(window_, kMove);
    bool ours = GetForegroundWindow()==window_;
    ShowWindow(window_,SW_HIDE);
    if (bridge_ && ready_) bridge_->InvokeMethod("dismiss",nullptr);
    if (restore && ours && previous_ && IsWindow(previous_)) SetForegroundWindow(previous_);
  }
  bool Create() {
    if(!window_) {
      WNDCLASS wc{};
      wc.hInstance=GetModuleHandle(nullptr);
      wc.lpfnWndProc=Proc;
      wc.lpszClassName=L"OMS_LAUNCHER_WINDOW";
      wc.hCursor=LoadCursor(nullptr,IDC_ARROW);
      RegisterClass(&wc);
      window_=CreateWindowEx(WS_EX_TOOLWINDOW|WS_EX_TOPMOST|WS_EX_LAYERED,
        wc.lpszClassName,L"OMS Launcher",WS_POPUP|WS_CLIPCHILDREN,
        0,0,640,420,nullptr,nullptr,wc.hInstance,this);
      if (!window_) return false;
      SetLayeredWindowAttributes(window_,0,255,LWA_ALPHA);
    }
    previous_=GetForegroundWindow();
    Place();
    {
      RECT rect{};
      GetClientRect(window_, &rect);
      flutter::DartProject project(L"data");
      project.set_dart_entrypoint("launcherMain");
      view_=std::make_unique<flutter::FlutterViewController>(rect.right,rect.bottom,project);
      if(!view_->engine() || !view_->view()) {pending_=false; Release(); return false;}
      child_=view_->view()->GetNativeWindow();
      SetParent(child_,window_);
      MoveWindow(child_,0,0,rect.right,rect.bottom,TRUE);
      auto messenger=view_->engine()->messenger();
      bridge_=std::make_unique<Channel>(messenger,"oms/palette",&flutter::StandardMethodCodec::GetInstance());
      bridge_->SetMethodCallHandler([this](const auto& call,auto result) {
        if(call.method_name()=="ready") {ready_=true;}
        else if(call.method_name()=="attach" && call.arguments()) {
          if (const auto mode=std::get_if<bool>(call.arguments())) {
            attached_=*mode;
            Place(true);
            view_->ForceRedraw();
          }
        }
        else if(call.method_name()=="voiceOffset" && call.arguments()) {
          if (const auto offset=std::get_if<int>(call.arguments())) {
            voice_offset_=std::clamp(*offset, 0, 54);
            if (shown_ && attached_) Place(true);
          }
        }
        else if(call.method_name()=="toggle") {
          const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
          const bool context = args && args->size() > 13 &&
                               std::holds_alternative<std::string>(args->at(12));
          if(active() && !context) Hide(true);
          else {
            if (args && args->size() > 4) {
              attached_=args->size()>8 && std::get_if<bool>(&args->at(7)) && std::get<bool>(args->at(7));
              if (const auto* preset = std::get_if<int>(&args->at(4)))
                size_index_ = std::clamp(*preset, 0, 2);
              edge_size_ = voice_offset_ = 0;
              if (args->size() > 14) {
                if (const auto* options = std::get_if<flutter::EncodableMap>(&args->at(13))) {
                  if (const auto it = options->find(Value("edgeSize")); it != options->end())
                    if (const auto* size = std::get_if<int>(&it->second))
                      edge_size_ = std::clamp(*size, 0, 3);
                  if (const auto it = options->find(Value("voiceOffset")); it != options->end())
                    if (const auto* offset = std::get_if<int>(&it->second))
                      voice_offset_ = std::clamp(*offset, 0, 54);
                }
              }
              if (args->size() > 12) {
                if (const auto* pid = std::get_if<int>(&args->at(11)); pid && *pid > 0)
                  parent_pid_ = static_cast<DWORD>(*pid);
              }
            }
            if (!active()) previous_=GetForegroundWindow();
            Place();
            pending_=true;
            bridge_->InvokeMethod("present",std::make_unique<Value>(*call.arguments()));
          }
        }
        else if(call.method_name()=="painted" && pending_) {
          pending_=false;
          shown_=true;
          ShowWindow(window_,SW_SHOW);
          if (GetForegroundWindow() != window_) SetForegroundWindow(window_);
          if (GetForegroundWindow() == window_) SetFocus(child_);
          else if (shown_ && GetForegroundWindow() == previous_)
            bridge_->InvokeMethod("activate", nullptr);
          view_->ForceRedraw();
        } else if (call.method_name() == "allowParentForeground") {
          // The foreground Launcher grants only its own parent a handoff
          // after the user explicitly opens an app from the tray.
          if (parent_pid_ && GetForegroundWindow() == window_)
            AllowSetForegroundWindow(parent_pid_);
        } else if(call.method_name()=="hide") Hide(true);
        result->Success();
      });
      view_->ForceRedraw();
    }
    return true;
  }
};
