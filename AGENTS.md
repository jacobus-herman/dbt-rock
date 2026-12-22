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

## Verification

- `bash -n scripts/*.sh && shellcheck scripts/*.sh` after changing scripts.
- `actionlint .github/workflows/*.yml` after changing workflows.
- CI (`.github/workflows/build.yml` on PRs) is the final gate.
