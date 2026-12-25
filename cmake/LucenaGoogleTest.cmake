#[[#############################################################################

    Lucena Workflows
    “LucenaGoogleTest.cmake”
    Copyright © 2018-2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_fetch_googletest ([VERSION <tag>])

	Fetches GoogleTest (default `v1.18.0`) with FetchContent, makes it
	available, and includes CMake’s `GoogleTest` module, for
	`gtest_discover_tests`. `googletest_SOURCE_DIR` and `googletest_BINARY_DIR`
	are set in the caller’s scope, as `FetchContent_MakeAvailable` would. It
	sets up GoogleTest the way a project that installs and packages its own
	targets needs:
	- `INSTALL_GTEST` is off, so `cmake --install`, and so the package, never
	  picks up GoogleTest
	- `gtest_force_shared_crt` is on, so GoogleTest uses the same Windows
	  runtime as the project
	- with MSVC-style front ends (MSVC and clang-cl), GoogleTest’s targets
	  don’t pass their `cxx_std_17` on to their users. CMake would turn it into
	  `/std:c++17`, which can’t be merged with a `/std:c++latest` from another
	  interface, so a test would get both (warning D9025). Each test target
	  chooses its own mode anyway; GoogleTest itself still builds at C++17.

	GoogleTest’s own CMake gives MSVC-style compilers `-W4 -WX`, so a new
	compiler warning in its sources fails the build; that’s why the default is
	pinned. v1.17.0 tripped clang-cl 22’s `-Wcharacter-conversion`.

	It’s fetched from `LUCENA_GOOGLETEST_REPOSITORY`, a cache variable that
	defaults to GitHub; set it to use a mirror. To use a local checkout, set
	FetchContent’s own `FETCHCONTENT_SOURCE_DIR_GOOGLETEST`.

	lucena_discover_tests (<target> [<gtest_discover_tests arguments>...])

	`gtest_discover_tests` with a 60-second `DISCOVERY_TIMEOUT` instead of 5,
	unless the arguments give one. It lists the tests by running the
	executable right after linking it, and a Windows runner can be slow to
	start one while it’s scanned: 5 seconds once ran out there, with no output.
	A real hang still fails, only later.

#]]

include_guard (GLOBAL)

include (FetchContent)

function (lucena_fetch_googletest)
	cmake_parse_arguments (PARSE_ARGV 0 LUCENA "" "VERSION" "")

	if (NOT LUCENA_VERSION)
		set (LUCENA_VERSION v1.18.0)
	endif()

	set (
		LUCENA_GOOGLETEST_REPOSITORY "https://github.com/google/googletest.git"
		CACHE STRING "The Git repository to fetch GoogleTest from"
	)

	FetchContent_Declare (
		googletest
		GIT_REPOSITORY "${LUCENA_GOOGLETEST_REPOSITORY}"
		GIT_TAG ${LUCENA_VERSION}
		GIT_SHALLOW TRUE
	)

	set (gtest_force_shared_crt ON CACHE BOOL "" FORCE)
	set (INSTALL_GTEST OFF CACHE BOOL "" FORCE)

	FetchContent_MakeAvailable (googletest)

	#	FetchContent sets these in the calling scope, which is this function’s;
	#	pass them on, since callers use them (e.g. for GoogleTest’s include
	#	directory in `try_compile`).
	foreach (LUCENA_var IN ITEMS googletest_SOURCE_DIR googletest_BINARY_DIR googletest_POPULATED)
		set (${LUCENA_var} "${${LUCENA_var}}" PARENT_SCOPE)
	endforeach()

	if (CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
		foreach (LUCENA_target IN ITEMS gtest gtest_main gmock gmock_main)
			if (TARGET ${LUCENA_target})
				set_property (
					TARGET ${LUCENA_target} PROPERTY INTERFACE_COMPILE_FEATURES ""
				)
			endif()
		endforeach()
	endif()
endfunction()

function (lucena_discover_tests LUCENA_target)
	set (LUCENA_timeout DISCOVERY_TIMEOUT 60)

	if ("DISCOVERY_TIMEOUT" IN_LIST ARGN)
		set (LUCENA_timeout)
	endif()

	gtest_discover_tests (${LUCENA_target} ${ARGN} ${LUCENA_timeout})
endfunction()

#	Outside the function, so `gtest_discover_tests` is visible to the caller.
include (GoogleTest)
