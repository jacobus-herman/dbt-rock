# AGENTS.md

## Documentation consistency

When changing code, update the affected documentation in the same commit:

| Code change | Docs to update |
|---|---|
| `rockcraft.yaml` (parts, env, base) | `README.md`, `CI_CD.md` |
| `scripts/build.sh` | `README.md`, `CI_CD.md` |
| `scripts/smoke-test.sh` | `README.md`, `DEVELOPING.md`, `tests/fixtures/README.md` |
| `scripts/new-project.sh` | `README.md` (Derived project rocks) |
| `.github/workflows/*.yml` | `CI_CD.md`, `DEVELOPING.md` |
| `examples/<name>/` | `README.md`, `examples/<name>/README.md` |
| `scripts/variants.txt` | `README.md`, `tests/fixtures/README.md` |
| `builder/Dockerfile` | `CI_CD.md` (Builder image section) |
| `version:` bump | Version examples in `README.md`, `CI_CD.md`, `DEVELOPING.md` |

## Non-obvious constraints

- **Matrix `arch` must be a dimension, not just an `include` key.** Putting
  `arch` only in `include` causes GitHub Actions to merge conflicting values
  and build only one arch per variant. The `include` block maps arch → runner
  label. (This bug shipped once — always verify both `build (<variant>, amd64)`
  and `build (<variant>, arm64)` jobs appear.)

- **Rockcraft skips empty directories** when staging. Writable runtime dirs
  (`/tmp`, `/var/log/dbt`, `/var/target`, `/home/dbt`) need `.gitkeep`
  placeholder files in `build.sh` to survive the build.

- **The rock has no shell** (`base: bare`). The smoke test uses
  `docker create` + `docker cp` + `docker start` instead of
  `docker run --entrypoint /bin/sh -c "..."`.

- **User-facing docs reference only release tags** (`v2.0.15-duckdb`) and
  `latest-<variant>`. `pr-<n>-*` images are internal CI artifacts — never
  mention them in generated Dockerfiles, READMEs, or example docs.

## Verification

- `bash -n scripts/*.sh && shellcheck scripts/*.sh` after changing scripts.
- `actionlint .github/workflows/*.yml` after changing workflows.
- CI is the final gate — several bugs were only reproducible there.
