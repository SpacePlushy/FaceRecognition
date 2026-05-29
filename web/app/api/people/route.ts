import { NextRequest, NextResponse } from "next/server";
import { getSql } from "@/lib/db";
import type { Person } from "@/lib/types";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

function secretOk(req: NextRequest): boolean {
  const required = process.env.ENROLL_SECRET;
  if (!required) return true;
  return req.headers.get("x-enroll-secret") === required;
}

function isEmbeddings(v: unknown): v is number[][] {
  return (
    Array.isArray(v) &&
    v.length > 0 &&
    v.every(
      (e) =>
        Array.isArray(e) &&
        e.length > 0 &&
        e.every((n) => typeof n === "number" && Number.isFinite(n)),
    )
  );
}

export async function GET() {
  const sql = getSql();
  const rows = await sql`SELECT id, name, embeddings FROM people ORDER BY created_at`;
  return NextResponse.json(rows as Person[]);
}

export async function POST(req: NextRequest) {
  if (!secretOk(req)) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid json" }, { status: 400 });
  }

  const b = body as { name?: unknown; embeddings?: unknown };
  const name = typeof b.name === "string" ? b.name.trim() : "";
  if (!name) return NextResponse.json({ error: "name required" }, { status: 400 });
  if (!isEmbeddings(b.embeddings)) {
    return NextResponse.json({ error: "invalid embeddings" }, { status: 400 });
  }
  const embeddings = b.embeddings;
  const sql = getSql();

  // Case-insensitive merge: append samples to an existing person if the name matches.
  const existing = (await sql`SELECT id, embeddings FROM people WHERE lower(name) = lower(${name}) LIMIT 1`) as {
    id: string;
    embeddings: number[][];
  }[];
  if (existing.length > 0) {
    const merged = [...(existing[0].embeddings as number[][]), ...embeddings];
    await sql`UPDATE people SET embeddings = ${JSON.stringify(merged)}::jsonb WHERE id = ${existing[0].id}`;
    return NextResponse.json({ id: existing[0].id, merged: true });
  }

  const inserted = (await sql`INSERT INTO people (name, embeddings) VALUES (${name}, ${JSON.stringify(embeddings)}::jsonb) RETURNING id`) as {
    id: string;
  }[];
  return NextResponse.json({ id: inserted[0].id, merged: false }, { status: 201 });
}
