#[[#############################################################################

    Lucena Workflows
    “LucenaProject.cmake”
    Copyright © 2018-2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	Project-wide defaults for Lucena C++ projects. Include it from the root
	`CMakeLists.txt`, after `project()`:

		include (LucenaProject)
		lucena_project_defaults ([CXX_STANDARD <n>] [MSVC_LATEST])

	Including it rejects in-source builds and includes `GNUInstallDirs`.
	`lucena_project_defaults`:
	- sets `CMAKE_CXX_STANDARD` (default 26) unless the user set it,
	  `CMAKE_CXX_STANDARD_REQUIRED` OFF and `CMAKE_CXX_EXTENSIONS` OFF, unless
	  the user set those
	- with `MSVC_LATEST`, leaves `CMAKE_CXX_STANDARD` unset for MSVC-style
	  front ends (MSVC and clang-cl). Use it when a target gives those
	  `/std:c++latest` itself: a CMake without the requested mode for MSVC
	  turns the default into an older `/std:` flag, which `/std:c++latest` then
	  overrides with warning D9025.
	- hides symbols by default (`CMAKE_CXX_VISIBILITY_PRESET hidden`,
	  `CMAKE_VISIBILITY_INLINES_HIDDEN`)
	- turns off C++ module scanning (`CMAKE_CXX_SCAN_FOR_MODULES`) for the
	  project’s own targets. With it on, Ninja runs a dependency scan for every
	  source, and toolchains that support `import std` can build the Standard
	  Library’s module for targets that don’t use it (clang-cl warns about the
	  MSVC STL’s `std.ixx` hundreds of times). Projects that use modules set it
	  back on for their targets.

	`LUCENA_MSVC_FRONTEND` is a generator expression that is true for
	MSVC-style front ends, for use in interface options.

#]]

#	Not GLOBAL: this file sets variables, which every project that includes it
#	needs, including two added side by side by the same parent.
include_guard (DIRECTORY)

#	Standard install directories (`CMAKE_INSTALL_INCLUDEDIR` and the like).
include (GNUInstallDirs)

#	CMake has already written a few files by now, but stop before it writes
#	more.
if ("${CMAKE_SOURCE_DIR}" STREQUAL "${CMAKE_BINARY_DIR}")
	message (FATAL_ERROR "In-source builds are not allowed. "
		"Create a separate directory for build files, e.g. `cmake -S . -B build`.")
endif()

set (LUCENA_MSVC_FRONTEND "$<STREQUAL:$<CXX_COMPILER_FRONTEND_VARIANT>,MSVC>")

macro (lucena_project_defaults)
	cmake_parse_arguments (_lucena_pd "MSVC_LATEST" "CXX_STANDARD" "" ${ARGN})

	if (NOT _lucena_pd_CXX_STANDARD)
		set (_lucena_pd_CXX_STANDARD 26)
	endif()

	if (NOT DEFINED CMAKE_CXX_STANDARD
			AND NOT (_lucena_pd_MSVC_LATEST
				AND CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC"))
		set (CMAKE_CXX_STANDARD ${_lucena_pd_CXX_STANDARD})
	endif()

	if (NOT DEFINED CMAKE_CXX_STANDARD_REQUIRED)
		set (CMAKE_CXX_STANDARD_REQUIRED OFF)
	endif()

	if (NOT DEFINED CMAKE_CXX_EXTENSIONS)
		set (CMAKE_CXX_EXTENSIONS OFF)
	endif()

	set (CMAKE_CXX_VISIBILITY_PRESET hidden)
	set (CMAKE_VISIBILITY_INLINES_HIDDEN ON)
	set (CMAKE_CXX_SCAN_FOR_MODULES OFF)

	unset (_lucena_pd_MSVC_LATEST)
	unset (_lucena_pd_CXX_STANDARD)
	unset (_lucena_pd_UNPARSED_ARGUMENTS)
	unset (_lucena_pd_KEYWORDS_MISSING_VALUES)
endmacro()
