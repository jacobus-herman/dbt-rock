# AGENTS.md

## Documentation consistency

When changing code, update the affected documentation in the same commit:

| Code change | Docs to update |
|---|---|
| `rockcraft.yaml` (parts, env, base) | `README.md` (Building, Image variants), `CI_CD.md` |
| `scripts/build.sh` | `README.md`, `CI_CD.md` (Guardrails, Accepted risks) |
| `scripts/smoke-test.sh` | `README.md` (System tests), `DEVELOPING.md`, `tests/fixtures/README.md` |
| `.github/workflows/*.yml` | `CI_CD.md`, `DEVELOPING.md` |
| `scripts/variants.txt` | `README.md` (Image variants), `tests/fixtures/README.md` |
| `builder/Dockerfile` | `CI_CD.md` (Builder image section) |
| `version:` bump in rockcraft.yaml | Version examples in `README.md`, `CI_CD.md`, `DEVELOPING.md` |
| New `tests/fixtures/<driver>/` | `tests/fixtures/README.md` (Current fixtures table) |
| Writable directories in `build.sh` | `README.md`, `CI_CD.md` (Guardrails) |

### Standing rules

- Never reference `SMOKE_PROJECT_SRC` — that mechanism was removed. System
  tests use `tests/fixtures/<driver>/` auto-discovery via `docker cp` +
  `docker start` (no shell in the rock).
- ADBC drivers are **not pinned** — they are downloaded fresh at build time
  via `dbt system install-drivers`. Never write "driver versions stay pinned"
  in docs. Driver SHA256s are recorded in `/var/lib/dbt/provenance`.
- Runner labels are `ubuntu-26.04` (amd64) and `ubuntu-26.04-arm` (arm64),
  not `ubuntu-latest`. Custom labels are allowlisted in
  `.github/actionlint.yaml`.
- The nightly build has a base-digest short-circuit **and** a forced full
  rebuild every Monday (to pick up ADBC driver updates within a week).
  Document both when describing nightly behavior.
- Writable runtime directories (`/tmp`, `/var/log/dbt`, `/var/target`,
  `/home/dbt`) are pre-created in `build.sh` with `.gitkeep` placeholders
  (rockcraft skips empty directories). The smoke test verifies their
  existence and ownership.
- `DIRECTION.md` is an untracked early-stage blueprint — do not reference it
  from tracked docs.
- Analytics is disabled via `DBT_SEND_ANONYMOUS_USAGE_STATS=false` — do not
  document `.user.yml` or `~/.dbt/` as writable paths.

## Verification

- Run `bash -n scripts/*.sh && shellcheck scripts/*.sh` after changing scripts.
- Run `actionlint .github/workflows/*.yml` after changing workflows.
- CI (`.github/workflows/build.yml` on PRs) is the final gate — several bugs
  were only reproducible in CI.
