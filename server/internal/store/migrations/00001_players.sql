-- +goose Up
CREATE TABLE players (
    id            text PRIMARY KEY,
    username      text NOT NULL, -- the duck's name, seen by rivals
    username_key  text NOT NULL CONSTRAINT username_taken UNIQUE, -- without case and Turkish marks
    name          text NOT NULL, -- of the profile
    email         text CONSTRAINT email_taken UNIQUE, -- always proven; none if Apple or Google gave none
    password_hash text, -- none for an account made with Apple or Google
    loadout       jsonb NOT NULL DEFAULT '{}',
    league        smallint NOT NULL DEFAULT 0 CHECK (league >= 0),
    points        integer NOT NULL DEFAULT 0 CHECK (points >= 0),
    played        integer NOT NULL DEFAULT 0,
    won           integer NOT NULL DEFAULT 0,
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX players_ladder ON players (league, points, won);

-- Google and Apple accounts.
CREATE TABLE identities (
    provider  text NOT NULL,
    subject   text NOT NULL,
    player_id text NOT NULL REFERENCES players ON DELETE CASCADE,
    CONSTRAINT identity_taken PRIMARY KEY (provider, subject)
);

CREATE TABLE sessions (
    token_hash bytea PRIMARY KEY,
    player_id  text NOT NULL REFERENCES players ON DELETE CASCADE,
    used_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sessions_player ON sessions (player_id);

-- Codes sent by e-mail, for addresses with and without an account alike.
CREATE TABLE email_codes (
    email      text NOT NULL,
    purpose    text NOT NULL,
    code_hash  bytea NOT NULL,
    sent_at    timestamptz NOT NULL DEFAULT now(),
    tries      integer NOT NULL DEFAULT 0,
    sends      integer NOT NULL DEFAULT 1,
    first_sent timestamptz NOT NULL DEFAULT now(), -- of the day's sends
    PRIMARY KEY (email, purpose)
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
DROP TABLE email_codes;
DROP TABLE sessions;
DROP TABLE identities;
DROP TABLE players;
