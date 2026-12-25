#[[#############################################################################

    Lucena Workflows
    “LucenaTargetPlatform.cmake”
    Copyright © 2019-2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_target_platform (<target> <BUILD_INTERFACE|PLAIN> PREFIX <prefix>)

	Adds interface definitions naming the target platform, from the
	configuring project’s `CMAKE_SYSTEM_NAME` and `CMAKE_OSX_SYSROOT`:

		<prefix>_PACKAGING_API   "macOS", "iOS", "tvOS", "watchOS",
		                         "visionOS", "WinAPI", "X11" or "Empty"
		<prefix>_TARGET_OS_MACOS, _IOS, _WINAPI, _X11 or _EMPTY   1
		<prefix>_TARGET_OS_IOS_SIM                        1 for a simulator

	tvOS, watchOS and visionOS report as `_TARGET_OS_IOS`; only
	`_PACKAGING_API` keeps the real name. A simulator build is recognized from
	the sysroot (e.g. `-DCMAKE_OSX_SYSROOT=iphonesimulator`). With the Xcode
	generator, choose the sysroot when configuring: switching SDKs inside Xcode
	afterwards can’t change these definitions. Other systems are an error.

	Configure with `-DLUCENA_TARGET_PLATFORM=EMPTY` for the Empty platform: a
	placeholder without platform code, which builds on any system. It applies
	to the whole build, so a consumer of a package has to choose it too.

	A package that’s the same for every platform (a header-only library) can’t
	bake these into its exported target. Install this file with the package,
	and have the package’s config file call this function on the imported
	target with `PLAIN`, in the consumer’s own configure; in the build tree,
	call it with `BUILD_INTERFACE`, which keeps the definitions out of the
	export (and, for a compiled library, also applies them to its own
	sources). `lucena_install_package(PLATFORM_PREFIX)` does both.

#]]

include_guard (GLOBAL)

function (lucena_target_platform LUCENA_target LUCENA_wrap)
	cmake_parse_arguments (PARSE_ARGV 2 LUCENA "" "PREFIX" "")

	if (NOT LUCENA_PREFIX)
		message (FATAL_ERROR "lucena_target_platform: give PREFIX")
	endif()

	set (P "${LUCENA_PREFIX}")
	set (LUCENA_defs)

	if ("${LUCENA_TARGET_PLATFORM}" STREQUAL "EMPTY")
		list (APPEND LUCENA_defs
			${P}_PACKAGING_API="Empty"
			${P}_TARGET_OS_EMPTY=1)
	elseif (NOT "${LUCENA_TARGET_PLATFORM}" STREQUAL "")
		message (FATAL_ERROR "LUCENA_TARGET_PLATFORM is “${LUCENA_TARGET_PLATFORM}”: use EMPTY, or leave it unset for the system’s own platform")
	elseif ("${CMAKE_SYSTEM_NAME}" STREQUAL "Darwin")
		list (APPEND LUCENA_defs
			${P}_PACKAGING_API="macOS"
			${P}_TARGET_OS_MACOS=1)
	elseif ("${CMAKE_SYSTEM_NAME}" MATCHES "^(iOS|tvOS|watchOS|visionOS)$")
		list (APPEND LUCENA_defs
			${P}_PACKAGING_API="${CMAKE_SYSTEM_NAME}"
			${P}_TARGET_OS_IOS=1)

		if ("${CMAKE_OSX_SYSROOT}" MATCHES "[Ss]imulator")
			list (APPEND LUCENA_defs ${P}_TARGET_OS_IOS_SIM=1)
		endif()
	elseif ("${CMAKE_SYSTEM_NAME}" MATCHES "Windows")
		list (APPEND LUCENA_defs
			${P}_PACKAGING_API="WinAPI"
			${P}_TARGET_OS_WINAPI=1)
	elseif ("${CMAKE_SYSTEM_NAME}" MATCHES "^(Linux|FreeBSD|NetBSD|OpenBSD)$")
		list (APPEND LUCENA_defs
			${P}_PACKAGING_API="X11"
			${P}_TARGET_OS_X11=1)
	else()
		message (FATAL_ERROR "${LUCENA_target} does not appear to support this platform (${CMAKE_SYSTEM_NAME})")
	endif()

	if ("${LUCENA_wrap}" STREQUAL "BUILD_INTERFACE")
		list (TRANSFORM LUCENA_defs PREPEND "$<BUILD_INTERFACE:")
		list (TRANSFORM LUCENA_defs APPEND ">")
	elseif (NOT "${LUCENA_wrap}" STREQUAL "PLAIN")
		message (FATAL_ERROR "lucena_target_platform: the second argument must be BUILD_INTERFACE or PLAIN")
	endif()

	#	A compiled library’s own sources need them too; imported and interface
	#	targets only pass them on.
	get_target_property (LUCENA_type ${LUCENA_target} TYPE)

	if ("${LUCENA_wrap}" STREQUAL "BUILD_INTERFACE"
			AND NOT LUCENA_type STREQUAL "INTERFACE_LIBRARY")
		set (LUCENA_scope PUBLIC)
	else()
		set (LUCENA_scope INTERFACE)
	endif()

	target_compile_definitions (${LUCENA_target} ${LUCENA_scope} ${LUCENA_defs})
endfunction()
