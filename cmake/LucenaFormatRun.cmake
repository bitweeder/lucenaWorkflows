#[[#############################################################################

  Lucena Workflows
  “LucenaFormatRun.cmake”
  Copyright © 2026 Lucena
  All Rights Reserved

  This file is distributed under the University of Illinois Open Source
  License. See LICENSE.md for details.

  Runs clang-format over the lintable files for the `format` and `format-dry`
  targets. Invoked with `cmake -P`, so it doesn’t need a shell, and fails with
  a clear message instead of silently doing nothing.

  Inputs (`-D`):
  - `LUCENA_CLANG_FORMAT`: the clang-format executable
  - `LUCENA_CLANG_FORMAT_CONFIG`: the `.clang-format` file to use
  - `LUCENA_FORMAT_FILE_LIST`: a file holding the files to format, one per line
  - `LUCENA_FORMAT_MODE`: `format` reformats in place; `check` prints a diff
    for each file that isn’t formatted and fails if there are any
  - `LUCENA_FORMAT_WORK_DIR`: scratch directory for `check`
  - `LUCENA_DIFF`: optional `diff` executable, used by `check` to show changes

#]]

cmake_minimum_required (VERSION 3.30)

foreach (var
		LUCENA_CLANG_FORMAT LUCENA_CLANG_FORMAT_CONFIG LUCENA_FORMAT_FILE_LIST
		LUCENA_FORMAT_MODE)
	if ("${${var}}" STREQUAL "")
		message (FATAL_ERROR "LucenaFormatRun.cmake: ${var} is not set")
	endif()
endforeach()

if (NOT EXISTS "${LUCENA_CLANG_FORMAT}")
	message (FATAL_ERROR "clang-format not found at “${LUCENA_CLANG_FORMAT}”")
endif()

if (NOT EXISTS "${LUCENA_CLANG_FORMAT_CONFIG}")
	message (FATAL_ERROR
		"clang-format config not found at “${LUCENA_CLANG_FORMAT_CONFIG}”; "
		"set CLANG_FORMAT_CONFIG")
endif()

if (NOT EXISTS "${LUCENA_FORMAT_FILE_LIST}")
	message (FATAL_ERROR "File list not found at “${LUCENA_FORMAT_FILE_LIST}”")
endif()

execute_process (
	COMMAND "${LUCENA_CLANG_FORMAT}" --version
	OUTPUT_VARIABLE version
	OUTPUT_STRIP_TRAILING_WHITESPACE
	RESULT_VARIABLE result
)

if (NOT result EQUAL 0)
	message (FATAL_ERROR "“${LUCENA_CLANG_FORMAT} --version” failed: ${result}")
endif()

message (STATUS "Using ${version}")

file (STRINGS "${LUCENA_FORMAT_FILE_LIST}" files)
list (LENGTH files count)

if (count EQUAL 0)
	message (FATAL_ERROR "No files to format")
endif()

set (style "--style=file:${LUCENA_CLANG_FORMAT_CONFIG}")

if (LUCENA_FORMAT_MODE STREQUAL "format")
	set (failed 0)

	foreach (file IN LISTS files)
		execute_process (
			COMMAND "${LUCENA_CLANG_FORMAT}" "${style}" -i "${file}"
			RESULT_VARIABLE result
		)

		if (NOT result EQUAL 0)
			message (SEND_ERROR "clang-format failed on ${file}: ${result}")
			math (EXPR failed "${failed} + 1")
		endif()
	endforeach()

	if (failed GREATER 0)
		message (FATAL_ERROR "clang-format failed on ${failed} of ${count} files")
	endif()

	message (STATUS "Formatted ${count} files")
elseif (LUCENA_FORMAT_MODE STREQUAL "check")
	if ("${LUCENA_FORMAT_WORK_DIR}" STREQUAL "")
		message (FATAL_ERROR "LucenaFormatRun.cmake: LUCENA_FORMAT_WORK_DIR is not set")
	endif()

	file (MAKE_DIRECTORY "${LUCENA_FORMAT_WORK_DIR}")
	set (formatted "${LUCENA_FORMAT_WORK_DIR}/formatted")
	set (unformatted)

	foreach (file IN LISTS files)
		execute_process (
			COMMAND "${LUCENA_CLANG_FORMAT}" "${style}" "${file}"
			OUTPUT_FILE "${formatted}"
			RESULT_VARIABLE result
		)

		if (NOT result EQUAL 0)
			message (FATAL_ERROR "clang-format failed on ${file}: ${result}")
		endif()

		execute_process (
			COMMAND "${CMAKE_COMMAND}" -E compare_files "${file}" "${formatted}"
			RESULT_VARIABLE result
			OUTPUT_QUIET
			ERROR_QUIET
		)

		if (NOT result EQUAL 0)
			list (APPEND unformatted "${file}")

			if (LUCENA_DIFF)
				execute_process (
					COMMAND "${LUCENA_DIFF}" -u
						--label "${file}" --label "${file} (formatted)"
						"${file}" "${formatted}"
				)
			endif()
		endif()
	endforeach()

	file (REMOVE "${formatted}")
	list (LENGTH unformatted unformatted_count)

	if (unformatted_count GREATER 0)
		list (JOIN unformatted "\n  " unformatted_list)
		message (FATAL_ERROR
			"${unformatted_count} of ${count} files need formatting:\n"
			"  ${unformatted_list}")
	endif()

	message (STATUS "All ${count} files are formatted")
else()
	message (FATAL_ERROR
		"LucenaFormatRun.cmake: unknown LUCENA_FORMAT_MODE “${LUCENA_FORMAT_MODE}”")
endif()
