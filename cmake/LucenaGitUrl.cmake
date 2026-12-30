#[[#############################################################################

    Lucena Workflows
    “LucenaGitUrl.cmake”
    Copyright © 2026 Lucena
    All Rights Reserved

    This file is distributed under the University of Illinois Open Source
    License. See LICENSE.md for details.

	lucena_git_url (<out-var> <url>)

	Sets `<out-var>` in the caller’s scope to the URL to fetch a repository
	from. That’s `<url>` itself, unless `LUCENA_GIT_SSH` is on: then an HTTPS
	URL on GitHub becomes the SSH one for the same repository. Any other URL,
	such as a mirror’s, is never changed. Use it on the URL given to
	`FetchContent_Declare`:

		lucena_git_url (LFOO_url "${LUCENAFOO_GIT_REPOSITORY}")
		FetchContent_Declare (lucenaFoo GIT_REPOSITORY "${LFOO_url}" …)

	It’s for private repositories, on a machine whose GitHub access is an SSH
	key: a collaborator’s fine-grained token can’t read somebody else’s
	private repository over HTTPS.

	Turn it on with `-DLUCENA_GIT_SSH=ON`, or for every project on a machine
	with an environment variable of the same name, which is also the only way
	with `cmake --workflow`, since that takes no `-D`. The CMake variable wins
	if both are set. Neither is recorded in the cache here, so a changed
	environment variable takes effect the next time a project is configured.

	Git can’t ask anything while CMake is configuring, so connect once by hand
	first (`ssh -T git@github.com`) to accept GitHub’s host key, and use an
	SSH agent if the key has a passphrase.

#]]

include_guard (GLOBAL)

function (lucena_git_url LUCENA_out LUCENA_url)
	if (DEFINED LUCENA_GIT_SSH)
		set (LUCENA_ssh "${LUCENA_GIT_SSH}")
	else()
		set (LUCENA_ssh "$ENV{LUCENA_GIT_SSH}")
	endif()

	if (LUCENA_ssh)
		string (
			REGEX REPLACE "^https://github\\.com/" "ssh://git@github.com/"
			LUCENA_url "${LUCENA_url}"
		)
	endif()

	set (${LUCENA_out} "${LUCENA_url}" PARENT_SCOPE)
endfunction()
