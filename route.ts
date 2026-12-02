import { NextResponse } from "next/server";
export async function GET() {
  return NextResponse.json({ ok: true, service: "neon-rental-api", time: new Date().toISOString() });
}
