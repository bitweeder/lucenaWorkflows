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

	and, for each target that should follow the chosen C++ version:

		lucena_target_cxx_standard (<target> <INTERFACE|PUBLIC|PRIVATE>
			[MINIMUM <n>] [MSVC_MINIMUM <version>])

	Including it rejects in-source builds and includes `GNUInstallDirs`.
	`lucena_project_defaults`:
	- chooses the C++ version, and sets `LUCENA_CXX_STANDARD` to it: that same
	  variable if it’s already set, else `CMAKE_CXX_STANDARD`, else
	  `CXX_STANDARD` (default 26). Subprojects inherit it, so one
	  `-DCMAKE_CXX_STANDARD=23` moves a whole build. A client that sets
	  `LUCENA_CXX_STANDARD` itself moves only the Lucena projects.
	- sets `CMAKE_CXX_STANDARD` to that version, and unless the user set them,
	  `CMAKE_CXX_STANDARD_REQUIRED` OFF and `CMAKE_CXX_EXTENSIONS` OFF
	- with `MSVC_LATEST`, leaves `CMAKE_CXX_STANDARD` unset for MSVC-style
	  front ends (MSVC and clang-cl), or as the user set it. Use it with
	  `lucena_target_cxx_standard`, or when a target gives those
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

	`lucena_target_cxx_standard` builds a target as the chosen version, and with
	INTERFACE or PUBLIC passes the same one on to its users, installed packages
	included. It asks CMake for `cxx_std_<n>`, except with MSVC-style front ends,
	where CMake’s choice of flag varies (4.3 gives MSVC `/std:c++latest` for
	C++23). Those get:
	- from C++26 on: `/std:c++latest`, since neither has a flag of its own for it
	- before that, MSVC: `/std:c++<n>`, but `/std:c++latest` for C++23 before
	  19.52, the first version whose C++23 mode is finished, and `/std:c++14`,
	  its oldest, for anything older
	- before that, clang-cl: `/clang:-std=c++<n>`

	There it also clears the target’s `CXX_STANDARD`, so that CMake doesn’t add
	a second flag, which would bring warning D9025, and its `CXX_EXTENSIONS`,
	which means nothing there but makes CMake add `-std:c++14` for clang-cl. For the same reason, call it
	with PRIVATE for a test or program that links such a target.
	- `MINIMUM` stops the configure if the chosen version is older.
	- `MSVC_MINIMUM` stops it if MSVC, or the MSVC that clang-cl imitates, is
	  older than this compiler version, e.g. 19.52 for toolset 14.52.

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

	if (NOT LUCENA_CXX_STANDARD)
		if (CMAKE_CXX_STANDARD)
			set (LUCENA_CXX_STANDARD ${CMAKE_CXX_STANDARD})
		else()
			set (LUCENA_CXX_STANDARD ${_lucena_pd_CXX_STANDARD})
		endif()
	endif()

	if (NOT (_lucena_pd_MSVC_LATEST
			AND CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC"))
		set (CMAKE_CXX_STANDARD ${LUCENA_CXX_STANDARD})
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

function (lucena_target_cxx_standard LUCENA_target LUCENA_scope)
	cmake_parse_arguments (PARSE_ARGV 2 LUCENA "" "MINIMUM;MSVC_MINIMUM" "")

	if (NOT LUCENA_scope MATCHES "^(INTERFACE|PUBLIC|PRIVATE)$" OR LUCENA_UNPARSED_ARGUMENTS)
		message (FATAL_ERROR "lucena_target_cxx_standard: give a target, then "
			"INTERFACE, PUBLIC or PRIVATE, and optionally MINIMUM and MSVC_MINIMUM")
	endif()

	if (NOT LUCENA_CXX_STANDARD)
		message (FATAL_ERROR "lucena_target_cxx_standard: call lucena_project_defaults first")
	endif()

	#	98 is older than 11.
	set (LUCENA_std ${LUCENA_CXX_STANDARD})
	set (LUCENA_order ${LUCENA_std})

	if (LUCENA_std EQUAL 98)
		set (LUCENA_order 3)
	endif()

	if (LUCENA_MINIMUM AND LUCENA_order LESS LUCENA_MINIMUM)
		message (FATAL_ERROR "${LUCENA_target} needs C++${LUCENA_MINIMUM} or later, "
			"but this build is set to C++${LUCENA_std}. Change CMAKE_CXX_STANDARD, or set "
			"LUCENA_CXX_STANDARD, which only affects the Lucena projects.")
	endif()

	if (LUCENA_MSVC_MINIMUM AND CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
		if (CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
			set (LUCENA_msvc "${CMAKE_CXX_COMPILER_VERSION}")
		else()
			set (LUCENA_msvc "${CMAKE_CXX_SIMULATE_VERSION}")
		endif()

		if (LUCENA_msvc VERSION_LESS LUCENA_MSVC_MINIMUM)
			#	Compiler 19.xy comes with toolset 14.xy.
			string (REGEX REPLACE "^19\\." "14." LUCENA_toolset "${LUCENA_MSVC_MINIMUM}")
			message (FATAL_ERROR "${LUCENA_target} needs MSVC ${LUCENA_toolset} or later "
				"(compiler version ${LUCENA_MSVC_MINIMUM}), but found ${LUCENA_msvc}. "
				"Update Visual Studio, or choose a newer toolset.")
		endif()
	endif()

	if (LUCENA_order GREATER 23)
		set (LUCENA_options "$<${LUCENA_MSVC_FRONTEND}:/std:c++latest>")
	else()
		if (LUCENA_order LESS 14)
			set (LUCENA_msvc_std 14)
		elseif (LUCENA_order EQUAL 23)
			set (LUCENA_msvc_std "$<IF:$<VERSION_LESS:$<CXX_COMPILER_VERSION>,19.52>,latest,23>")
		else()
			set (LUCENA_msvc_std ${LUCENA_std})
		endif()

		set (LUCENA_is_msvc "$<CXX_COMPILER_ID:MSVC>")
		set (LUCENA_options
			"$<$<AND:${LUCENA_MSVC_FRONTEND},${LUCENA_is_msvc}>:/std:c++${LUCENA_msvc_std}>"
			"$<$<AND:${LUCENA_MSVC_FRONTEND},$<NOT:${LUCENA_is_msvc}>>:/clang:-std=c++${LUCENA_std}>"
		)
	endif()

	target_compile_options (${LUCENA_target} ${LUCENA_scope} ${LUCENA_options})
	target_compile_features (
		${LUCENA_target} ${LUCENA_scope}
		$<$<NOT:${LUCENA_MSVC_FRONTEND}>:cxx_std_${LUCENA_std}>
	)

	if (CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC"
			AND NOT LUCENA_scope STREQUAL "INTERFACE")
		set_property (TARGET ${LUCENA_target} PROPERTY CXX_STANDARD)
		set_property (TARGET ${LUCENA_target} PROPERTY CXX_EXTENSIONS)
	endif()
endfunction()
