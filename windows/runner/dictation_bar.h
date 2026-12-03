#ifndef RUNNER_DICTATION_BAR_H_
#define RUNNER_DICTATION_BAR_H_

#include <windows.h>

#include <functional>

// A separate, non-activating surface keeps the focused editor as the target
// of Windows voice typing. IslandBot never opens a microphone here.
class DictationBar {
 public:
  DictationBar() = default;
  ~DictationBar();
  DictationBar(const DictationBar&) = delete;
  DictationBar& operator=(const DictationBar&) = delete;
  bool Create(HWND owner, bool english, std::function<void(bool)> open_panel);
  void Show(bool visible);
  void SetEnglish(bool english);

 private:
  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  bool Render();
  int Button(POINT cursor) const;
  void Animate(bool opening);
  void Hover(int button);
  void Click(int button);

  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_ = 0;
  std::function<void(bool)> open_panel_;
  bool english_ = false;
  bool opening_ = false;
  bool failed_ = false;
  float progress_ = 0;
  float scale_ = 1;
  ULONGLONG last_tick_ = 0;
  int hover_ = -1;
  int pressed_ = -1;
};

#endif  // RUNNER_DICTATION_BAR_H_
