#ifndef RUNNER_GDIPLUS_INCLUDE_H_
#define RUNNER_GDIPLUS_INCLUDE_H_

// The GDI+ headers rely on the min / max macros, but this project defines
// NOMINMAX: bring the std versions into the Gdiplus namespace first.
// The headers themselves warn under /W4 /WX, so their warning level is lowered
// separately.
#include <windows.h>
#include <objidl.h>

#include <algorithm>

namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus

#pragma warning(push, 0)
#include <gdiplus.h>
#pragma warning(pop)

#endif  // RUNNER_GDIPLUS_INCLUDE_H_
