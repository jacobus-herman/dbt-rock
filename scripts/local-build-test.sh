#!/usr/bin/env bash
# Local end-to-end test of the rock build + smoke test, without GitHub Actions.
#
# Usage: sudo scripts/local-build-test.sh [variant] [arch]
#   e.g. sudo scripts/local-build-test.sh duckdb amd64
#
# Needs: snap rockcraft (latest/stable), docker, skopeo, jq, network access to
# github.com and public.cdn.getdbt.com. Run with sudo because rockcraft
# --destructive-mode chowns the rootfs. Produces and smoke-tests one rock for
# one variant/arch, exactly like the CI build job does.
set -euo pipefail
variant="${1:-duckdb}"
arch="${2:-amd64}"
cd "$(dirname "$0")/.."

# If the repo's project/ dir holds a real dbt project, the pack below bakes it
# into the rock — tell the smoke test to verify /opt/dbt/project matches.
if [ -d project ] && [ -n "$(find project -mindepth 1 ! -name .gitkeep -print -quit)" ]; then
  export SMOKE_PROJECT_SRC=project
fi

v=$(sed -n 's/^version:[[:space:]]*"\([^"]*\)".*/\1/p' rockcraft.yaml | head -n 1)
echo "pinned dbt version: $v; testing variant=$variant arch=$arch"

# resolve tarball checksums the same way CI does
eval "$(env -u GITHUB_OUTPUT bash scripts/check-upstream.sh --shas "$v")"
: "${sha_amd64:?}" "${sha_arm64:?}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/out"

env DBT_VERSION="$v" DBT_SHA256_AMD64="$sha_amd64" DBT_SHA256_ARM64="$sha_arm64" \
  DBT_ADBC_DRIVERS="$variant" \
  rockcraft pack --destructive-mode --build-for "$arch" -o "$work/out/"

rock="$work/out/dbt_${v}_${arch}.rock"
echo "packed $rock"
bash scripts/smoke-test.sh "$rock" "$v" "$variant"
echo "local build + smoke test OK: $v $variant $arch"
