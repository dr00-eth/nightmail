-- A child can start with its own opt-in topic. Never adopt an old topic or move a profile
-- between senders. Queued mail and existing unsubscribe links keep their original meaning.
-- No backfill. Existing senders keep the workspace's marketing policy.
SET LOCAL lock_timeout='2s';
CREATE TABLE sender_marketing (
  workspace_id text NOT NULL,
  sender_id text NOT NULL REFERENCES senders(id) ON DELETE CASCADE,
  topic_id text NOT NULL REFERENCES audience_topics(id),
  postal_address text NOT NULL CHECK (char_length(postal_address) BETWEEN 1 AND 300),
  PRIMARY KEY (workspace_id, sender_id),
  UNIQUE (workspace_id, topic_id)
);

-- The public preference page and its Save action use the same visibility rule in both
-- runtimes. A link for one sender only manages its own topic. Other links never list it.
CREATE FUNCTION preference_topic_visible(ws text, linked text, candidate text)
RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT candidate IS NOT DISTINCT FROM linked OR NOT EXISTS (
    SELECT 1 FROM sender_marketing WHERE workspace_id = ws AND topic_id IN (linked, candidate)
  )
$$;
