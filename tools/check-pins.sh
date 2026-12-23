#!/usr/bin/env bash
#
# Lucena Workflows
# “tools/check-pins.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See lucenaWorkflows’ LICENSE.md for details.
#
# lucenaWorkflows owns this script. The lucenaRepoT template copies it into
# projects that ask for it (`check_pins`), so change it in lucenaWorkflows.
# What’s specific to a repository goes in its `tools/pins.conf`.
#
# Find the newest official release of each tool in `pins.conf`, and compare it
# with the version the repository uses. That’s one of
#   - recorded in `.pins.lock`, next to `pins.conf` and untracked, which
#     `--write` updates. A build that takes its versions from there picks up a
#     tool’s new release, and changes only then.
#   - written in a tracked file, for a tool with the `pinned` option. It’s only
#     reported; change it by hand.
#
# `pins.conf` has one tool per line:
#
#   <name>  <source>  <id>  [<option>=<value> …]
#
# `<name>` gives the keys in `.pins.lock`, upper-cased with `-` as `_`:
# `sqlx-cli` becomes `SQLX_CLI_VERSION`. Sources: `github` (releases of
# <owner>/<repo>), `crates` (crates.io) and `pypi`. Options:
#
#   cooldown=<days>  Fixed minimum age for a release, whatever `--cooldown`
#                    says. Without it, the script’s default applies.
#   major=<n>        Stay on this major version; a newer one is only reported.
#   arm64=<asset>    The release asset whose SHA-256 becomes
#   amd64=<asset>    `<NAME>_SHA256_ARM64` or `<NAME>_SHA256_AMD64`, for
#                    `github` only. `{version}` stands for the version.
#   pinned=<file>:<text>
#                    The version is the first one that directly follows <text>
#                    in <file>, a path from the directory above `pins.conf`’s
#                    (the repository, for `tools/pins.conf`). “Directly” allows
#                    `v`, quotes, `:`, `=` and spaces between. <text> can’t hold
#                    spaces. Not combined with `arm64` or `amd64`.
#
# “Newest” is the highest plain version (`1.2.3`, so no prereleases) that isn’t
# a draft or yanked and has been out for the cooldown period. The recorded
# version is kept when it’s higher than that, unless upstream withdrew it.
#
# Exit status:
#   0  everything is current
#   1  there are new versions (recorded, with `--write`)
#   2  a tool needs attention: its lookup failed, or upstream replaced a
#      release’s files. It keeps its recorded values.
#   3  a tool has no usable values at all
#   4  usage or setup error

set -Euo pipefail
# set -x

# `main` sets these; the lock file goes next to `pins.conf`.
declare tools_path=''
declare conf_path=''
declare lock_path=''

declare -r version_regex='^[0-9]+(\.[0-9]+)+$'
declare -r sha256_regex='^[0-9a-f]{64}$'

# The values in `.pins.lock`, and those that will replace them.
declare -A recorded=()
declare -A selected=()

declare -i status=0
declare work_path=''
declare github_token=''

usage() {
  cat <<'USAGE'
Usage: check-pins.sh [--conf <file>] [--write] [--cooldown <days>]
       check-pins.sh [--conf <file>] [--cooldown <days>] <tool>…
       check-pins.sh [--conf <file>] --offline

  --conf <file>      The list of tools (default: `pins.conf` next to this
                     script).
  --write            Record the selected versions in `.pins.lock`.
  --cooldown <days>  Minimum age of a release (default 3). Tools with their own
                     `cooldown` in `pins.conf` ignore it.
  --offline          Look nothing up; only check that every tool is recorded.
  <tool>…            Check only these tools.
USAGE
}

fail() {
  printf 'check-pins.sh: %s\n' "$1" >&2
  exit 4
}

warn() {
  printf 'check-pins.sh: %s\n' "$1" >&2
}

raise() {
  status=$(( status > $1 ? status : $1 ))
}

report() {
  printf '%-14s %-12s %-12s %s\n' "$@"
}

# Anonymous GitHub API requests are limited to 60 an hour for each IP address;
# with any valid token it’s 5,000. Finding none is fine.
find_github_token() {
  github_token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"

  if [[ -z "${github_token:+x}" ]] && command -v gh >/dev/null; then
    github_token="$(gh auth token --hostname 'github.com' 2>/dev/null)" \
    || github_token=''
  fi

  # It goes into a header, so nothing but the characters tokens are made of.
  [[ "${github_token}" =~ ^[A-Za-z0-9_]+$ ]] || github_token=''
}

# Only GitHub’s API gets the token, on stdin to keep it out of the process list.
# A token can be expired, or refused by one organization’s policy, so a request
# that fails with it is made again without.
fetch() {
  if [[ -n "${github_token:+x}" && "$1" == 'https://api.github.com/'* ]]; then
    fetch_url "$1" -H '@-' <<<"Authorization: Bearer ${github_token}" 2>/dev/null \
    && return 0

    warn "retrying without the GitHub token: $1"
  fi

  fetch_url "$1"
}

fetch_url() {
  declare -r url="$1"
  shift

  # crates.io turns away clients that send no user agent.
  curl \
    --proto '=https' \
    --tlsv1.2 \
    --retry 2 \
    -fsSL \
    -m 30 \
    -A 'check-pins' \
    "$@" \
    "${url}"
}

source_url() {
  case "$1" in
    'github')
      printf 'https://api.github.com/repos/%s/releases?per_page=30' "$2"
      ;;
    'crates')
      printf 'https://crates.io/api/v1/crates/%s' "$2"
      ;;
    'pypi')
      printf 'https://pypi.org/pypi/%s/json' "$2"
      ;;
    *)
      return 1
      ;;
  esac
}

# The record is data: it’s parsed, never sourced, and only values of the
# expected form are used.
read_lock() {
  [[ -f "${lock_path}" ]] || return 0

  declare line='' key='' value='' regex=''
  while IFS='' read -r line || [[ -n "${line:+x}" ]]; do
    [[ -n "${line:+x}" && "${line}" != '#'* ]] || continue

    key="${line%%=*}"
    value="${line#*=}"

    case "${key}" in
      *_VERSION) regex="${version_regex}" ;;
      *_SHA256_ARM64|*_SHA256_AMD64) regex="${sha256_regex}" ;;
      'CHECKED_AT') regex='^[0-9]+$' ;;
      *) regex='^$' ;;
    esac

    if [[ "${value}" =~ ${regex} ]]; then
      recorded["${key}"]="${value}"
    else
      warn "ignoring a malformed line in ${lock_path}: ${key}"
    fi
  done <"${lock_path}"
}

write_lock() {
  declare temp_lock=''
  temp_lock="$(mktemp "${lock_path}.XXXXXX")" \
  || fail "can't write to ${tools_path}"

  if {
    printf '# Written by check-pins.sh; not tracked. See pins.conf.\n'
    printf 'CHECKED_AT=%s\n' "$(date +%s)"

    declare key=''
    for key in "${!selected[@]}"; do
      printf '%s=%s\n' "${key}" "${selected[${key}]}"
    done \
    | LC_ALL=C sort
  } >"${temp_lock}" \
  && mv -f "${temp_lock}" "${lock_path}"; then
    return 0
  fi

  rm -f "${temp_lock}"
  fail "can't write ${lock_path}"
}

# Prints the version a tracked file gives a tool, for `pinned=<file>:<text>`.
pinned_version() {
  declare -r file="${1%%:*}" text="${1#*:}"

  declare line='' rest=''
  while IFS='' read -r line || [[ -n "${line:+x}" ]]; do
    [[ "${line}" == *"${text}"* ]] || continue

    rest="${line#*"${text}"}"
    if [[ "${rest}" =~ ^[\"\'\ :=]*v?([0-9]+(\.[0-9]+)+) ]]; then
      printf '%s' "${BASH_REMATCH[1]}"
      return 0
    fi
  done <"${tools_path}/../${file}"

  return 1
}

# Prints `<version>|<arm64 digest>|<amd64 digest>|<note>` for a source’s JSON
# on stdin, or fails if no version is eligible.
#
# Everything is done in `jq`, since `date` and `sort -V` differ between hosts.
# shellcheck disable=SC2016 # `$…` is jq’s
declare -r select_program='
  def key: split(".") | map(tonumber);
  def seconds: sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601;
  def plain: test("^[0-9]+(\\.[0-9]+)+$");

  def releases:
    if $source == "github" then
      .[]
      | select((.draft or .prerelease) | not)
      | { version: (.tag_name | ltrimstr("v")), time: .published_at, assets }
    elif $source == "crates" then
      .versions[]
      | select(.yanked | not)
      | { version: .num, time: .created_at }
    else
      .releases
      | to_entries[]
      | select((.value | length) > 0 and (.value | any(.yanked) | not))
      | { version: .key, time: (.value | map(.upload_time_iso_8601) | max) }
    end;

  def digest($template; $version):
    if $template == "" then ""
    else
      ($template | split("{version}") | join($version)) as $name
      | [.assets[] | select(.name == $name) | .digest // ""]
      | (.[0] // "")
      | ltrimstr("sha256:")
    end;

  [releases | select(.version | plain)]
  | sort_by(.version | key)
  | . as $all
  | map(select($major == "" or (.version | key | .[0] | tostring) == $major)) as $ours
  | ($ours | map(select(now - (.time | seconds) >= $cooldown * 86400)) | last) as $best
  | ($ours | map(select(.version == $recorded)) | last) as $kept
  | (
      if $kept != null
      and ($best == null or ($kept.version | key) > ($best.version | key))
      then $kept
      else $best
      end
    ) as $chosen
  | if $chosen == null then error("no eligible release") else . end
  | ($chosen.version | key) as $chosen_key
  | ($ours | last) as $newest
  | [
      (
        select($recorded != "" and $kept == null)
        | select(($recorded | key) > $chosen_key)
        | "\($recorded) was withdrawn"
      ),
      (
        select(($newest.version | key) > $chosen_key)
        | ($cooldown - (now - ($newest.time | seconds)) / 86400) as $left
        | "\($newest.version) is cooling down, \($left | ceil)d left"
      ),
      (
        ($all | last)
        | select($major != "" and (.version | key | .[0]) > ($major | tonumber))
        | "\(.version) is a new major"
      )
    ] as $notes
  | [
      $chosen.version,
      ($chosen | digest($arm64; $chosen.version)),
      ($chosen | digest($amd64; $chosen.version)),
      ($notes | join("; "))
    ]
  | join("|")
'

# Keeps a tool’s recorded values, for want of better ones.
keep_recorded() {
  declare -r name="$1" key="$2" reason="$3"
  shift 3

  declare field=''
  for field in "$@"; do
    if [[ -z "${recorded[${field}]:+x}" ]]; then
      report "${name}" "${recorded[${key}_VERSION]:--}" '?' "${reason}, NOTHING RECORDED"
      raise 3
      return
    fi
  done

  for field in "$@"; do
    selected["${field}"]="${recorded[${field}]}"
  done

  report "${name}" "${recorded[${key}_VERSION]}" '?' "${reason}, keeping recorded"
  raise 2
}

check_tool() {
  declare -r name="$1" source="$2" default_cooldown="$3"
  shift 4

  declare key="${name^^}"
  key="${key//-/_}"

  declare -A options=()
  declare option=''
  for option in "$@"; do
    options["${option%%=*}"]="${option#*=}"
  done

  declare -a fields=("${key}_VERSION")
  [[ -z "${options['arm64']:+x}" ]] || fields+=("${key}_SHA256_ARM64")
  [[ -z "${options['amd64']:+x}" ]] || fields+=("${key}_SHA256_AMD64")

  # A pinned tool’s “recorded” version is the one in its file, and it’s never
  # written to the lock file.
  declare -r pinned="${options['pinned']:-}"
  if [[ -n "${pinned:+x}" ]]; then
    [[ "${pinned}" == ?*:?* && ${#fields[@]} -eq 1 ]] \
    || fail "${name}: 'pinned' takes <file>:<text>, without 'arm64' or 'amd64'"

    [[ -f "${tools_path}/../${pinned%%:*}" ]] \
    || fail "${name}: ${pinned%%:*} is missing"

    recorded["${key}_VERSION"]="$(pinned_version "${pinned}")" \
    || fail "${name}: no version follows '${pinned#*:}' in ${pinned%%:*}"
  fi

  if [[ "${offline}" == 'yes' ]]; then
    declare field=''
    for field in "${fields[@]}"; do
      if [[ -z "${recorded[${field}]:+x}" ]]; then
        report "${name}" '-' '-' 'NOTHING RECORDED'
        raise 3
        return
      fi
    done

    report "${name}" "${recorded[${key}_VERSION]}" '-' 'recorded'
    return
  fi

  if [[ ! -s "${work_path}/${name}.json" ]]; then
    keep_recorded "${name}" "${key}" 'LOOKUP FAILED' "${fields[@]}"
    return
  fi

  declare -r current="${recorded[${key}_VERSION]:-}"

  declare result=''
  result="$(
    jq \
      -r \
      --arg source "${source}" \
      --arg recorded "${current}" \
      --arg major "${options['major']:-}" \
      --arg arm64 "${options['arm64']:-}" \
      --arg amd64 "${options['amd64']:-}" \
      --argjson cooldown "${options['cooldown']:-${default_cooldown}}" \
      "${select_program}" \
      "${work_path}/${name}.json"
  )" || {
    keep_recorded "${name}" "${key}" 'NO USABLE RELEASE' "${fields[@]}"
    return
  }

  declare version='' arm64='' amd64='' note=''
  IFS='|' read -r version arm64 amd64 note <<<"${result}"

  # Don’t rely on exit statuses alone: `jq` succeeds on empty input, for one.
  if [[ ! "${version}" =~ ${version_regex} ]]; then
    keep_recorded "${name}" "${key}" 'NO USABLE RELEASE' "${fields[@]}"
    return
  fi

  declare -A found=(["${key}_VERSION"]="${version}")
  [[ -z "${options['arm64']:+x}" ]] || found["${key}_SHA256_ARM64"]="${arm64}"
  [[ -z "${options['amd64']:+x}" ]] || found["${key}_SHA256_AMD64"]="${amd64}"

  declare field=''
  for field in "${fields[@]:1}"; do
    if [[ ! "${found[${field}]}" =~ ${sha256_regex} ]]; then
      keep_recorded "${name}" "${key}" "NO DIGEST FOR ${version}" "${fields[@]}"
      return
    fi

    # A published release’s files shouldn’t change. If they have, don’t follow:
    # the recorded hash makes the next download fail instead.
    if [[ "${version}" == "${current}" \
    && -n "${recorded[${field}]:+x}" \
    && "${recorded[${field}]}" != "${found[${field}]}" ]]; then
      keep_recorded "${name}" "${key}" "FILES OF ${version} REPLACED UPSTREAM" "${fields[@]}"
      return
    fi
  done

  declare verdict='ok'
  for field in "${fields[@]}"; do
    selected["${field}"]="${found[${field}]}"
    [[ "${recorded[${field}]:-}" == "${found[${field}]}" ]] || verdict='UPDATE'
  done
  [[ "${verdict}" == 'ok' ]] || raise 1

  report "${name}" "${current:--}" "${version}" "${verdict}${note:+ (${note})}"
}

# Whether a `pins.conf` row has the `pinned` option.
is_pinned() {
  [[ " $1" =~ [[:space:]]pinned= ]]
}

main() {
  declare write='no'
  declare offline='no'
  declare cooldown='3'
  declare -a only=()

  conf_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)/pins.conf"

  while (( $# > 0 )); do
    case "$1" in
      '--conf')
        conf_path="${2:-}"
        [[ -n "${conf_path:+x}" ]] || fail '--conf takes a file'
        shift
        ;;
      '--write')
        write='yes'
        ;;
      '--offline')
        offline='yes'
        ;;
      '--cooldown')
        cooldown="${2:-}"
        [[ "${cooldown}" =~ ^(0|[1-9][0-9]{0,3})$ ]] \
        || fail '--cooldown takes a number of days'
        shift
        ;;
      '-h'|'--help')
        usage
        exit 0
        ;;
      -*)
        usage >&2
        exit 4
        ;;
      *)
        only+=("$1")
        ;;
    esac
    shift
  done

  [[ "${write}" == 'no' || ( "${offline}" == 'no' && ${#only[@]} -eq 0 ) ]] \
  || fail "--write can't be combined with --offline or a list of tools"

  declare command=''
  for command in 'curl' 'jq'; do
    command -v "${command}" >/dev/null \
    || fail "${command} is required"
  done

  [[ -f "${conf_path}" ]] || fail "${conf_path} is missing"
  tools_path="$(cd "$(dirname "${conf_path}")" &>/dev/null && pwd)" \
  || fail "can't read ${conf_path}'s directory"
  lock_path="${tools_path}/.pins.lock"

  declare -a rows=()
  declare line='' name='' wanted=''
  while IFS='' read -r line || [[ -n "${line:+x}" ]]; do
    [[ "${line}" =~ ^[[:space:]]*(#|$) ]] && continue
    read -r name _ <<<"${line}"

    if (( ${#only[@]} > 0 )); then
      for wanted in "${only[@]}"; do
        [[ "${wanted}" != "${name}" ]] || rows+=("${line}")
      done
    else
      rows+=("${line}")
    fi
  done <"${conf_path}"

  (( ${#rows[@]} > 0 || ${#only[@]} > 0 )) || fail "${conf_path} lists no tools"
  (( ${#rows[@]} > 0 && ( ${#only[@]} == 0 || ${#rows[@]} == ${#only[@]} ) )) \
  || fail 'no such tool in pins.conf'

  read_lock

  work_path="$(mktemp -d)" || fail "can't create a temporary directory"
  trap 'rm -rf "${work_path}"' EXIT

  declare row='' url=''
  declare -a columns=()

  if [[ "${offline}" == 'no' ]]; then
    find_github_token

    for row in "${rows[@]}"; do
      read -ra columns <<<"${row}"
      url="$(source_url "${columns[1]}" "${columns[2]}")" \
      || fail "${columns[0]}: unknown source '${columns[1]}'"

      # The name appears only once the download is complete.
      {
        fetch "${url}" >"${work_path}/${columns[0]}.part" \
        && mv "${work_path}/${columns[0]}.part" "${work_path}/${columns[0]}.json"
      } &
    done
    wait
  fi

  report 'TOOL' 'RECORDED' 'LATEST' 'STATUS'
  for row in "${rows[@]}"; do
    read -ra columns <<<"${row}"
    check_tool "${columns[0]}" "${columns[1]}" "${cooldown}" "${columns[@]:2}"

    if is_pinned "${row}"; then
      declare pinned_key="${columns[0]^^}"
      unset "selected[${pinned_key//-/_}_VERSION]"
    fi
  done

  [[ "${write}" == 'no' ]] || write_lock

  exit "${status}"
}

main "$@"
