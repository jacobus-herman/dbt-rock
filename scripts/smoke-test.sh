#!/usr/bin/env bash
# Smoke test a packed dbt rock: the binary runs and prints the expected
# version, the expected ADBC drivers are cached, and the image defaults dbt to
# the baked-in project location (DBT_PROJECT_DIR=/opt/dbt/project).
# Needs docker + skopeo.
# Usage: scripts/smoke-test.sh path/to/dbt_<version>_<arch>.rock <version-tag> [driver...]
#   e.g. scripts/smoke-test.sh out/dbt_v2.0.11_amd64.rock v2.0.11 postgresql duckdb
# For project rocks, set SMOKE_PROJECT_SRC to the directory that was baked
# into the rock (the repo's project/): the rock's /opt/dbt/project must match
# it (placeholder .gitkeep files excluded) and be owned by the run user.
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
# Optional project-rock check (SMOKE_PROJECT_SRC set): the baked-in project
# must match the source directory and be owned by the run user, like the cache.
if [ -n "${SMOKE_PROJECT_SRC:-}" ]; then
  tmp=$(mktemp -d)
  docker cp "$ctr:/opt/dbt/project" - | tar -x -C "$tmp"
  diff -r --exclude=.gitkeep "$SMOKE_PROJECT_SRC" "$tmp/project" \
    || { echo "rock /opt/dbt/project differs from $SMOKE_PROJECT_SRC" >&2; exit 1; }
  plisting=$(docker export "$ctr" | tar -tv --wildcards 'opt/dbt/project')
  powner=$(head -n 1 <<<"$plisting" | awk '{print $2}' | cut -d/ -f1)
  [ "$powner" = "$user" ] || { echo "project dir owner $powner != image user $user" >&2; exit 1; }
fi
echo "smoke OK: $want"
