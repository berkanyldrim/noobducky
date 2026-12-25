-- +goose Up
ALTER TABLE players
    ADD COLUMN crumbs integer NOT NULL DEFAULT 0 CHECK (crumbs >= 0), -- earned by playing
    ADD COLUMN pearls integer NOT NULL DEFAULT 0 CHECK (pearls >= 0); -- sold for real money

-- Every change of a balance. The balances above are the sums of these.
CREATE TABLE wallet_entries (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    player_id  text NOT NULL REFERENCES players ON DELETE CASCADE,
    currency   text NOT NULL CHECK (currency IN ('crumbs', 'pearls')),
    amount     integer NOT NULL,
    reason     text NOT NULL, -- match, buy
    source     text NOT NULL, -- which match or item, so that nothing counts twice
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (player_id, reason, source)
);
CREATE INDEX wallet_entries_recent ON wallet_entries (player_id, created_at);

-- +goose Down
DROP TABLE wallet_entries;
ALTER TABLE players DROP COLUMN crumbs, DROP COLUMN pearls;
