-- Tags and the many-to-many join table with a composite primary key.
CREATE TABLE tags (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL UNIQUE
);
--> statement-breakpoint
CREATE TABLE post_tags (
  post_id INTEGER NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (post_id, tag_id)
) WITHOUT ROWID;
--> statement-breakpoint
CREATE VIEW published_posts AS
  SELECT id, author_id, title, published_at FROM posts WHERE published_at IS NOT NULL;
