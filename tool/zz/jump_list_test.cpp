// TEMPORARY: writes a jump list with recents through the real code.
#include <objbase.h>
#include <cstdio>
#include <string>
#include "jump_list.h"
int wmain(int argc, wchar_t** argv) {
  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  std::vector<std::string> removed;
  std::vector<jump_list::Entry> none;
  if (argc > 1) {
    HRESULT hr = jump_list::Update(none, none, L"", &removed);
    printf("delete 0x%08lX\n", hr);
    return hr == S_OK ? 0 : 1;
  }
  std::vector<jump_list::Entry> commands = {{"flutify:toggle", L"\u64ad\u653e/\u6682\u505c"}, {"flutify:next", L"\u4e0b\u4e00\u9996"}, {"flutify:previous", L"\u4e0a\u4e00\u9996"}};
  std::vector<jump_list::Entry> recents = {{"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M", L"\u6b4c\u5355\u4e00"}, {"spotify:album:4aawyAB9vmqN3uQ7FjRGTy", L"Album"}, {"spotify:artist:bad id\"", L"refused"}};
  HRESULT hr = jump_list::Update(commands, recents, L"\u6700\u8fd1\u64ad\u653e", &removed);
  printf("update 0x%08lX removed %zu\n", hr, removed.size());
  return hr == S_OK ? 0 : 1;
}
