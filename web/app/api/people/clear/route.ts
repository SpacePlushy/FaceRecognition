import { NextRequest, NextResponse } from "next/server";
import { getSql } from "@/lib/db";

export const runtime = "nodejs";

export async function DELETE(req: NextRequest) {
  const required = process.env.ENROLL_SECRET;
  if (required && req.headers.get("x-enroll-secret") !== required) {
    return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  }
  const sql = getSql();
  await sql`DELETE FROM people`;
  return NextResponse.json({ ok: true });
}
