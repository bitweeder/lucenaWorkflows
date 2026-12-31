#[[#############################################################################

    Lucena Workflows
    “LucenaInstallTest.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_add_install_test (
		NAME <test>
		CONSUMER_DIR <dir>
		CONSUMER <executable>
		[ALLOWED_DIRS <dir>...]
		[CONSUMER_ARGS <-Dvar=value>...]
	)

	Registers a test that installs the build tree into a scratch prefix,
	checks that nothing was installed outside `ALLOWED_DIRS`, and builds and
	runs a consumer project against it with `find_package`, using the same
	toolchain. That keeps the package (`lucena_install_package`) free of test
	components and checks that it works for a real client.

	NAME
		The test’s name, e.g. `fooInstall.FindPackage`.
	CONSUMER_DIR, CONSUMER
		The consumer project, which uses only what a real client would
		(`find_package(<project> CONFIG REQUIRED)` and the imported targets),
		and its executable target. CI’s package step builds the same project
		against the unpacked archive.
	ALLOWED_DIRS
		Install-relative directories that may hold files. Default:
		`<includedir>/<project>`, `LUCENA_PACKAGE_DIR` and `<docdir>`; a
		compiled library adds its library (and on Windows, binary) directory.
	CONSUMER_ARGS
		Extra arguments for the consumer’s configure.

	The consumer is configured afresh, so the toolchain settings that matter
	(compiler, flags, standard libraries, sysroots, module scanning, the
	chosen C++ version and the like) are handed over in an initial-cache script. With a multi-config
	generator, run `ctest -C <config>`.

#]]

include_guard (GLOBAL)

include (GNUInstallDirs)

function (lucena_add_install_test)
	cmake_parse_arguments (
		PARSE_ARGV 0 LUCENA
		"" "NAME;CONSUMER_DIR;CONSUMER" "ALLOWED_DIRS;CONSUMER_ARGS"
	)

	foreach (LUCENA_arg IN ITEMS NAME CONSUMER_DIR CONSUMER)
		if (NOT LUCENA_${LUCENA_arg})
			message (FATAL_ERROR "lucena_add_install_test: give ${LUCENA_arg}")
		endif()
	endforeach()

	if (NOT LUCENA_ALLOWED_DIRS)
		set (LUCENA_ALLOWED_DIRS
			"${CMAKE_INSTALL_INCLUDEDIR}/${PROJECT_NAME}"
			"${LUCENA_PACKAGE_DIR}"
			"${CMAKE_INSTALL_DOCDIR}"
		)
	endif()

	cmake_path (ABSOLUTE_PATH LUCENA_CONSUMER_DIR BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")

	set (LUCENA_dir "${CMAKE_CURRENT_BINARY_DIR}/${LUCENA_NAME}")
	set (LUCENA_cache "")

	foreach (
		LUCENA_var IN ITEMS
			CMAKE_C_COMPILER
			CMAKE_CXX_COMPILER
			CMAKE_CXX_COMPILER_TARGET
			CMAKE_CXX_FLAGS
			CMAKE_EXE_LINKER_FLAGS
			CMAKE_CXX_STANDARD_LIBRARIES
			CMAKE_CXX_SCAN_FOR_MODULES
			CMAKE_MAKE_PROGRAM
			CMAKE_TOOLCHAIN_FILE
			CMAKE_SYSROOT
			CMAKE_OSX_SYSROOT
			CMAKE_OSX_DEPLOYMENT_TARGET
			CMAKE_OSX_ARCHITECTURES
			CMAKE_CROSSCOMPILING_EMULATOR
			LUCENA_TARGET_PLATFORM
			LUCENA_CXX_STANDARD
	)
		if (DEFINED ${LUCENA_var} AND NOT "${${LUCENA_var}}" STREQUAL "")
			string (REPLACE "\\" "\\\\" LUCENA_value "${${LUCENA_var}}")
			string (REPLACE "\"" "\\\"" LUCENA_value "${LUCENA_value}")
			string (APPEND LUCENA_cache
				"set (${LUCENA_var} \"${LUCENA_value}\" CACHE STRING \"\")\n")
		endif()
	endforeach()

	file (WRITE "${LUCENA_dir}/consumer-cache.cmake" "${LUCENA_cache}")

	list (JOIN LUCENA_ALLOWED_DIRS "|" LUCENA_allowed)
	list (JOIN LUCENA_CONSUMER_ARGS "|" LUCENA_consumer_args)

	#	The test empties its work directory, so that must never be
	#	`LUCENA_dir` itself, which holds the cache script. A single-config build
	#	without a `CMAKE_BUILD_TYPE` has no configuration name to add.
	set (LUCENA_work "${LUCENA_dir}/$<IF:$<BOOL:$<CONFIG>>,$<CONFIG>,NoConfig>")

	add_test (
		NAME ${LUCENA_NAME}
		COMMAND
			${CMAKE_COMMAND}
				-DLUCENA_BUILD_DIR=${PROJECT_BINARY_DIR}
				-DLUCENA_CONFIG=$<CONFIG>
				"-DLUCENA_WORK_DIR=${LUCENA_work}"
				"-DLUCENA_ALLOWED_DIRS=${LUCENA_allowed}"
				"-DLUCENA_GENERATOR=${CMAKE_GENERATOR}"
				"-DLUCENA_GENERATOR_PLATFORM=${CMAKE_GENERATOR_PLATFORM}"
				"-DLUCENA_GENERATOR_TOOLSET=${CMAKE_GENERATOR_TOOLSET}"
				"-DLUCENA_CACHE_FILE=${LUCENA_dir}/consumer-cache.cmake"
				"-DLUCENA_CONSUMER_DIR=${LUCENA_CONSUMER_DIR}"
				"-DLUCENA_CONSUMER=${LUCENA_CONSUMER}"
				"-DLUCENA_CONSUMER_ARGS=${LUCENA_consumer_args}"
				-DLUCENA_CROSSCOMPILING=${CMAKE_CROSSCOMPILING}
				-P ${CMAKE_CURRENT_FUNCTION_LIST_DIR}/LucenaInstallTestRun.cmake
	)
endfunction()
