import { neon } from "@neondatabase/serverless";

// HTTP tagged-template driver — stateless per query, no pool to manage.
// Ideal for serverless functions (avoids connection exhaustion).
//
// Lazy: neon() throws if DATABASE_URL is missing, and route modules are imported
// at build time. Defer construction to request time so the build stays hermetic.
let _sql: ReturnType<typeof neon> | null = null;

export function getSql(): ReturnType<typeof neon> {
  if (!_sql) _sql = neon(process.env.DATABASE_URL!);
  return _sql;
}
