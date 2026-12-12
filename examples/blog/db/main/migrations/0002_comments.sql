-- Comments. user_id intentionally has no FOREIGN KEY (accounts may be deleted
-- while their comments are kept); the relation is declared in relations.yml.
CREATE TABLE comments (
  id INTEGER PRIMARY KEY,
  post_id INTEGER NOT NULL,
  user_id TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at INTEGER NOT NULL DEFAULT (unixepoch()),
  FOREIGN KEY (post_id) REFERENCES posts
);
--> statement-breakpoint
CREATE INDEX comments_post_id_created_at_idx ON comments (post_id, created_at);
