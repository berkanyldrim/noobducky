-- +goose Up
CREATE TABLE players (
    id         text PRIMARY KEY,
    name       text NOT NULL,
    loadout    jsonb NOT NULL DEFAULT '{}',
    league     smallint NOT NULL DEFAULT 0 CHECK (league >= 0),
    points     integer NOT NULL DEFAULT 0 CHECK (points >= 0),
    played     integer NOT NULL DEFAULT 0,
    won        integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- What a player got beyond the starter items.
CREATE TABLE player_items (
    player_id   text NOT NULL REFERENCES players ON DELETE CASCADE,
    slot        text NOT NULL,
    item_id     text NOT NULL,
    acquired_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (player_id, slot, item_id)
);

-- +goose Down
DROP TABLE player_items;
DROP TABLE players;
