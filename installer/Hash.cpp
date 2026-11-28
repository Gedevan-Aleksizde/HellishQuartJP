#define HQJP_SUPPORT_TEST
#include "Support.cpp"
struct stack_t {
  stack_t *next;
  wchar_t text[1];
};
static std::wstring pop(stack_t **top) {
  if (!*top)
    return L"";
  auto old = *top;
  std::wstring s = old->text;
  *top = old->next;
  GlobalFree(old);
  return s;
}
extern "C" __declspec(dllexport) void __cdecl Verify(HWND, int size, wchar_t *,
                                                     stack_t **top, void *) {
  auto path = pop(top), expected = pop(top);
  std::wstring result = L"0";
  try {
    if (hq::digestValid(expected) && hq::hash(path) == hq::lower(expected))
      result = L"1";
  } catch (...) {
  }
  auto item =
      (stack_t *)GlobalAlloc(GPTR, sizeof(stack_t) + size * sizeof(wchar_t));
  if (!item)
    return;
  lstrcpynW(item->text, result.c_str(), size);
  item->next = *top;
  *top = item;
}
