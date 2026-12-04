#pragma once

#include <lwFixture/lwfVersion.hpp>

namespace lwf {

#if defined(LWF_COMPILED)
int answer();
#else
inline int answer() { return 42; }
#endif

constexpr char const *platform() { return LWF_PACKAGING_API; }

} // namespace lwf
