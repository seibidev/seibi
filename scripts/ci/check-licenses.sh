#!/usr/bin/env bash
# Fails when any dependency carries a license outside the allowlist.
# Unknown or unrecognized licenses fail too, so GPL, AGPL and LGPL are denied.
# Needs go-licenses (github.com/google/go-licenses/v2) on PATH.
set -euo pipefail

allowed="Apache-2.0,BSD-2-Clause,BSD-3-Clause,MIT,ISC,MPL-2.0"

go-licenses check ./... --ignore seibi.dev/seibi --allowed_licenses="${allowed}"
echo "go-licenses: all dependency licenses are in the allowlist (${allowed})"
