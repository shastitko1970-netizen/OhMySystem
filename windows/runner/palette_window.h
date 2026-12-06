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
  bool ready_ = false;
  bool shown_ = false;
  bool pending_ = false;
  static constexpr UINT kCheckFocus = WM_APP + 1;
  std::unique_ptr<flutter::FlutterViewController> view_;
  std::unique_ptr<Channel> bridge_;
  static LRESULT CALLBACK Proc(HWND h, UINT m, WPARAM w, LPARAM l) {
    if (m == WM_NCCREATE) SetWindowLongPtr(h, GWLP_USERDATA,
      reinterpret_cast<LONG_PTR>(reinterpret_cast<CREATESTRUCT*>(l)->lpCreateParams));
    auto* self = reinterpret_cast<PaletteWindow*>(GetWindowLongPtr(h, GWLP_USERDATA));
    if (self) {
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
  void Place() {
    POINT p{};
    if (!attached_) GetCursorPos(&p);
    MONITORINFO mi{sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST), &mi);
    auto r = mi.rcWork;
    if (MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST) !=
        MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST)) {
      SetWindowPos(window_,nullptr,r.left+8,r.top+8,0,0,SWP_NOACTIVATE|SWP_NOSIZE|SWP_NOZORDER);
    }
    int dpi = static_cast<int>(GetDpiForWindow(window_));
    const int w = (std::min)(MulDiv(attached_ ? 514 : size_index_ == 0 ? 696 : size_index_ == 1 ? 816 : 960,dpi,96),static_cast<int>(r.right-r.left)-24);
    const int h = (std::min)(MulDiv(attached_ ? 248 : size_index_ == 0 ? 456 : size_index_ == 1 ? 540 : 640,dpi,96),static_cast<int>(r.bottom-r.top)-24);
    const int top=attached_ ? r.top : (r.top+r.bottom-h)/2;
    RECT old{};
    GetWindowRect(window_, &old);
    if (child_ && old.left == (r.left+r.right-w)/2 && old.top == top &&
        old.right-old.left == w && old.bottom-old.top == h) return;
    SetWindowPos(window_,HWND_TOPMOST,(r.left+r.right-w)/2,top,
                 w,h,SWP_NOACTIVATE);
    const int corner=MulDiv(36,dpi,96);
    const int lip=MulDiv(13,dpi,96);
    auto region=attached_ ? OmsEdge(lip,w-2*lip,h,dpi/96.,lip) : CreateRoundRectRgn(0,0,w+1,h+1,corner,corner);
    if (!SetWindowRgn(window_,region,TRUE)) DeleteObject(region);
    if (child_) SetWindowPos(child_, nullptr, 0, 0, w, h,
                            SWP_NOACTIVATE | SWP_NOZORDER);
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
            Place();
            view_->ForceRedraw();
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
              if (const auto* preset = std::get_if<int>(&args->at(4))) size_index_ = *preset;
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
