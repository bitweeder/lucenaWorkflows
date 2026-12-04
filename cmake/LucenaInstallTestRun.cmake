#[[#############################################################################

    Lucena Workflows
    “LucenaInstallTestRun.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	The test `lucena_add_install_test` registers, run with `cmake -P`. It
	installs the build tree into a scratch prefix, the same install that `cpack`
	packages, and then:
		- fails if anything was installed outside the allowed directories, so
		  test components (GoogleTest, test binaries) can’t reach the package
		- configures and builds the consumer project against the prefix with
		  `find_package`, using the same toolchain, then runs its executable

	Inputs (set by `lucena_add_install_test`):
		LUCENA_BUILD_DIR      the project’s build tree
		LUCENA_CONFIG         the configuration being tested (may be empty)
		LUCENA_WORK_DIR       a scratch directory, emptied first
		LUCENA_ALLOWED_DIRS   install-relative directories that may hold files,
		                      separated by `|` (a `;` doesn’t survive `add_test`)
		LUCENA_GENERATOR      the generator, plus LUCENA_GENERATOR_PLATFORM and
		                      LUCENA_GENERATOR_TOOLSET when set
		LUCENA_CACHE_FILE     an initial-cache script with the toolchain settings
		LUCENA_CONSUMER_DIR   the consumer project’s source directory
		LUCENA_CONSUMER       the consumer’s executable target
		LUCENA_CONSUMER_ARGS  extra `-D` arguments for the consumer’s configure,
		                      separated by `|`
		LUCENA_CROSSCOMPILING build the consumer but don’t run it

#]]

cmake_minimum_required (VERSION 3.30...4.3.2)

foreach (LUCENA_var IN ITEMS LUCENA_BUILD_DIR LUCENA_WORK_DIR LUCENA_ALLOWED_DIRS LUCENA_GENERATOR LUCENA_CACHE_FILE LUCENA_CONSUMER_DIR LUCENA_CONSUMER)
	if (NOT DEFINED ${LUCENA_var})
		message (FATAL_ERROR "LucenaInstallTestRun.cmake: ${LUCENA_var} is not set")
	endif()
endforeach()

string (REPLACE "|" ";" LUCENA_ALLOWED_DIRS "${LUCENA_ALLOWED_DIRS}")

set (LUCENA_PREFIX "${LUCENA_WORK_DIR}/prefix")
set (LUCENA_CONSUMER_BUILD "${LUCENA_WORK_DIR}/consumer")

file (REMOVE_RECURSE "${LUCENA_WORK_DIR}")
file (MAKE_DIRECTORY "${LUCENA_WORK_DIR}")

set (LUCENA_config_args)

if (NOT "${LUCENA_CONFIG}" STREQUAL "")
	set (LUCENA_config_args --config "${LUCENA_CONFIG}")
endif()

#	Install, as `cpack` would.
execute_process (
	COMMAND
		${CMAKE_COMMAND} --install "${LUCENA_BUILD_DIR}"
			--prefix "${LUCENA_PREFIX}" ${LUCENA_config_args}
	RESULT_VARIABLE LUCENA_result
	OUTPUT_VARIABLE LUCENA_output
	ERROR_VARIABLE LUCENA_output
)

if (NOT LUCENA_result EQUAL 0)
	message (FATAL_ERROR "Install failed:\n${LUCENA_output}")
endif()

#	Only the project’s own files may be installed.
file (
	GLOB_RECURSE LUCENA_installed
	LIST_DIRECTORIES false
	RELATIVE "${LUCENA_PREFIX}"
	"${LUCENA_PREFIX}/*"
)

set (LUCENA_stray)

foreach (LUCENA_file IN LISTS LUCENA_installed)
	set (LUCENA_allowed FALSE)

	foreach (LUCENA_dir IN LISTS LUCENA_ALLOWED_DIRS)
		string (FIND "${LUCENA_file}" "${LUCENA_dir}/" LUCENA_at)

		if (LUCENA_at EQUAL 0)
			set (LUCENA_allowed TRUE)
			break()
		endif()
	endforeach()

	if (NOT LUCENA_allowed)
		list (APPEND LUCENA_stray "${LUCENA_file}")
	endif()
endforeach()

if (LUCENA_stray)
	list (JOIN LUCENA_stray "\n  " LUCENA_stray_text)
	message (FATAL_ERROR "Installed files outside ${LUCENA_ALLOWED_DIRS}:\n  ${LUCENA_stray_text}")
endif()

list (LENGTH LUCENA_installed LUCENA_count)
message (STATUS "Installed ${LUCENA_count} files, all in ${LUCENA_ALLOWED_DIRS}")

#	Build the consumer against the prefix.
set (LUCENA_generator_args -G "${LUCENA_GENERATOR}")

if (NOT "${LUCENA_GENERATOR_PLATFORM}" STREQUAL "")
	list (APPEND LUCENA_generator_args -A "${LUCENA_GENERATOR_PLATFORM}")
endif()

if (NOT "${LUCENA_GENERATOR_TOOLSET}" STREQUAL "")
	list (APPEND LUCENA_generator_args -T "${LUCENA_GENERATOR_TOOLSET}")
endif()

string (REPLACE "|" ";" LUCENA_consumer_args "${LUCENA_CONSUMER_ARGS}")

if (NOT "${LUCENA_CONFIG}" STREQUAL "")
	list (APPEND LUCENA_consumer_args "-DCMAKE_BUILD_TYPE=${LUCENA_CONFIG}")
endif()

execute_process (
	COMMAND
		${CMAKE_COMMAND} ${LUCENA_generator_args}
			-C "${LUCENA_CACHE_FILE}"
			"-DCMAKE_PREFIX_PATH=${LUCENA_PREFIX}"
			-DCMAKE_FIND_PACKAGE_NO_PACKAGE_REGISTRY=ON
			${LUCENA_consumer_args}
			-S "${LUCENA_CONSUMER_DIR}"
			-B "${LUCENA_CONSUMER_BUILD}"
	RESULT_VARIABLE LUCENA_result
	OUTPUT_VARIABLE LUCENA_output
	ERROR_VARIABLE LUCENA_output
)

if (NOT LUCENA_result EQUAL 0)
	message (FATAL_ERROR "Configuring the consumer failed:\n${LUCENA_output}")
endif()

execute_process (
	COMMAND
		${CMAKE_COMMAND} --build "${LUCENA_CONSUMER_BUILD}" ${LUCENA_config_args}
	RESULT_VARIABLE LUCENA_result
	OUTPUT_VARIABLE LUCENA_output
	ERROR_VARIABLE LUCENA_output
)

if (NOT LUCENA_result EQUAL 0)
	message (FATAL_ERROR "Building the consumer failed:\n${LUCENA_output}")
endif()

if (LUCENA_CROSSCOMPILING)
	message (STATUS "Cross-compiling: the consumer was built but not run")
	return()
endif()

#	Single-config generators put the executable at the top; multi-config ones
#	in a per-configuration directory.
find_program (
	LUCENA_consumer_exe
	NAMES "${LUCENA_CONSUMER}"
	PATHS "${LUCENA_CONSUMER_BUILD}" "${LUCENA_CONSUMER_BUILD}/${LUCENA_CONFIG}"
	NO_DEFAULT_PATH
	NO_CACHE
)

if (NOT LUCENA_consumer_exe)
	message (FATAL_ERROR "Couldn’t find the consumer executable in ${LUCENA_CONSUMER_BUILD}")
endif()

execute_process (
	COMMAND "${LUCENA_consumer_exe}"
	RESULT_VARIABLE LUCENA_result
	OUTPUT_VARIABLE LUCENA_output
	ERROR_VARIABLE LUCENA_output
)

if (NOT LUCENA_result EQUAL 0)
	message (FATAL_ERROR "The consumer failed:\n${LUCENA_output}")
endif()

message (STATUS "${LUCENA_output}")
