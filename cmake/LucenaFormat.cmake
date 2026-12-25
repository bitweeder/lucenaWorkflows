#[[#############################################################################

    Lucena Workflows
    “LucenaFormat.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_add_format_targets (
		PATTERNS <glob>...
		[CONFIG <path>]
	)

	Adds `format`, which runs clang-format in place over every file matching
	the patterns, and `format-dry`, which shows a diff for each file that
	needs formatting and fails if there are any. Patterns are relative to the
	project’s source directory and are recursive (`GLOB_RECURSE`), so
	`include/*.hpp` also matches every subdirectory of `include/`. `CONFIG`
	is the `.clang-format` file; default: `CLANG_FORMAT_CONFIG`, a cache
	variable that defaults to the project’s own `.clang-format`.

	Only the top-level project gets them: target names are global, so a
	project and one it builds as a subproject (with `FetchContent`, say)
	couldn’t both add them.

	Nothing is added when clang-format isn’t found (`CLANG_FORMAT_EXE`) or
	nothing matches. The work is done by `LucenaFormatRun.cmake`, a `cmake -P`
	script, so it needs no shell; the file list goes in a file, so long lists
	don’t hit command-line limits.

#]]

include_guard (GLOBAL)

function (lucena_add_format_targets)
	cmake_parse_arguments (PARSE_ARGV 0 LUCENA "" "CONFIG" "PATTERNS")

	if (NOT LUCENA_PATTERNS)
		message (FATAL_ERROR "lucena_add_format_targets: give PATTERNS")
	endif()

	if (NOT PROJECT_IS_TOP_LEVEL)
		return()
	endif()

	set (
		CLANG_FORMAT_CONFIG "${PROJECT_SOURCE_DIR}/.clang-format"
		CACHE FILEPATH "The .clang-format file the format targets use"
	)

	if (NOT LUCENA_CONFIG)
		set (LUCENA_CONFIG "${CLANG_FORMAT_CONFIG}")
	endif()

	find_program (CLANG_FORMAT_EXE NAMES clang-format)

	if (NOT CLANG_FORMAT_EXE)
		message (STATUS "clang-format not found; no format targets")
		return()
	endif()

	list (TRANSFORM LUCENA_PATTERNS PREPEND "${PROJECT_SOURCE_DIR}/")

	file (
		GLOB_RECURSE LUCENA_files
		CONFIGURE_DEPENDS
			${LUCENA_PATTERNS}
	)

	if (NOT LUCENA_files)
		return()
	endif()

	set (LUCENA_list "${PROJECT_BINARY_DIR}/LucenaLintableFiles.txt")
	list (JOIN LUCENA_files "\n" LUCENA_text)
	file (CONFIGURE OUTPUT "${LUCENA_list}" CONTENT "${LUCENA_text}\n")

	#	Optional; `format-dry` shows a diff per file when it’s available.
	find_program (LUCENA_DIFF_EXE NAMES diff)
	mark_as_advanced (LUCENA_DIFF_EXE)

	set (
		LUCENA_args
			-DLUCENA_CLANG_FORMAT=${CLANG_FORMAT_EXE}
			-DLUCENA_CLANG_FORMAT_CONFIG=${LUCENA_CONFIG}
			-DLUCENA_FORMAT_FILE_LIST=${LUCENA_list}
			-DLUCENA_FORMAT_WORK_DIR=${PROJECT_BINARY_DIR}/LucenaFormat
			-DLUCENA_DIFF=$<$<BOOL:${LUCENA_DIFF_EXE}>:${LUCENA_DIFF_EXE}>
	)

	set (LUCENA_script "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/LucenaFormatRun.cmake")

	add_custom_target (
		format
		COMMAND ${CMAKE_COMMAND} ${LUCENA_args} -DLUCENA_FORMAT_MODE=format
			-P ${LUCENA_script}
		VERBATIM
		COMMENT "Run clang-format on all lintable files"
	)

	add_custom_target (
		format-dry
		COMMAND ${CMAKE_COMMAND} ${LUCENA_args} -DLUCENA_FORMAT_MODE=check
			-P ${LUCENA_script}
		VERBATIM
		COMMENT "Dry-run clang-format on all lintable files"
	)
endfunction()
