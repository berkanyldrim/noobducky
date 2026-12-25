-- +goose Up
ALTER TABLE players ADD COLUMN muted boolean NOT NULL DEFAULT false; -- may not chat, set by hand after a report

CREATE TABLE blocks (
    player_id  text NOT NULL REFERENCES players ON DELETE CASCADE,
    blocked_id text NOT NULL REFERENCES players ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (player_id, blocked_id)
);
CREATE INDEX blocks_blocked ON blocks (blocked_id);

-- The only place where a chat outlives its match.
CREATE TABLE reports (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reporter_id text NOT NULL REFERENCES players ON DELETE CASCADE,
    reported_id text NOT NULL REFERENCES players ON DELETE CASCADE,
    talk        jsonb NOT NULL, -- [{"by": username, "text": …}], as the players saw it
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX reports_reporter ON reports (reporter_id);
CREATE INDEX reports_reported ON reports (reported_id);

-- +goose Down
DROP TABLE reports;
DROP TABLE blocks;
ALTER TABLE players DROP COLUMN muted;
