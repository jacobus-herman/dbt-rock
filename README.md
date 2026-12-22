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

## Derived project rocks

Build your own dbt project image on top of the base rock. Two approaches:

### Dockerfile (recommended)

The simplest path — a plain Dockerfile `FROM` the base rock:

```dockerfile
FROM ghcr.io/<owner>/dbt:v2.0.15-duckdb

COPY --chown=584792:584792 dbt_project.yml profiles.yml /opt/dbt/project/
COPY --chown=584792:584792 models/ /opt/dbt/project/models/
COPY --chown=584792:584792 seeds/ /opt/dbt/project/seeds/

ENTRYPOINT ["/usr/bin/dbt"]
CMD ["--version"]
```

```bash
docker build -t my-dbt-project .
docker run --rm my-dbt-project debug   # verify connection
docker run --rm my-dbt-project build   # run models + tests
```

**Key patterns:**

- **Base image:** `ghcr.io/<owner>/dbt:<dbt-version>-<variant>` — pick the
  variant matching your adapter (e.g. `duckdb`, `postgresql`, `snowflake`).
- **File ownership:** The rock runs as `_daemon_` (uid/gid 584792). All
  `COPY` instructions must use `--chown=584792:584792`.
- **Project location:** The base image sets `DBT_PROJECT_DIR=/opt/dbt/project`.
  Copy your project there and dbt finds it without flags.

### Scaffolding script

Generate a Dockerfile automatically from an existing dbt project:

```bash
scripts/new-project.sh ./my-dbt-project
# Detects adapter from profiles.yml, dbt version from rockcraft.yaml,
# and packages.yml for dbt deps. Generates Dockerfile in the project directory.

scripts/new-project.sh ./my-dbt-project --variant postgresql --dbt-version v2.0.15
# Override auto-detection with explicit flags.
```

### dbt deps (packages.yml)

The chiselled rock has **no git**, so `dbt deps` cannot run at runtime.
Packages must be vendored at build time using a multi-stage Dockerfile:

```dockerfile
# Stage 1: Vendor packages (full Ubuntu with git + dbt)
FROM ubuntu:26.04 AS deps
RUN apt-get update && apt-get install -y git python3 python3-pip
RUN pip3 install --break-system-packages dbt-duckdb
WORKDIR /build
COPY dbt_project.yml packages.yml profiles.yml ./
RUN dbt deps --project-dir /build --profiles-dir /build

# Stage 2: Final image
FROM ghcr.io/<owner>/dbt:v2.0.15-duckdb
COPY --chown=584792:584792 --from=deps /build/dbt_packages/ /opt/dbt/project/dbt_packages/
# ... other COPY lines ...
```

The scaffolding script generates this automatically when `packages.yml` is
detected. See `examples/duckdb-project/Dockerfile.with-deps` for a complete
example.

### Credentials

**Never bake `profiles.yml` with real credentials into the image.** Use
environment variable interpolation:

```yaml
# profiles.yml
outputs:
  prod:
    type: postgresql
    host: "{{ env_var('DBT_HOST') }}"
    password: "{{ env_var('DBT_PASSWORD') }}"
```

```bash
docker run --rm -e DBT_HOST=... -e DBT_PASSWORD=... my-image build
```

### Rockcraft re-build (alternative)

For fully rock-native builds, drop your project into this repo's `project/`
directory and run `rockcraft pack`. The `dbt-project` part copies it into
the rock at `/opt/dbt/project`. This approach is useful for contributing
project rocks back to this repo, but the Dockerfile approach is recommended
for independent consumer projects.

### Example

See `examples/duckdb-project/` for a complete working example with models,
seeds, tests, and both Dockerfile variants (simple + multi-stage for deps).

## System tests

The smoke test (`scripts/smoke-test.sh`) auto-discovers test projects for each
driver variant. It searches `tests/fixtures/<driver>/` first, then
`examples/<driver>-project/` — so a documented example can double as the CI
test. The project is copied into a container via `docker cp` and `dbt debug` +
`dbt build` are run against it. See `tests/fixtures/README.md` for how to add
tests for new drivers.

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
