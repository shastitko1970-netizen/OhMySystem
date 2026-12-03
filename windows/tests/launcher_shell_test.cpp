// From the repository root in a Visual Studio developer prompt:
// cl /std:c++20 /EHsc /W4 /WX /DNOMINMAX windows\tests\launcher_shell_test.cpp user32.lib
// Reads repository metadata only. No real window, key, desktop or shell actions.
#include "../runner/launcher_shell.h"
#include <cassert>
#include <filesystem>

int main() {
  using namespace launcher::shell;
  assert(Literal(L"O'Neil", false) == L"O''Neil");
  assert(Literal(L"_%[", true) == L"[_][%][[]");
  assert(Document(L"X.PdF"));
  assert(!Document(L"report.pdf.exe"));
  assert(!Document(L"shortcut.lnk"));
  assert(LocalAttributes(L"\\\\server\\share\\file.txt") == INVALID_FILE_ATTRIBUTES);
  assert(LocalAttributes(L"C:\\..\\file.txt") == INVALID_FILE_ATTRIBUTES);

  const auto base = std::filesystem::current_path() / L"windows";
  const std::vector<std::wstring> roots{(base / L"runner").wstring()};
  const std::wstring query = L"Launcher_Shell.h";
  Results results{roots, query, {}};
  results.Shallow();
  assert(results.matches.size() == 1 && !results.matches.front().openable);
  results.Add(results.matches.front().path);
  assert(results.matches.size() == 1);
  std::atomic<unsigned> latest{4};
  Results stale{roots, query, {}, &latest, 4};
  assert(!stale.Cancelled());
  ++latest;
  assert(stale.Cancelled());
  stale.Add(results.matches.front().path);
  stale.Shallow();
  assert(stale.matches.empty());
  Results current{roots, query, {}, &latest, 5};
  current.Shallow();
  assert(current.matches.size() == 1);
  assert(current.matches.front().path == results.matches.front().path);
  const std::wstring outside_query = L"CMakeLists.txt";
  Results outside{roots, outside_query, {}};
  outside.Add((base / L"CMakeLists.txt").wstring());
  assert(outside.matches.empty());
  Target empty;
  assert(!empty.Apply("windowCenter"));
  assert(!Desktop("unknown"));
}
