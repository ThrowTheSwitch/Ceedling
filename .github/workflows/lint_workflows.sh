#!/usr/bin/env bash
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Check the workflows, and the shell scripts beside them, for mistakes.
#
# Usage: lint_workflows.sh
#
# actionlint checks each workflow's syntax and expressions, and passes the commands in its
# `run:` steps to shellcheck. The scripts beside the workflows go to shellcheck directly.
# Commands inside the composite actions (`.github/actions`) are not checked.
#
# The PATH must hold shellcheck, as it does on GitHub's Linux runners. An actionlint on the
# PATH is used as it is, whatever its version. Without one, the version below is downloaded
# for Linux and refused unless its checksum matches.
#
# Exits 0 when nothing is found, and 1 on any finding or a failed download.

set -euo pipefail

ACTIONLINT_VERSION='1.7.12'
ACTIONLINT_SHA256='8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8'

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

command -v shellcheck > /dev/null || { echo "shellcheck is not on the PATH" >&2; exit 1; }

actionlint=$(command -v actionlint || true)
if [ -z "$actionlint" ]; then
  tools=$(mktemp -d)
  trap 'rm -rf "$tools"' EXIT
  archive=actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz
  curl --fail --silent --show-error --location --retry 3 --output "$tools/$archive" \
    "https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/${archive}"
  echo "${ACTIONLINT_SHA256}  $tools/$archive" | sha256sum --check --quiet
  tar -xzf "$tools/$archive" -C "$tools" actionlint
  actionlint=$tools/actionlint
fi

# Each runs whether or not the other finds something
status=0
"$actionlint" -color || status=1
shellcheck .github/workflows/*.sh || status=1

[ "$status" -ne 0 ] || echo "No findings in the workflows or their scripts."
exit "$status"
