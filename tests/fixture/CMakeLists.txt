#[[#############################################################################

    Lucena Workflows
    “tests/fixture/CMakeLists.txt”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	A minimal project that uses every CMake module in this repository, built
	by `.github/workflows/self-test.yml` and `tests/run-tests.sh`. It takes the
	modules from this checkout rather than through FetchContent, so it tests
	them as they are. `LWF_KIND` picks the package kind: HEADER_ONLY (an
	interface library) or LIBRARY (a static library).

#]]

cmake_minimum_required (VERSION 3.30...4.3.2)

include ("${CMAKE_CURRENT_SOURCE_DIR}/cmake/Version.cmake")

if (PROJECT_VERSION_TWEAK)
	set (LWF_VERSION ${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}.${PROJECT_VERSION_PATCH}.${PROJECT_VERSION_TWEAK})
else()
	set (LWF_VERSION ${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}.${PROJECT_VERSION_PATCH})
endif()

list (APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../../cmake")

include (LucenaFlagDefaults)

project ("lwFixture"
	VERSION ${LWF_VERSION}
	DESCRIPTION "lucenaWorkflows test fixture"
	LANGUAGES CXX)

include (LucenaProject)
lucena_project_defaults (CXX_STANDARD 20 MSVC_LATEST)

include (LucenaTargetDefaults)

include (LucenaVersion)
lucena_generate_files ("${PROJECT_SOURCE_DIR}")

include (CTest)

set (LWF_KIND "HEADER_ONLY" CACHE STRING "HEADER_ONLY or LIBRARY")

#	`self-test.yml` passes its configure arguments on several lines, this flag
#	first, to check that every line arrives, lists intact, on every platform.
#	On Windows, the Visual Studio environment replay once cut such an input to
#	its first line.
if (LWF_CHECK_ARGS)
	list (LENGTH LWF_EXPECT_LIST LWF_count)

	if (NOT LWF_KIND STREQUAL "LIBRARY" OR NOT LWF_count EQUAL 3)
		message (FATAL_ERROR "Configure arguments went missing: LWF_KIND=“${LWF_KIND}”, LWF_EXPECT_LIST=“${LWF_EXPECT_LIST}”")
	endif()
endif()

if (LWF_KIND STREQUAL "HEADER_ONLY")
	add_library (lwFixture INTERFACE)
	set (LWF_SCOPE INTERFACE)
else()
	add_library (lwFixture STATIC src/lwFixture.cpp)
	target_compile_definitions (lwFixture PUBLIC LWF_COMPILED=1)
	set (LWF_SCOPE PUBLIC)
	#	It’s packaged, so its objects have to suit any linker.
	lucena_target_defaults (lwFixture NO_LTO)
endif()

add_library (lwFixture::lwFixture ALIAS lwFixture)

target_include_directories (
	lwFixture
	${LWF_SCOPE}
		$<BUILD_INTERFACE:${PROJECT_SOURCE_DIR}/include>
		$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>
)

lucena_target_cxx_standard (lwFixture ${LWF_SCOPE} MINIMUM 20)

include (LucenaPackage)

lucena_install_package (
	KIND ${LWF_KIND}
	TARGETS lwFixture
	HEADERS include/lwFixture
	PLATFORM_PREFIX LWF
	VENDOR "Lucena"
)

include (LucenaFormat)
lucena_add_format_targets (PATTERNS include/*.hpp src/*.cpp tests/*.cpp consumer/*.cpp)

include (LucenaIdeSources)
lucena_add_ide_sources (lwFixtureSources)

if (BUILD_TESTING)
	add_subdirectory (tests)
endif()
