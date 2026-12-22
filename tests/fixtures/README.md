# dbt system test fixtures

Each subdirectory here is a self-contained dbt project used to system-test the
rock images. The smoke test (`scripts/smoke-test.sh`) auto-discovers these:
when a variant image is built (e.g. `duckdb`), the smoke test checks for
`tests/fixtures/<variant>/` and, if present, copies it into a container via
`docker cp` and runs `dbt debug` + `dbt build` against it.

## Adding a test for a new driver

1. Create a directory named after the driver variant (must match a name in
   `scripts/variants.txt`):
   ```
   tests/fixtures/<driver>/
   ```

2. Add a minimal dbt project:
   - `dbt_project.yml` — project name, model paths, materialization config
   - `profiles.yml` — connection profile for that driver
   - `models/*.sql` — at least one model (include a `ref()` to test resolution)
   - `models/schema.yml` — optional, add tests (not_null, unique, etc.)
   - `seeds/*.csv` — optional, test data

3. The test runs automatically on the next PR build for that variant. No
   workflow changes needed.

## Guidelines

- **No credentials.** Profiles must not contain real warehouse credentials.
  Use local/embedded databases (duckdb, sqlite) or placeholder values.
- **Keep it small.** These projects are copied into CI containers on every
  build. A few models and seeds are enough.
- **Test the basics.** The goal is verifying the driver loads, connects, and
  can execute SQL — not testing dbt's own functionality.
- **Dual-driver variants.** The `duckdb` variant ships both `duckdb` and
  `duckdb_extended` drivers. A single `tests/fixtures/duckdb/` project covers
  both.

## Current fixtures

| Directory | Driver | What it tests |
|-----------|--------|---------------|
| `duckdb/` | duckdb (+ duckdb_extended) | Table materialization, ref() resolution, not_null/unique tests, seeds |
