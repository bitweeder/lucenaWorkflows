#[[#############################################################################

    Lucena Workflows
    “LucenaIdeSources.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_add_ide_sources (<target> [PATTERNS <glob>...])

	With the Xcode generator, adds a target that builds nothing and lists the
	project’s files, so the navigator shows them all, headers, CMake files and
	docs included, in folders that match the directories. Other generators get
	no target: editors that open the directory show the files anyway.

	Patterns are relative to the project’s source directory and are recursive
	(`GLOB_RECURSE`), as for `lucena_add_format_targets`. The default covers the
	usual places: C++ sources in `include/`, `src/`, `tests/` and `examples/`,
	the CMake files there and in `cmake/`, and the CMake, Doxygen (`*.in`) and
	Markdown files in `docs/`. The files that matter in the root directory
	(`*.md`, `CMakeLists.txt`, `CMakePresets.json` and `.clang-format`) are
	always listed.

#]]

include_guard (GLOBAL)

function (lucena_add_ide_sources LUCENA_target)
	if (NOT CMAKE_GENERATOR STREQUAL "Xcode")
		return ()
	endif ()

	cmake_parse_arguments (PARSE_ARGV 1 LUCENA "" "" "PATTERNS")

	if (NOT LUCENA_PATTERNS)
		foreach (LUCENA_dir IN ITEMS include src tests examples)
			foreach (LUCENA_glob IN ITEMS *.cpp *.hpp *.inc *.cmake *CMakeLists.txt)
				list (APPEND LUCENA_PATTERNS "${LUCENA_dir}/${LUCENA_glob}")
			endforeach ()
		endforeach ()

		list (APPEND LUCENA_PATTERNS cmake/* docs/*CMakeLists.txt docs/*.in docs/*.md)
	endif ()

	list (TRANSFORM LUCENA_PATTERNS PREPEND "${PROJECT_SOURCE_DIR}/")

	file (
		GLOB_RECURSE LUCENA_files
		CONFIGURE_DEPENDS
		LIST_DIRECTORIES FALSE
			${LUCENA_PATTERNS}
	)

	file (
		GLOB LUCENA_root_files
		CONFIGURE_DEPENDS
			"${PROJECT_SOURCE_DIR}/*.md"
			"${PROJECT_SOURCE_DIR}/CMakeLists.txt"
			"${PROJECT_SOURCE_DIR}/CMakePresets.json"
			"${PROJECT_SOURCE_DIR}/.clang-format"
	)

	list (APPEND LUCENA_files ${LUCENA_root_files})
	list (REMOVE_DUPLICATES LUCENA_files)
	list (FILTER LUCENA_files EXCLUDE REGEX "/\\.DS_Store$")

	#	A custom target compiles nothing; the targets that build these sources
	#	still do.
	add_custom_target (${LUCENA_target} SOURCES ${LUCENA_files})
	set_property (TARGET ${LUCENA_target} PROPERTY FOLDER "IDE")
	source_group (TREE "${PROJECT_SOURCE_DIR}" FILES ${LUCENA_files})
endfunction ()
