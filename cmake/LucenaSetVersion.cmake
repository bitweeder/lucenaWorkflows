#[[#############################################################################

    Lucena Workflows
    “LucenaSetVersion.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	Changes a project’s version and regenerates the files that carry it. Run
	it with `cmake -P` from the project’s root (or pass LUCENA_SOURCE_DIR):

		cmake -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch \
			-P <lucenaWorkflows>/cmake/LucenaSetVersion.cmake

	A CMake project has the lucenaWorkflows checkout under its build tree,
	at `build/_deps/lucenaworkflows-src`. CI runs it through the
	`version-commit` action.

	Inputs:
		LUCENA_VERSION_FILE   the version file, relative to the source
		                      directory: a `.cmake` file (see
		                      `LucenaVersion.cmake`) or, for other projects, a
		                      text file holding only `X.Y.Z` or `X.Y.Z.T`
		LUCENA_SOURCE_DIR     the project’s root; default: the current
		                      directory
	and exactly one of:
		LUCENA_BUMP=major|minor|patch
		    increments that part and zeroes the parts after it (and the tweak)
		LUCENA_SET_VERSION=X.Y.Z or X.Y.Z.T
		    sets that version; a missing tweak is 0
		LUCENA_SHOW=ON
		    changes nothing; only prints the current version

	A `.cmake` version file has its `PROJECT_VERSION_*` lines rewritten, then
	its `LUCENA_GENERATED_FILES` regenerated as a configure would. It refuses
	a version lower than the current one. It prints, in the form
	`$GITHUB_OUTPUT` takes:
		version=<version>   the tweak only when it isn’t 0
		file=<path>         one line for each file it may change (the
		                    version file and the generated files), relative to
		                    the source directory, so callers can check that
		                    nothing else changed
	Setting the current version again changes nothing.

#]]

cmake_minimum_required (VERSION 3.30...4.3.2)

include ("${CMAKE_CURRENT_LIST_DIR}/LucenaVersion.cmake")

if (NOT LUCENA_SOURCE_DIR)
	set (LUCENA_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
endif()

get_filename_component (LUCENA_SOURCE_DIR "${LUCENA_SOURCE_DIR}" ABSOLUTE)

if (NOT LUCENA_VERSION_FILE)
	message (FATAL_ERROR "LucenaSetVersion.cmake: set LUCENA_VERSION_FILE")
endif()

set (LUCENA_version_path "${LUCENA_SOURCE_DIR}/${LUCENA_VERSION_FILE}")

if (NOT EXISTS "${LUCENA_version_path}")
	message (FATAL_ERROR "LucenaSetVersion.cmake: no version file at ${LUCENA_version_path}")
endif()

set (LUCENA_modes 0)

foreach (LUCENA_mode IN ITEMS LUCENA_BUMP LUCENA_SET_VERSION LUCENA_SHOW)
	if (DEFINED ${LUCENA_mode})
		math (EXPR LUCENA_modes "${LUCENA_modes} + 1")
	endif()
endforeach()

if (NOT LUCENA_modes EQUAL 1)
	message (FATAL_ERROR "LucenaSetVersion.cmake: pass exactly one of -DLUCENA_BUMP=major|minor|patch, -DLUCENA_SET_VERSION=X.Y.Z[.T] and -DLUCENA_SHOW=ON")
endif()

set (LUCENA_parts MAJOR MINOR PATCH TWEAK)
set (LUCENA_version_regex "^([0-9]+)\\.([0-9]+)\\.([0-9]+)(\\.([0-9]+))?$")

if (LUCENA_VERSION_FILE MATCHES "\\.cmake$")
	set (LUCENA_kind cmake)
else()
	set (LUCENA_kind text)
endif()

#	Prints the result lines for the version in PROJECT_VERSION_*.
function (lucena_print_result)
	lucena_version_string (LUCENA_text)

	#	`message(STATUS)` adds `-- `; print bare lines on stdout instead.
	execute_process (COMMAND ${CMAKE_COMMAND} -E echo "version=${LUCENA_text}")
	execute_process (COMMAND ${CMAKE_COMMAND} -E echo "file=${LUCENA_VERSION_FILE}")

	set (LUCENA_pairs ${LUCENA_GENERATED_FILES})

	while (LUCENA_pairs)
		list (POP_FRONT LUCENA_pairs LUCENA_template LUCENA_output)
		execute_process (COMMAND ${CMAKE_COMMAND} -E echo "file=${LUCENA_output}")
	endwhile()
endfunction()

#	The current version.
if (LUCENA_kind STREQUAL "cmake")
	include ("${LUCENA_version_path}")
else()
	file (STRINGS "${LUCENA_version_path}" LUCENA_lines)
	list (FILTER LUCENA_lines EXCLUDE REGEX "^[ \t]*$")
	list (LENGTH LUCENA_lines LUCENA_count)

	if (NOT LUCENA_count EQUAL 1 OR NOT LUCENA_lines MATCHES "${LUCENA_version_regex}")
		message (FATAL_ERROR "LucenaSetVersion.cmake: ${LUCENA_version_path} must hold one line, X.Y.Z or X.Y.Z.T")
	endif()

	set (PROJECT_VERSION_MAJOR ${CMAKE_MATCH_1})
	set (PROJECT_VERSION_MINOR ${CMAKE_MATCH_2})
	set (PROJECT_VERSION_PATCH ${CMAKE_MATCH_3})

	if ("${CMAKE_MATCH_5}" STREQUAL "")
		set (PROJECT_VERSION_TWEAK 0)
	else()
		set (PROJECT_VERSION_TWEAK ${CMAKE_MATCH_5})
	endif()

	set (LUCENA_GENERATED_FILES)
endif()

foreach (LUCENA_part IN LISTS LUCENA_parts)
	if (NOT "${PROJECT_VERSION_${LUCENA_part}}" MATCHES "^[0-9]+$")
		message (FATAL_ERROR "LucenaSetVersion.cmake: PROJECT_VERSION_${LUCENA_part} in ${LUCENA_version_path} isn’t a number")
	endif()
endforeach()

if (DEFINED LUCENA_SHOW)
	lucena_print_result()
	return()
endif()

set (LUCENA_old "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}.${PROJECT_VERSION_PATCH}.${PROJECT_VERSION_TWEAK}")

#	The new version, as four numbers.
if (DEFINED LUCENA_BUMP)
	set (LUCENA_new_MAJOR ${PROJECT_VERSION_MAJOR})
	set (LUCENA_new_MINOR ${PROJECT_VERSION_MINOR})
	set (LUCENA_new_PATCH ${PROJECT_VERSION_PATCH})
	set (LUCENA_new_TWEAK 0)

	if (LUCENA_BUMP STREQUAL "major")
		math (EXPR LUCENA_new_MAJOR "${PROJECT_VERSION_MAJOR} + 1")
		set (LUCENA_new_MINOR 0)
		set (LUCENA_new_PATCH 0)
	elseif (LUCENA_BUMP STREQUAL "minor")
		math (EXPR LUCENA_new_MINOR "${PROJECT_VERSION_MINOR} + 1")
		set (LUCENA_new_PATCH 0)
	elseif (LUCENA_BUMP STREQUAL "patch")
		math (EXPR LUCENA_new_PATCH "${PROJECT_VERSION_PATCH} + 1")
	else()
		message (FATAL_ERROR "LucenaSetVersion.cmake: LUCENA_BUMP must be major, minor or patch, not “${LUCENA_BUMP}”")
	endif()
else()
	if (NOT LUCENA_SET_VERSION MATCHES "${LUCENA_version_regex}")
		message (FATAL_ERROR "LucenaSetVersion.cmake: LUCENA_SET_VERSION must be X.Y.Z or X.Y.Z.T, not “${LUCENA_SET_VERSION}”")
	endif()

	set (LUCENA_new_MAJOR ${CMAKE_MATCH_1})
	set (LUCENA_new_MINOR ${CMAKE_MATCH_2})
	set (LUCENA_new_PATCH ${CMAKE_MATCH_3})

	if ("${CMAKE_MATCH_5}" STREQUAL "")
		set (LUCENA_new_TWEAK 0)
	else()
		set (LUCENA_new_TWEAK ${CMAKE_MATCH_5})
	endif()

	#	Drop leading zeros, so `03` can’t sneak into a generated file.
	foreach (LUCENA_part IN LISTS LUCENA_parts)
		math (EXPR LUCENA_new_${LUCENA_part} "${LUCENA_new_${LUCENA_part}}")
	endforeach()
endif()

set (LUCENA_new "${LUCENA_new_MAJOR}.${LUCENA_new_MINOR}.${LUCENA_new_PATCH}.${LUCENA_new_TWEAK}")

if (LUCENA_new VERSION_LESS LUCENA_old)
	message (FATAL_ERROR "LucenaSetVersion.cmake: ${LUCENA_new} is lower than the current ${LUCENA_old}")
endif()

file (READ "${LUCENA_version_path}" LUCENA_text)
set (LUCENA_old_text "${LUCENA_text}")

if (LUCENA_kind STREQUAL "cmake")
	#	Rewrite the version lines, and check that each was found exactly once.
	foreach (LUCENA_part IN LISTS LUCENA_parts)
		set (LUCENA_line_regex "\nset \\(PROJECT_VERSION_${LUCENA_part} [0-9]+\\)")
		string (REGEX MATCHALL "${LUCENA_line_regex}" LUCENA_found "${LUCENA_text}")
		list (LENGTH LUCENA_found LUCENA_count)

		if (NOT LUCENA_count EQUAL 1)
			message (FATAL_ERROR "LucenaSetVersion.cmake: expected one `set (PROJECT_VERSION_${LUCENA_part} N)` line in ${LUCENA_version_path}, found ${LUCENA_count}")
		endif()

		string (
			REGEX REPLACE "${LUCENA_line_regex}"
			"\nset (PROJECT_VERSION_${LUCENA_part} ${LUCENA_new_${LUCENA_part}})"
			LUCENA_text "${LUCENA_text}"
		)
	endforeach()
else()
	set (LUCENA_text "${LUCENA_new_MAJOR}.${LUCENA_new_MINOR}.${LUCENA_new_PATCH}")

	if (LUCENA_new_TWEAK)
		string (APPEND LUCENA_text ".${LUCENA_new_TWEAK}")
	endif()

	string (APPEND LUCENA_text "\n")
endif()

if (NOT LUCENA_text STREQUAL LUCENA_old_text)
	file (WRITE "${LUCENA_version_path}" "${LUCENA_text}")
endif()

foreach (LUCENA_part IN LISTS LUCENA_parts)
	set (PROJECT_VERSION_${LUCENA_part} ${LUCENA_new_${LUCENA_part}})
endforeach()

#	Regenerate from the file just written, as a configure would.
if (LUCENA_kind STREQUAL "cmake")
	include ("${LUCENA_version_path}")

	if (LUCENA_GENERATED_FILES)
		lucena_generate_files ("${LUCENA_SOURCE_DIR}")
	endif()
endif()

lucena_print_result()
