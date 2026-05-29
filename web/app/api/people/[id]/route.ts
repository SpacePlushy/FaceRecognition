import { NextRequest, NextResponse } from "next/server";
import { getSql } from "@/lib/db";

export const runtime = "nodejs";

function secretOk(req: NextRequest): boolean {
  const required = process.env.ENROLL_SECRET;
  if (!required) return true;
  return req.headers.get("x-enroll-secret") === required;
}

export async function DELETE(req: NextRequest, ctx: { params: Promise<{ id: string }> }) {
  if (!secretOk(req)) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { id } = await ctx.params;
  const sql = getSql();
  await sql`DELETE FROM people WHERE id = ${id}`;
  return NextResponse.json({ ok: true });
}
