#!/usr/bin/env bash
# Smoke test a packed dbt rock: the binary runs and prints the expected
# version, the expected ADBC drivers are cached, and the image defaults dbt to
# the baked-in project location (DBT_PROJECT_DIR=/opt/dbt/project).
# Needs docker + skopeo.
# Usage: scripts/smoke-test.sh path/to/dbt_<version>_<arch>.rock <version-tag> [driver...]
#   e.g. scripts/smoke-test.sh out/dbt_v2.0.11_amd64.rock v2.0.11 postgresql duckdb
#
# System test: for each driver passed as argument, if tests/fixtures/<driver>/
# exists, it is copied into a container via docker cp and dbt debug + dbt build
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

# Verify writable runtime directories exist with correct ownership/permissions.
# In a base:bare chiselled rock the run user cannot create directories at
# arbitrary paths, so /tmp, /var/log/dbt, /var/target, and /home/dbt must be
# pre-created at build time (see scripts/build.sh). Without these, dbt fails
# at runtime when it tries to write logs/, target/, or temporary files.
# Anonymous usage analytics is disabled (DBT_SEND_ANONYMOUS_USAGE_STATS=false)
# so ~/.dbt/.user.yml is not written. /home/dbt is owned by _daemon_ so dbt
# can create subdirectories itself if needed.
# NB: capture full tar output into a variable before using head — piping
# docker export | tar | head causes SIGPIPE (exit 141) under pipefail when
# head exits early on large images. Same pattern as the cache dir check above.
for dir in tmp var/log/dbt var/target home/dbt; do
  dir_listing=$(docker export "$ctr" | tar -tv --wildcards "$dir" 2>/dev/null)
  if [ -z "$dir_listing" ]; then
    echo "missing writable directory: /$dir" >&2; exit 1
  fi
done
# /tmp must be world-writable with sticky bit (1777)
tmp_listing=$(docker export "$ctr" | tar -tv --wildcards 'tmp')
tmp_perms=$(head -n1 <<<"$tmp_listing" | awk '{print $1}')
[ "$tmp_perms" = "drwxrwxrwt" ] || { echo "/tmp has wrong permissions: $tmp_perms (expected drwxrwxrwt)" >&2; exit 1; }
# dbt-specific dirs and home must be owned by the run user
for dir in var/log/dbt var/target home/dbt; do
  dir_listing=$(docker export "$ctr" | tar -tv --wildcards "$dir")
  dir_owner=$(head -n1 <<<"$dir_listing" | awk '{print $2}' | cut -d/ -f1)
  [ "$dir_owner" = "$user" ] || { echo "/$dir owner $dir_owner != image user $user" >&2; exit 1; }
done
# System test: for each driver passed as argument, find a test project and
# run dbt debug + dbt build against it inside a container. Searches:
#   1. tests/fixtures/<driver>/     — minimal CI test fixture
#   2. examples/<driver>-project/   — documentation example (doubles as test)
# This verifies the rock can execute a real dbt project end-to-end (parse,
# connect, build models, run tests) without baking the project into the image.
#
# Uses docker create + docker cp + docker start because the base:bare chiselled
# rock has no shell — we cannot use `sh -c "cp ... && dbt ..."` inside the
# container. docker cp writes to the container's writable layer before start.
#
# To add a test for a new driver, create tests/fixtures/<driver>/ or
# examples/<driver>-project/ with a dbt_project.yml, profiles.yml, and models/.
# Note: fixtures must NOT have packages.yml — the rock has no git, so
# `dbt deps` cannot run in the smoke test container. The dbt deps path is
# demonstrated by examples/ (multi-stage Dockerfile), not exercised by CI.
script_dir="$(cd "$(dirname "$0")" && pwd)"
for driver in "$@"; do
  # Search for a test project: fixtures first, then examples
  test_project=""
  for candidate in \
    "$script_dir/../tests/fixtures/$driver" \
    "$script_dir/../examples/$driver-project"; do
    if [ -d "$candidate" ] && [ -n "$(find "$candidate" -mindepth 1 ! -name .gitkeep ! -name Dockerfile ! -name 'Dockerfile.*' ! -name README.md -print -quit)" ]; then
      test_project="$candidate"
      break
    fi
  done
  if [ -z "$test_project" ]; then
    continue
  fi
  # Safety net: skip projects with packages.yml. The rock has no git, so
  # `dbt deps` cannot run in the smoke test container. Fixtures in
  # tests/fixtures/ should never have packages.yml; this catches cases
  # where only an example (with deps) exists for a driver.
  if [ -f "$test_project/packages.yml" ]; then
    echo "skipping $driver: $test_project has packages.yml (dbt deps needs docker build)" >&2
    continue
  fi
  echo "running dbt system test for driver: $driver (from ${test_project##*/})"
  for cmd in debug build; do
    run_ctr=$(docker create \
      -e DBT_PROJECT_DIR=/tmp/test-project \
      -e DBT_PROFILES_DIR=/tmp/test-project \
      --entrypoint /usr/bin/dbt \
      "$img" "$cmd" --project-dir /tmp/test-project)
    docker cp "$test_project" "$run_ctr:/tmp/test-project"
    if ! docker start -a "$run_ctr"; then
      docker rm -f "$run_ctr" >/dev/null 2>&1
      echo "dbt $cmd failed for $driver" >&2; exit 1
    fi
    docker rm "$run_ctr" >/dev/null
  done
  echo "dbt system test OK: $driver"
done
echo "smoke OK: $want"
