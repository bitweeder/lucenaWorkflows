#[[#############################################################################

    Lucena Workflows
    “LucenaGitRef.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_git_ref (<out-var> <name> <url> <ref>)

	Sets `<out-var>` in the caller’s scope to the Git ref to fetch the
	dependency `<name>` at. If `<ref>` is a minor version, `vX.Y`, that’s the
	tag of its newest patch release, `vX.Y.Z`, so a project picks up fixes
	without a change of its own. Any other ref, such as `v1.2.3` or a commit,
	is used as it is. Use it on the ref given to `FetchContent_Declare`:

		lucena_git_ref (LFOO_ref lucenaFoo "${LFOO_url}" "${LUCENAFOO_GIT_REF}")
		FetchContent_Declare (lucenaFoo … GIT_TAG "${LFOO_ref}" …)

	`<url>` is where the tags are looked up, each time the project is
	configured, so give it the URL that’s fetched from, after
	`lucena_git_url`. When a newer patch release appears, an existing build
	directory fetches it. Prereleases (`v1.2.3-rc1`) are never chosen.

	The version found is recorded in the build directory, and used again if the
	lookup fails, e.g. offline. With none recorded, `<out-var>` is `vX.Y`
	itself: that isn’t an error yet, because `FetchContent` may still find an
	installed package. Otherwise, the fetch fails.

	These FetchContent settings affect it:
	- `FETCHCONTENT_SOURCE_DIR_<NAME>`: nothing is looked up, since nothing
	  is fetched
	- `FETCHCONTENT_FULLY_DISCONNECTED`: nothing is looked up, and the recorded
	  version is used
	- `FETCHCONTENT_UPDATES_DISCONNECTED`, or the same for one dependency: the
	  recorded version is kept, and looked up only if there is none

#]]

include_guard (GLOBAL)

function (lucena_git_ref LUCENA_out LUCENA_name LUCENA_url LUCENA_ref)
	string (TOUPPER "${LUCENA_name}" LUCENA_upper)

	if (NOT LUCENA_ref MATCHES "^v[0-9]+\\.[0-9]+$" OR FETCHCONTENT_SOURCE_DIR_${LUCENA_upper})
		set (${LUCENA_out} "${LUCENA_ref}" PARENT_SCOPE)
		return ()
	endif()

	set (LUCENA_record "_lucena_latest_${LUCENA_name}_${LUCENA_ref}")
	set (LUCENA_latest "$CACHE{${LUCENA_record}}")
	set (LUCENA_problem "")

	if (FETCHCONTENT_FULLY_DISCONNECTED)
		set (LUCENA_problem "FetchContent is disconnected")
	elseif (LUCENA_latest
		AND (FETCHCONTENT_UPDATES_DISCONNECTED OR FETCHCONTENT_UPDATES_DISCONNECTED_${LUCENA_upper})
	)
		set (LUCENA_problem "FetchContent’s updates are disconnected")
	else()
		find_package (Git QUIET)

		if (GIT_EXECUTABLE)
			#	Without the prompt, a missing login fails instead of waiting.
			execute_process (
				COMMAND "${CMAKE_COMMAND}" -E env GIT_TERMINAL_PROMPT=0
					"${GIT_EXECUTABLE}" ls-remote --tags --refs
					"${LUCENA_url}" "refs/tags/${LUCENA_ref}.*"
				RESULT_VARIABLE LUCENA_result
				OUTPUT_VARIABLE LUCENA_output
				ERROR_VARIABLE LUCENA_error
				TIMEOUT 15
			)

			if (LUCENA_result EQUAL 0)
				string (REPLACE "." "\\." LUCENA_pattern "${LUCENA_ref}")
				string (
					REGEX MATCHALL "refs/tags/${LUCENA_pattern}\\.[0-9]+[\r\n]"
					LUCENA_tags "${LUCENA_output}"
				)
				list (TRANSFORM LUCENA_tags REPLACE "^refs/tags/|[\r\n]" "")
				list (SORT LUCENA_tags COMPARE NATURAL ORDER DESCENDING)

				if (LUCENA_tags)
					list (GET LUCENA_tags 0 LUCENA_latest)
					set (${LUCENA_record} "${LUCENA_latest}" CACHE INTERNAL "")
				else()
					set (LUCENA_problem "${LUCENA_url} has no ${LUCENA_ref} release")
				endif()
			else()
				string (STRIP "${LUCENA_error}" LUCENA_error)
				set (LUCENA_problem "couldn’t read the tags of ${LUCENA_url} (${LUCENA_result}): ${LUCENA_error}")
			endif()
		else()
			set (LUCENA_problem "Git wasn’t found")
		endif()
	endif()

	if (NOT LUCENA_problem)
		message (STATUS "${LUCENA_name} ${LUCENA_ref}: using ${LUCENA_latest}")
	elseif (LUCENA_latest)
		message (STATUS "${LUCENA_name} ${LUCENA_ref}: using ${LUCENA_latest}, the last one found; ${LUCENA_problem}")
	else()
		message (STATUS "${LUCENA_name} ${LUCENA_ref}: no patch release found; ${LUCENA_problem}")
		set (LUCENA_latest "${LUCENA_ref}")
	endif()

	set (${LUCENA_out} "${LUCENA_latest}" PARENT_SCOPE)
endfunction()
