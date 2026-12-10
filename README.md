# Atonement

Atonement is a Rojo-managed Roblox Luau melee combat game featuring energy blade dueling forms, Force powers, client-side prediction with server-authoritative validation, NPC AI, and session-locked DataStore persistence.

See [`docs/GAME_OVERVIEW.md`](docs/GAME_OVERVIEW.md) for a detailed walkthrough of the architecture and modules.

## Local Verification (Linux Desktop)

Run the offline verification suite:

```bash
./scripts/test.sh
```

If `lune` or `luau` is installed on `PATH`, `./scripts/test.sh` (via `tests/verify_repo.py`) automatically executes `tests/run_tests.luau` using the Roblox API shim in `tests/roblox_mock.luau`.
