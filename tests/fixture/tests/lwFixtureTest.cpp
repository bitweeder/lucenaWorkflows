#include <lwFixture/lwFixture.hpp>

#include <gtest/gtest.h>

#include <string_view>

TEST(lwFixture, Answer) { EXPECT_EQ(lwf::answer(), 42); }

TEST(lwFixture, Version) {
	EXPECT_FALSE(std::string_view(LWF_VERSION_STRING).empty());
}

TEST(lwFixture, Platform) {
	EXPECT_FALSE(std::string_view(lwf::platform()).empty());
}
