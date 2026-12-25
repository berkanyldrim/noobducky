# Noob Ducky

Turn-based 1v1 duck duel. Decisions: `docs/DESIGN.md` (source of truth, Turkish).
`docs/prototype/` is a throwaway web trial, a reference for looks only.

## Commands

- `cd server && go vet ./... && go test -race ./...`

## Rules

- Game rules live in `server/internal/duel`, with no I/O.
- The server is authoritative; clients send intents only.
- Cosmetics are data (`config/cosmetics.json`) and never affect the rules.
- Every duck model follows the sockets, materials and animation names in `docs/DESIGN.md`.
- Record every task in `CHANGELOG.md` under *Unreleased*, in the same commit.
