# dbt system test fixtures

Test projects used by the smoke test (`scripts/smoke-test.sh`) to validate
that rock images can execute real dbt projects end-to-end.

## How discovery works

For each driver variant being tested, the smoke test searches for a project in:

1. **`tests/fixtures/<driver>/`** — minimal CI test fixture (this directory)
2. **`examples/<driver>-project/`** — documentation example

The first match wins. Fixtures in `tests/fixtures/` take priority over
examples, so a minimal fixture can provide CI coverage while a richer
example serves as documentation.

## Fixtures vs examples

| | `tests/fixtures/<driver>/` | `examples/<driver>-project/` |
|---|---|---|
| **Purpose** | CI smoke test coverage | Consumer documentation |
| **packages.yml** | Never (rock has no git for `dbt deps`) | OK (demonstrates multi-stage Dockerfile) |
| **Dockerfile** | No | Yes |
| **README.md** | No | Yes |
| **Content** | Minimal: models, seeds, tests | Full: models, seeds, tests, deps, docs |

The smoke test skips any project with `packages.yml` — the rock has no git,
so `dbt deps` cannot run in the test container. The dbt deps vendoring path
is demonstrated by examples (multi-stage Dockerfile), not exercised by CI.

## Adding a test for a new driver

Create `tests/fixtures/<driver>/` with:

- `dbt_project.yml` — project name, model paths, materialization config
- `profiles.yml` — connection profile (no credentials!)
- `models/*.sql` — at least one model (include a `ref()` to test resolution)
- `models/schema.yml` — optional, add tests (not_null, unique, etc.)
- `seeds/*.csv` — optional, test data

The directory name must match a variant in `scripts/variants.txt`.
Do **not** add `packages.yml` — the smoke test cannot run `dbt deps`.

## Guidelines

- **No credentials.** Profiles must not contain real warehouse credentials.
  Use local/embedded databases (duckdb, sqlite) or placeholder values.
- **Keep it small.** These projects are copied into CI containers on every
  build. A few models and seeds are enough.
- **Test the basics.** The goal is verifying the driver loads, connects, and
  can execute SQL — not testing dbt's own functionality.
- **No packages.yml.** The rock has no git; `dbt deps` can't run in the
  smoke test container.
- **Dual-driver variants.** The `duckdb` variant ships both `duckdb` and
  `duckdb_extended` drivers. A single fixture covers both.

## Current fixtures

| Location | Driver | What it tests |
|----------|--------|---------------|
| `tests/fixtures/duckdb/` | duckdb (+ duckdb_extended) | SQL execution, ref() resolution, not_null test |

## Current examples (documentation, not CI-tested)

| Location | Driver | What it demonstrates |
|----------|--------|---------------------|
| `examples/duckdb-project/` | duckdb | Multi-stage Dockerfile, dbt-utils vendoring, `generate_surrogate_key` macro, credentials pattern |
