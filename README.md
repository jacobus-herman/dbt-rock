# dbt-rock
Source code for dbt Rock images.

## Building

    rockcraft pack

The build logic is in `scripts/build.sh` and is parameterised via environment
variables, so a pipeline can build any dbt OSS release:

| Variable           | Default                      | Purpose                                        |
|--------------------|------------------------------|------------------------------------------------|
| `DBT_VERSION`      | `version:` in rockcraft.yaml (release tag, e.g. `v2.0.15`; bare `2.0.15` also accepted) | dbt release to package |
| `DBT_SHA256_AMD64` | (required for amd64 builds)  | SHA256 of the x86_64 release tarball           |
| `DBT_SHA256_ARM64` | (required for arm64 builds)  | SHA256 of the aarch64 release tarball          |
| `DBT_ADBC_DRIVERS` | (required — no default)      | ADBC drivers to cache: space-separated names, `all`, or `none` |

The SHAs come from the release's `SHA256SUMS`. Example:

    DBT_VERSION=v2.0.15 \
    DBT_SHA256_AMD64=<sha256-of-x86_64-tarball> \
    DBT_SHA256_ARM64=<sha256-of-aarch64-tarball> \
      rockcraft pack

Note: rockcraft 1.x does not interpolate env vars in `rockcraft.yaml`, so the
image's `version:` label stays as written there; a pipeline building other
versions should set it too (e.g. `yq -i ".version = \"${DBT_VERSION}\"" rockcraft.yaml`).
The build fails if `DBT_VERSION` does not match `version:` in rockcraft.yaml
(set `DBT_ALLOW_VERSION_MISMATCH=1` to override).

After packing, smoke test the rock:

    scripts/smoke-test.sh out/dbt_v2.0.15_amd64.rock v2.0.15 postgresql duckdb

See `CI_CD.md` for the full pipeline.

## Image variants

The pipeline (see `CI_CD.md`) builds one image per ADBC driver variant, per
arch, published as multi-arch manifests `ghcr.io/<owner>/dbt:<version>-<variant>`:
`bigquery`, `clickhouse`, `databricks`, `dbt`,
`duckdb` (ships both `duckdb` and `duckdb_extended`), `mssql`, `postgresql`,
`redshift`, `salesforce`, `spark`, `snowflake`. There is deliberately no bare
`<version>`, `latest`, or combined `default` tag — every image names exactly
one driver variant.

    docker pull ghcr.io/<owner>/dbt:v2.0.15-duckdb       # release artifact
    docker pull ghcr.io/<owner>/dbt:v2.0.15-postgresql   # postgresql only
    docker pull ghcr.io/<owner>/dbt:latest-duckdb        # newest nightly of the latest version

The `<version>-<variant>` tags are immutable release artifacts. In addition, a
nightly build re-publishes the pinned version with fresh Ubuntu base slices as
`ghcr.io/<owner>/dbt:nightly-<yyyymmdd>-<base-digest>-<variant>` (e.g.
`nightly-20261122-a1b2c3d4e5f6-duckdb`) for security updates. The dbt binary
stays pinned by version + checksum; ADBC drivers are downloaded fresh at build
time (`dbt system install-drivers` fetches latest from the dbt CDN). A
base-digest short-circuit skips nightly builds when the Ubuntu base hasn't
changed, but a forced full rebuild every Monday ensures driver updates land
within a week. `latest-<variant>` always points at the newest nightly of the
latest dbt version (seeded from the release manifest, then re-pointed by each
nightly).

Accepted risk: the image sets
`DBT_ALLOW_EXPERIMENTAL_ADAPTERS=true` because the postgresql adapter is
experimental in dbt OSS v2.

## Project rocks

The same `rockcraft.yaml` also builds derived project rocks (the "rockcraft
re-build" path in `DIRECTION.md`): the optional `dbt-project` part copies the
repo's `project/` directory into the rock at `/opt/dbt/project`.

    # drop your dbt project (dbt_project.yml, models/, seeds/, ...) into project/
    rockcraft clean dbt-project # parts are cached; clean after editing project/
    rockcraft pack

- With `project/` absent or holding only its `.gitkeep` placeholder, the part
  stages nothing and the rock is identical to the generic base rock.
- The image sets `DBT_PROJECT_DIR=/opt/dbt/project`, so `dbt build` & co. find
  the baked-in project without flags; `--project-dir` overrides it (e.g. when
  mounting a project at runtime into the generic rock).
- Project files are owned by the run user (`_daemon_`, uid 584792), like the
  driver cache.
- `project/` contents are gitignored — dbt projects often contain
  `profiles.yml` with credentials; `git add -f` only if you intentionally
  want to commit one.
- Runtime `dbt deps` cannot work in the chiselled rock (no git); vendor
  packages at build time instead (see `DIRECTION.md`).

## System tests

The smoke test (`scripts/smoke-test.sh`) auto-discovers driver-specific test
projects in `tests/fixtures/<driver>/`. When a variant image is built, the
smoke test copies the matching fixture into a container and runs `dbt debug` +
`dbt build` against it. See `tests/fixtures/README.md` for how to add tests
for new drivers.

## Licenses

- dbt OSS v2 is Apache-2.0, matching `license:` in rockcraft.yaml (also stamped
  as the OCI `org.opencontainers.image.licenses` annotation). The license text
  ships in the image at `/usr/share/doc/dbt/copyright`.
- ADBC drivers: Apache-2.0 (apache/arrow-adbc), except the DuckDB driver (MIT).
  Their sha256 hashes are recorded in `/var/lib/dbt/provenance`.
- Ubuntu slices: per-package copyright texts are kept under
  `/usr/share/doc/*/copyright`; the exact slice list is in
  `/var/lib/chisel/manifest.yaml`.
- CA certificates (`ca-certificates_data`): certificate data under mixed
  licenses; the `ca-certificates` package copyright file is kept.
