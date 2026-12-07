cmake_minimum_required (VERSION 3.30...4.3.2)

project (lwFixtureConsumer LANGUAGES CXX)

find_package (lwFixture 1 CONFIG REQUIRED)

#	As in the fixture: `self-test.yml` passes the consumer's arguments on two
#	lines, this flag first, to check that both arrive.
if (LWF_CHECK_ARGS)
	list (LENGTH LWF_EXPECT_LIST LWF_count)

	if (NOT LWF_count EQUAL 2)
		message (FATAL_ERROR "Consumer arguments went missing: LWF_EXPECT_LIST=“${LWF_EXPECT_LIST}”")
	endif()
endif()

add_executable (lwFixtureConsumer main.cpp)
target_link_libraries (lwFixtureConsumer PRIVATE lwFixture::lwFixture)
