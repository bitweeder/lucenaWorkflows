#include <lwFixture/lwFixture.hpp>

#include <cstdio>

int main() {
	std::printf("lwFixture %s on %s\n", LWF_VERSION_STRING, lwf::platform());
	return lwf::answer() == 42 ? 0 : 1;
}
