#!/usr/bin/env bash
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Validate the generated SBOMs against the schemas their specifications publish.
#
# Usage: validate_sboms.sh <cyclonedx_file> <spdx_file>
#
# The PATH must hold check-jsonschema and pyspdxtools (`pip install check-jsonschema
# spdx-tools`). Schema URLs are pinned to the specification versions the serializers in
# tools/sbom target.
#
# The CycloneDX schema refers to two others, which it places on cyclonedx.org. When that
# site can't supply them, the document is checked again with CycloneDX's own copies on
# GitHub, from the same release as the schema. An outage of the site then stops neither a
# pull request nor a release. A document that breaks the schema fails either way.
#
# The SPDX schema leaves rules out that SPDX's own validator, pyspdxtools, applies.
#
# Exits 0 when both documents are valid, and 1 otherwise.

set -euo pipefail

[ $# -eq 2 ] || { echo "Usage: validate_sboms.sh <cyclonedx_file> <spdx_file>" >&2; exit 1; }

cyclonedx_file=$1
spdx_file=$2

CYCLONEDX_SCHEMA='https://raw.githubusercontent.com/CycloneDX/specification/1.6/schema/bom-1.6.schema.json'
SPDX_SCHEMA='https://raw.githubusercontent.com/spdx/spdx-spec/v2.3/schemas/spdx-schema.json'

# check-jsonschema's words for a schema it could not fetch. An invalid document gets others.
UNAVAILABLE="Failure resolving \$ref within schema"

if report=$(check-jsonschema --schemafile "$CYCLONEDX_SCHEMA" "$cyclonedx_file" 2>&1); then
  echo "$report"
else
  echo "$report"
  grep --quiet --fixed-strings "$UNAVAILABLE" <<< "$report" || exit 1

  echo "::warning::cyclonedx.org did not supply a CycloneDX schema. Checking with the copies on GitHub."
  # The base URI is where the schema's references to other schemas start from
  check-jsonschema --base-uri "$CYCLONEDX_SCHEMA" --schemafile "$CYCLONEDX_SCHEMA" "$cyclonedx_file"
fi

check-jsonschema --schemafile "$SPDX_SCHEMA" "$spdx_file"
pyspdxtools --infile "$spdx_file"

echo "Both SBOMs are valid."
