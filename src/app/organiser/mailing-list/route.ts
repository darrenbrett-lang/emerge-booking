import { requireOrganiser } from "@/lib/auth";
import { db } from "@/lib/db";

const cell = (v: unknown) => {
  const s = v == null ? "" : String(v);
  const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
  return `"${safe.replace(/"/g, '""')}"`;
};

// The Emerge mailing list (Darren, 30 Nov 2026): everyone subscribed now.
export async function GET() {
  await requireOrganiser();
  const { data, error } = await db()
    .from("mailing_list")
    .select("name, email, source, first_event_id, consent_at")
    .is("unsubscribed_at", null)
    .order("consent_at");
  if (error) throw new Error(error.message);
  const head = ["Name", "Email", "How they joined", "First event", "Joined"];
  const lines = [
    head,
    ...(data ?? []).map((r) => [r.name, r.email, r.source === "added" ? "Added by hand" : "Opted in when booking", r.first_event_id, String(r.consent_at).slice(0, 10)]),
  ];
  const csv = lines.map((l) => l.map(cell).join(",")).join("\r\n");
  return new Response("﻿" + csv, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="emerge-mailing-list-${new Date().toISOString().slice(0, 10)}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
