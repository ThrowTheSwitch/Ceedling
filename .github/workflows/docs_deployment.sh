#!/usr/bin/env bash
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Decide where a release or pre-release tag publishes Ceedling's documentation.
#
# Usage: docs_deployment.sh <tag>
#
#   <tag>  Git tag being released (e.g. v1.3.0, v1.3.0-pre.1). A pre-release
#          tag may also end -beta.N or -alpha.N, as prerelease.yml accepts.
#
# The repository's release tags are read with `git tag`, or from the TAGS
# environment variable (one per line) when it is set.
#
# Prints key=value lines for $GITHUB_OUTPUT:
#   deploy   true or false
#   task     the Rake task that deploys, such as docs:deploy:release:latest
#   version  the documentation version deployed to, always <major>.<minor>.0
#   reason   one line saying why, for the job's log
#
# Exits 0 with a decision. Exits 1 for a tag that is neither a release nor a
# pre-release.
#
# The site keeps one documentation version per minor release, which every patch
# release replaces. `ceedling help` links to it by the same rule (bin/docs_reference.rb).
#   - A release publishes its minor. It becomes `latest` unless a newer minor is
#     already released, so a patch to an older line never takes `latest`.
#   - A minor's x.y.0 pre-releases publish it with the pre-release banner, so its
#     link works before the release. Once any x.y release exists, pre-releases
#     publish nothing, which leaves the release's documentation in place.
#
# Local testing examples:
#   TAGS=$'v1.2.0\nv1.2.3' bash docs_deployment.sh v1.3.0        # 1.3.0, latest
#   TAGS=$'v1.2.0\nv1.3.0' bash docs_deployment.sh v1.2.4        # 1.2.0, not latest
#   TAGS=$'v1.2.0\nv1.2.3' bash docs_deployment.sh v1.3.0-pre.1  # 1.3.0, pre-release
#   TAGS=$'v1.2.0\nv1.2.3' bash docs_deployment.sh v1.2.4-pre.1  # nothing
#   TAGS=$'v1.2.0\nv1.2.3' bash docs_deployment.sh v1.3.0-beta.2 # 1.3.0, pre-release
#   bash docs_deployment.sh v1.3                                  # exit 1

set -euo pipefail

TAG="${1:?tag argument required}"

if [[ "$TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)(-(pre|beta|alpha)\.[0-9]+)?$ ]]; then
  MAJOR="${BASH_REMATCH[1]}"
  MINOR="${BASH_REMATCH[2]}"
  PATCH="${BASH_REMATCH[3]}"
  PRE="${BASH_REMATCH[4]}"
else
  echo "docs_deployment.sh: '${TAG}' is neither a release tag (v1.2.3) nor a pre-release tag (v1.2.3-pre.1, -beta.1, -alpha.1)" >&2
  exit 1
fi

VERSION="${MAJOR}.${MINOR}.0"

# Release tags only, as "<major> <minor>" pairs
if [[ -n "${TAGS+set}" ]]; then
  ALL_TAGS="$TAGS"
else
  ALL_TAGS="$(git tag --list 'v*')"
fi
RELEASED="$(grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' <<< "$ALL_TAGS" | sed -E 's/^v([0-9]+)\.([0-9]+)\..*/\1 \2/' || true)"

decide() {
  echo "deploy=$1"
  echo "task=$2"
  echo "version=${VERSION}"
  echo "reason=$3"
}

if [[ -n "$PRE" ]]; then
  if grep -qx "${MAJOR} ${MINOR}" <<< "$RELEASED"; then
    decide false "" "${MAJOR}.${MINOR} is released, so its documentation stays the release's"
  elif [[ "$PATCH" != "0" ]]; then
    decide false "" "only a ${MAJOR}.${MINOR}.0 pre-release publishes ${MAJOR}.${MINOR}'s documentation before its release"
  else
    decide true "docs:deploy:prerelease" "${TAG} is a pre-release of unreleased ${MAJOR}.${MINOR}"
  fi
  exit 0
fi

# A release takes `latest` unless a newer minor is already released
NEWER="$(awk -v major="$MAJOR" -v minor="$MINOR" '$1 > major || ($1 == major && $2 > minor)' <<< "$RELEASED")"
if [[ -z "$NEWER" ]]; then
  decide true "docs:deploy:release:latest" "${TAG} is a release of the newest minor"
else
  decide true "docs:deploy:release" "${TAG} is a release, and a newer minor is already released"
fi
