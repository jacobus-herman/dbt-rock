#!/usr/bin/env bash
# Smoke test a packed dbt rock: the binary runs and prints the expected
# version, the expected ADBC drivers are cached, and the image defaults dbt to
# the baked-in project location (DBT_PROJECT_DIR=/opt/dbt/project).
# Needs docker + skopeo.
# Usage: scripts/smoke-test.sh path/to/dbt_<version>_<arch>.rock <version-tag> [driver...]
#   e.g. scripts/smoke-test.sh out/dbt_v2.0.11_amd64.rock v2.0.11 postgresql duckdb
#
# System test: for each driver passed as argument, if tests/fixtures/<driver>/
# exists, it is mounted into the container at runtime and dbt debug + dbt build
# are run against it. This verifies the rock can execute a real dbt project
# end-to-end without baking the project into the image.
set -euo pipefail
rock="$1"; want="$2"; shift 2
img="dbt-smoke:ci"
# .rock files are OCI archives (index.json), not docker-archive (manifest.json)
skopeo copy "oci-archive:$rock" "docker-daemon:$img"
# NB: with pipefail, `... | grep -q` / `... | head -1` can fail with SIGPIPE when
# the reader exits early (big images) — capture into variables and match with
# here-strings instead
ver_out=$(docker run --rm --entrypoint /usr/bin/dbt "$img" --version)
grep -q "${want#v}" <<<"$ver_out"
ctr=$(docker create "$img")
tmp=""
trap 'docker rm -f "$ctr" >/dev/null; [ -z "$tmp" ] || rm -rf "$tmp"' EXIT
list=$(docker cp "$ctr:/var/cache/dbt" - | tar -t)
grep -q 'com.getdbt/adbc/.*\.so$' <<<"$list"
for d in "$@"; do
  grep -q "libadbc_driver_${d}-" <<<"$list" || { echo "missing driver: $d" >&2; exit 1; }
done
# every rock defaults dbt to the baked-in project location (generic rocks
# simply have no project there; --project-dir overrides the env var)
envs=$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$img")
grep -q '^DBT_PROJECT_DIR=/opt/dbt/project$' <<<"$envs" \
  || { echo "DBT_PROJECT_DIR=/opt/dbt/project missing from image env" >&2; exit 1; }
# the cache dir must be owned by the image's run user (rockcraft fixes _daemon_
# at uid 584792), so a rockcraft change to that uid fails here instead of
# silently making the cache read-only at runtime
user=$(docker inspect --format '{{.Config.User}}' "$img")
# docker export tar entries have no leading slash, so the pattern must not start with */
listing=$(docker export "$ctr" | tar -tv --wildcards 'var/cache/dbt')
owner=$(head -n 1 <<<"$listing" | awk '{print $2}' | cut -d/ -f1)
[ "$owner" = "$user" ] || { echo "cache dir owner $owner != image user $user" >&2; exit 1; }
# System test: for each driver passed as argument, if tests/fixtures/<driver>/
# exists, mount it into the container and run dbt debug + dbt build against it.
# This verifies the rock can execute a real dbt project end-to-end (parse,
# connect, build models, run tests) without baking the project into the image.
# To add a test for a new driver, create tests/fixtures/<driver>/ with a
# dbt_project.yml, profiles.yml, and models/ — it will be picked up
# automatically when the corresponding variant image is smoke-tested.
script_dir="$(cd "$(dirname "$0")" && pwd)"
fixtures_dir="$script_dir/../tests/fixtures"
for driver in "$@"; do
  test_project="$fixtures_dir/$driver"
  if [ ! -d "$test_project" ] || [ -z "$(find "$test_project" -mindepth 1 ! -name .gitkeep -print -quit)" ]; then
    continue
  fi
  echo "running dbt system test for driver: $driver"
  docker run --rm \
    -v "$test_project:/tmp/test-project:ro" \
    -e DBT_PROJECT_DIR=/tmp/test-project \
    -e DBT_PROFILES_DIR=/tmp/test-project \
    --entrypoint /usr/bin/dbt \
    "$img" debug --project-dir /tmp/test-project \
    || { echo "dbt debug failed for $driver" >&2; exit 1; }
  docker run --rm \
    -v "$test_project:/tmp/test-project:ro" \
    -e DBT_PROJECT_DIR=/tmp/test-project \
    -e DBT_PROFILES_DIR=/tmp/test-project \
    --entrypoint /usr/bin/dbt \
    "$img" build --project-dir /tmp/test-project \
    || { echo "dbt build failed for $driver" >&2; exit 1; }
  echo "dbt system test OK: $driver"
done
echo "smoke OK: $want"
