#[[#############################################################################

    Lucena Workflows
    “LucenaFlagDefaults.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	Makes the optimization levels in `LucenaFlagOverrides.cmake` CMake’s
	defaults for the project. Include it from the root `CMakeLists.txt`
	**before** `project()`, which is when CMake reads them:

		include ("${CMAKE_CURRENT_SOURCE_DIR}/cmake/LucenaBootstrap.cmake")
		include (LucenaFlagDefaults)

		project (…)

	It does nothing when the project isn’t the top-level one, whose flags
	aren’t its to choose, or for a language whose
	`CMAKE_USER_MAKE_RULES_OVERRIDE_<LANG>` (or
	`CMAKE_USER_MAKE_RULES_OVERRIDE`) is already set. Pair it with
	`lucena_target_defaults` (`LucenaTargetDefaults.cmake`), which gives each
	target the rest of the settings.

#]]

#	`PROJECT_NAME` is set once any `project()` has run, so this is too late,
#	or in a subproject. Being late in the top-level project would do nothing
#	without a word, so say so.
if (NOT CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
	return ()
endif ()

if (DEFINED PROJECT_NAME)
	message (AUTHOR_WARNING "LucenaFlagDefaults must be included before project(); it has no effect here")
	return ()
endif ()

foreach (LUCENA_lang IN ITEMS C CXX)
	if (NOT DEFINED CMAKE_USER_MAKE_RULES_OVERRIDE
			AND NOT DEFINED CMAKE_USER_MAKE_RULES_OVERRIDE_${LUCENA_lang})
		set (CMAKE_USER_MAKE_RULES_OVERRIDE_${LUCENA_lang}
			"${CMAKE_CURRENT_LIST_DIR}/LucenaFlagOverrides.cmake")
	endif ()
endforeach ()

unset (LUCENA_lang)
