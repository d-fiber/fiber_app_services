CREATE TABLE "todos" (
  "id" uuid DEFAULT scribe_uuidv7() PRIMARY KEY,
  "title" text NOT NULL CHECK (btrim(title) <> ''),
  "done" boolean NOT NULL DEFAULT false,
  "created_at" timestamptz NOT NULL DEFAULT now()
);
