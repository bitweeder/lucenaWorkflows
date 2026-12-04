#[[#############################################################################

    Lucena Workflows
    “LucenaPackage.cmake”
    Copyright © 2018-2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_install_package (
		KIND <HEADER_ONLY|LIBRARY|APP>
		TARGETS <target>...
		[HEADERS <dir>...]
		[HEADER_PATTERNS <glob>...]
		[NAMESPACE <namespace>]
		[PLATFORM_PREFIX <prefix>]
		[CONFIG_TEMPLATE <file>]
		[EXTRA_CMAKE_FILES <file>...]
		[LICENSE <file>]
		[COMPATIBILITY <compatibility>]
		[VENDOR <vendor>]
		[CPACK_GENERATORS <generator>...]
	)

	Installs the project as a distributable package and sets up `cpack` to
	pack the install tree. Call it once, from the root `CMakeLists.txt`, after
	the targets exist. The install tree is the package; keep test components
	out of it (`LucenaGoogleTest.cmake` turns off `INSTALL_GTEST`), and check
	it with `lucena_add_install_test` (`LucenaInstallTest.cmake`).

	KIND
		HEADER_ONLY: interface targets. The package is the same for every
		platform: its version file is architecture independent, and the
		archive's name has no platform.
		LIBRARY: compiled libraries, exported with their headers. The archive's
		name ends in `LUCENA_PACKAGE_SUFFIX` (a cache variable; default
		`<system>-<processor>`), so each platform's package has its own name;
		CI sets it to the matrix entry's name.
		APP: executables (and macOS bundles), with no CMake package files. The
		archive is named as for LIBRARY.
	TARGETS
		The targets to install and, except for APP, export as
		`<NAMESPACE><target>` in `<project>Targets.cmake`.
	HEADERS
		Source directories copied into `CMAKE_INSTALL_INCLUDEDIR` (e.g.
		`include/foo`, installed as `include/foo`), keeping only files matching
		`HEADER_PATTERNS` (default `*.h`, `*.hpp`, `*.inc`), so stray files such
		as `.DS_Store` stay out of the package.
	NAMESPACE
		Default: `<project>::`.
	PLATFORM_PREFIX
		Adds `<prefix>_TARGET_OS_*` and `<prefix>_PACKAGING_API` to each target
		with `lucena_target_platform` (`LucenaTargetPlatform.cmake`): in the
		build tree as `$<BUILD_INTERFACE:…>`, so they aren't exported, and in a
		consumer's configure through the package's config file, which runs the
		same function on each imported target. That keeps a HEADER_ONLY package
		the same for every platform.
	CONFIG_TEMPLATE
		A `configure_package_config_file` template for `<project>Config.cmake`.
		By default one is generated that includes the targets file, applies
		PLATFORM_PREFIX, and checks required components.
	EXTRA_CMAKE_FILES
		More files to install beside the config file.
	LICENSE
		Installed in `CMAKE_INSTALL_DOCDIR` and shown by package installers.
		Default: `LICENSE.md` in the project's source directory, if there is one.
	COMPATIBILITY
		For `write_basic_package_version_file`; default `SameMajorVersion`.
	VENDOR, CPACK_GENERATORS
		Default: no vendor; `TXZ` and `ZIP`.

	Sets `LUCENA_PACKAGE_DIR`, the install-relative directory of the CMake
	package files, in the caller's scope.

#]]

include_guard (GLOBAL)

include (GNUInstallDirs)
include (CMakePackageConfigHelpers)
include ("${CMAKE_CURRENT_LIST_DIR}/LucenaTargetPlatform.cmake")

function (lucena_install_package)
	cmake_parse_arguments (
		PARSE_ARGV 0 LUCENA
		""
		"KIND;NAMESPACE;PLATFORM_PREFIX;CONFIG_TEMPLATE;LICENSE;COMPATIBILITY;VENDOR"
		"TARGETS;HEADERS;HEADER_PATTERNS;EXTRA_CMAKE_FILES;CPACK_GENERATORS"
	)

	if (NOT LUCENA_KIND MATCHES "^(HEADER_ONLY|LIBRARY|APP)$")
		message (FATAL_ERROR "lucena_install_package: KIND must be HEADER_ONLY, LIBRARY or APP")
	endif()

	if (NOT LUCENA_TARGETS)
		message (FATAL_ERROR "lucena_install_package: give TARGETS")
	endif()

	if (NOT LUCENA_NAMESPACE)
		set (LUCENA_NAMESPACE "${PROJECT_NAME}::")
	endif()

	if (NOT LUCENA_HEADER_PATTERNS)
		set (LUCENA_HEADER_PATTERNS "*.h" "*.hpp" "*.inc")
	endif()

	if (NOT LUCENA_COMPATIBILITY)
		set (LUCENA_COMPATIBILITY SameMajorVersion)
	endif()

	if (NOT LUCENA_CPACK_GENERATORS)
		set (LUCENA_CPACK_GENERATORS TXZ ZIP)
	endif()

	if (NOT LUCENA_LICENSE AND EXISTS "${PROJECT_SOURCE_DIR}/LICENSE.md")
		set (LUCENA_LICENSE "${PROJECT_SOURCE_DIR}/LICENSE.md")
	endif()

	set (LUCENA_package_dir "${CMAKE_INSTALL_DATAROOTDIR}/${PROJECT_NAME}/cmake")
	set (LUCENA_PACKAGE_DIR "${LUCENA_package_dir}" PARENT_SCOPE)

	#	The build-tree half of the platform definitions; the config file adds
	#	the installed half.
	if (LUCENA_PLATFORM_PREFIX)
		foreach (LUCENA_target IN LISTS LUCENA_TARGETS)
			lucena_target_platform (
				${LUCENA_target} BUILD_INTERFACE PREFIX ${LUCENA_PLATFORM_PREFIX}
			)
		endforeach()
	endif()

	#	Targets.
	if (LUCENA_KIND STREQUAL "APP")
		install (
			TARGETS ${LUCENA_TARGETS}
			RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
			BUNDLE DESTINATION .
		)
	else()
		install (
			TARGETS ${LUCENA_TARGETS}
			EXPORT ${PROJECT_NAME}_Targets
			ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
			LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
			RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
		)
	endif()

	#	Headers.
	set (LUCENA_patterns)

	foreach (LUCENA_pattern IN LISTS LUCENA_HEADER_PATTERNS)
		list (APPEND LUCENA_patterns PATTERN "${LUCENA_pattern}")
	endforeach()

	foreach (LUCENA_dir IN LISTS LUCENA_HEADERS)
		cmake_path (ABSOLUTE_PATH LUCENA_dir BASE_DIRECTORY "${PROJECT_SOURCE_DIR}")

		install (
			DIRECTORY "${LUCENA_dir}"
			DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}
			FILES_MATCHING ${LUCENA_patterns}
		)
	endforeach()

	if (LUCENA_LICENSE)
		install (FILES "${LUCENA_LICENSE}" DESTINATION ${CMAKE_INSTALL_DOCDIR})
	endif()

	#	CMake package files.
	if (NOT LUCENA_KIND STREQUAL "APP")
		set (LUCENA_arch_independent)

		if (LUCENA_KIND STREQUAL "HEADER_ONLY")
			set (LUCENA_arch_independent ARCH_INDEPENDENT)
		endif()

		write_basic_package_version_file (
			"${PROJECT_BINARY_DIR}/${PROJECT_NAME}ConfigVersion.cmake"
			VERSION ${PROJECT_VERSION}
			COMPATIBILITY ${LUCENA_COMPATIBILITY}
			${LUCENA_arch_independent}
		)

		if (NOT LUCENA_CONFIG_TEMPLATE)
			set (LUCENA_CONFIG_TEMPLATE "${PROJECT_BINARY_DIR}/LucenaPackage/${PROJECT_NAME}Config.cmake.in")
			set (LUCENA_text "@PACKAGE_INIT@\n\ninclude(\"\${CMAKE_CURRENT_LIST_DIR}/${PROJECT_NAME}Targets.cmake\")\n")

			if (LUCENA_PLATFORM_PREFIX)
				string (APPEND LUCENA_text "
# The platform definitions come from the consuming project’s own
# configuration (`CMAKE_SYSTEM_NAME`, `CMAKE_OSX_SYSROOT`), once per imported
# target, so the package is the same for every platform.
include(\"\${CMAKE_CURRENT_LIST_DIR}/LucenaTargetPlatform.cmake\")
")

				foreach (LUCENA_target IN LISTS LUCENA_TARGETS)
					set (LUCENA_imported "${LUCENA_NAMESPACE}${LUCENA_target}")
					string (APPEND LUCENA_text "
get_property(_lucena_platform_set TARGET ${LUCENA_imported} PROPERTY LUCENA_TARGET_PLATFORM_SET)

if (NOT _lucena_platform_set)
	lucena_target_platform(${LUCENA_imported} PLAIN PREFIX ${LUCENA_PLATFORM_PREFIX})
	set_property(TARGET ${LUCENA_imported} PROPERTY LUCENA_TARGET_PLATFORM_SET TRUE)
endif()

unset(_lucena_platform_set)
")
				endforeach()
			endif()

			string (APPEND LUCENA_text "\ncheck_required_components(\"${PROJECT_NAME}\")\n")
			#	Written as is: `@PACKAGE_INIT@` is for `configure_package_config_file`.
			set (LUCENA_old_text)

			if (EXISTS "${LUCENA_CONFIG_TEMPLATE}")
				file (READ "${LUCENA_CONFIG_TEMPLATE}" LUCENA_old_text)
			endif()

			if (NOT LUCENA_text STREQUAL LUCENA_old_text)
				file (WRITE "${LUCENA_CONFIG_TEMPLATE}" "${LUCENA_text}")
			endif()
		endif()

		configure_package_config_file (
			"${LUCENA_CONFIG_TEMPLATE}"
			"${PROJECT_BINARY_DIR}/${PROJECT_NAME}Config.cmake"
			INSTALL_DESTINATION ${LUCENA_package_dir}
		)

		install (
			EXPORT ${PROJECT_NAME}_Targets
			FILE ${PROJECT_NAME}Targets.cmake
			NAMESPACE ${LUCENA_NAMESPACE}
			DESTINATION ${LUCENA_package_dir}
		)

		set (LUCENA_cmake_files
			"${PROJECT_BINARY_DIR}/${PROJECT_NAME}Config.cmake"
			"${PROJECT_BINARY_DIR}/${PROJECT_NAME}ConfigVersion.cmake"
			${LUCENA_EXTRA_CMAKE_FILES}
		)

		if (LUCENA_PLATFORM_PREFIX)
			list (APPEND LUCENA_cmake_files "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/LucenaTargetPlatform.cmake")
		endif()

		install (FILES ${LUCENA_cmake_files} DESTINATION ${LUCENA_package_dir})
	endif()

	#	CPack: the install tree, as one archive per format. Source bundles
	#	aren't made here; GitHub makes them from the tagged sources.
	set (
		LUCENA_PACKAGE_SUFFIX "${CMAKE_SYSTEM_NAME}-${CMAKE_SYSTEM_PROCESSOR}"
		CACHE STRING "Suffix for the names of platform-specific packages"
	)

	set (CPACK_PACKAGE_NAME "${PROJECT_NAME}")
	set (CPACK_PACKAGE_DESCRIPTION_SUMMARY "${PROJECT_DESCRIPTION}")
	set (CPACK_PACKAGE_VERSION "${PROJECT_VERSION}")

	if (LUCENA_KIND STREQUAL "HEADER_ONLY")
		set (CPACK_PACKAGE_FILE_NAME "${PROJECT_NAME}-${PROJECT_VERSION}")
	else()
		set (CPACK_PACKAGE_FILE_NAME "${PROJECT_NAME}-${PROJECT_VERSION}-${LUCENA_PACKAGE_SUFFIX}")
	endif()

	if (LUCENA_VENDOR)
		set (CPACK_PACKAGE_VENDOR "${LUCENA_VENDOR}")
	endif()

	if (LUCENA_LICENSE)
		set (CPACK_RESOURCE_FILE_LICENSE "${LUCENA_LICENSE}")
	endif()

	set (CPACK_GENERATOR "${LUCENA_CPACK_GENERATORS}")
	set (CPACK_INCLUDE_TOPLEVEL_DIRECTORY ON)
	set (CPACK_SOURCE_GENERATOR "")
	set (CPACK_VERBATIM_VARIABLES ON)

	include (CPack)
endfunction()
