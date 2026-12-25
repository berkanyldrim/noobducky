# Noob Ducky

Turn-based 1v1 chicken duel (the name is still from its duck days). Decisions: `docs/DESIGN.md` (source of truth, Turkish).
`docs/prototype/` is a throwaway web trial, a reference for looks only.

## Commands

- `cd server && go vet ./... && go test -race ./...`; set `ORDEK_TEST_DATABASE_URL` (PostgreSQL) or the `api` and `store` tests are skipped
- `godot --headless --path app --import`, then `godot --headless --path app -s tests/check.gd` (Godot 4.7)
- `godot --path app -s tools/bake.gd` rebuilds the models; it needs a display (`xvfb-run` will do)
- `python3 app/tools/assets.py` fetches the CC0 textures and props again; it needs numpy, pillow, bpy and polyhaven.com. Bake afterwards
- `python3 app/tools/sounds.py` rebuilds the sounds; it needs numpy, ffmpeg and bigsoundbank.com

## Rules

- Game rules live in `server/internal/duel`, with no I/O. `app/duel.gd` mirrors them for offline bot matches; change both.
- The server is authoritative; clients send intents only.
- Cosmetics are data (`config/cosmetics.json`) and never affect the rules. `app/cosmetics.json` is a copy; keep them equal.
- Every chicken model follows the sockets, materials and animation names in `docs/DESIGN.md`.
- Record every task in `CHANGELOG.md` under *Unreleased*, in the same commit.
