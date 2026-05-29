// Idempotent migration: create the `people` table. Run after `vercel env pull`.
import { neon } from "@neondatabase/serverless";
import { readFileSync } from "node:fs";

if (!process.env.DATABASE_URL) {
  try {
    const env = readFileSync(new URL("../.env.local", import.meta.url), "utf8");
    const m = env.match(/^DATABASE_URL=(.*)$/m);
    if (m) process.env.DATABASE_URL = m[1].replace(/^["']|["']$/g, "");
  } catch {
    // no .env.local — fall through to the error below
  }
}

if (!process.env.DATABASE_URL) {
  console.error("DATABASE_URL not set. Run `vercel env pull .env.local` first.");
  process.exit(1);
}

const sql = neon(process.env.DATABASE_URL);
await sql`
  CREATE TABLE IF NOT EXISTS people (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL,
    embeddings  jsonb NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
  )
`;
const [{ count }] = await sql`SELECT count(*)::int AS count FROM people`;
console.log(`people table ready (${count} rows).`);
