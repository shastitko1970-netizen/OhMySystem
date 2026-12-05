#ifndef RUNNER_DICTATION_BAR_H_
#define RUNNER_DICTATION_BAR_H_

#include <windows.h>

#include <array>
#include <functional>
#include <string>

namespace Gdiplus { class Graphics; }

// This surface never takes keyboard focus. All capture and paste decisions
// belong to the owner, which supplies actual microphone levels.
class DictationBar {
 public:
  DictationBar() = default;
  ~DictationBar();
  DictationBar(const DictationBar&) = delete;
  DictationBar& operator=(const DictationBar&) = delete;
  bool Create(HWND owner, const std::string& language, std::function<void(std::string)> action);
  void Show(bool visible);
  void SetLanguage(const std::string& language);
  void SetShortcut(const std::string& text);
  void SetState(const std::string& state, double level = 0);

 private:
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  bool Render();
  void ReleaseFrame();
  HDC frame_dc_ = nullptr;
  HBITMAP frame_bitmap_ = nullptr;
  HGDIOBJ previous_bitmap_ = nullptr;
  void* pixels_ = nullptr;
  SIZE frame_size_{};
  ULONGLONG recorded_at_ = 0;
  int Button(POINT cursor) const;
  void Animate(bool opening);
  void Hover(int button);
  void Click(int button);
  void Frame();
  bool Busy() const;
  void Paint(Gdiplus::Graphics& g);

  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_ = 0;
  std::function<void(std::string)> action_;
  std::string state_ = "idle";
  std::wstring shortcut_;
  std::array<float, 17> samples_{};
  std::string language_ = "en";
  bool opening_ = false;
  bool visible_ = false;
  bool tooltip_ = false;
  float progress_ = 0;
  float scale_ = 1;
  ULONGLONG last_tick_ = 0;
  int hover_ = -1;
  int pressed_ = -1;
};

#endif  // RUNNER_DICTATION_BAR_H_
