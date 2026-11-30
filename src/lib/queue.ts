import "server-only";
import { Resend } from "resend";
import { db, rpc } from "./db";
import { env } from "./env";
import { EMAIL_CATEGORY, renderEmail, type EmailKind } from "./emails";
import { placeNumber } from "./place";

type Row = {
  id: string;
  kind: string;
  to_email: string;
  guest_id: string | null;
  payload: Record<string, unknown>;
  attempts: number;
};

let resend: Resend | null = null;
const client = () => (resend ??= new Resend(env.resendKey()));
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// Sends whatever is due. Every send is logged; a failure is retried with
// backoff by the database (1, 5, 15, 60, 240 minutes), and after six
// attempts it shows in the organiser view with a resend button.
export async function flushEmails(limit = 20) {
  const { data, error } = await db().rpc("emerge_claim_emails", { p_limit: limit });
  if (error) throw new Error(error.message);
  const rows = (data ?? []) as Row[];
  let sent = 0;
  for (const row of rows) {
    try {
      // Every marketing email carries a way out (Darren, 30 Nov 2026), whether
      // or not the person opted in. A transactional email shows one only to
      // people who opted in, as before.
      const marketing = EMAIL_CATEGORY[row.kind as EmailKind] === "marketing";
      let unsubscribeUrl: string | null = null;
      if (row.guest_id) {
        const { data: g } = await db()
          .from("guests")
          .select("marketing_consent,unsubscribe_token")
          .eq("id", row.guest_id)
          .maybeSingle();
        if (g && (g.marketing_consent || marketing)) unsubscribeUrl = `${env.siteUrl()}/unsubscribe/${g.unsubscribe_token}`;
      }
      // People on the mailing list who never booked use the list's own link.
      if (!unsubscribeUrl && marketing) {
        const { data: m } = await db()
          .from("mailing_list")
          .select("unsubscribe_token")
          .eq("email", row.to_email.toLowerCase())
          .is("unsubscribed_at", null)
          .maybeSingle();
        if (m) unsubscribeUrl = `${env.siteUrl()}/unsubscribe/${m.unsubscribe_token}`;
      }
      let payload = row.payload;
      if (row.kind === "confirmation" && typeof payload.reference === "string") {
        const place = await placeNumber({ reference: payload.reference }).catch(() => null);
        if (place) payload = { ...payload, place };
      }
      const email = renderEmail(row.kind, payload, { site: env.siteUrl(), unsubscribeUrl });
      const headers: Record<string, string> = {};
      // The plain version stays as personal as it can: no List-Unsubscribe header.
      if (unsubscribeUrl && row.kind !== "tonight_plain") {
        headers["List-Unsubscribe"] = `<${unsubscribeUrl}>`;
      }
      const res = await client().emails.send(
        {
          // The day-of welcome and the thank-you come from Susi (Darren, 27 and 30 Nov 2026).
          from: row.kind.startsWith("tonight") || row.kind === "thanks" ? env.emailFrom().replace(/^[^<]*</, "Susi at Emerge <") : env.emailFrom(),
          to: row.to_email,
          replyTo: env.emailReplyTo(),
          subject: email.subject,
          ...(email.html ? { html: email.html } : {}),
          text: email.text,
          headers,
          tags: [{ name: "kind", value: row.kind }],
        },
        { idempotencyKey: `${row.id}-${row.attempts}` },
      );
      if (res.error) throw new Error(`${res.error.name}: ${res.error.message}`);
      await rpc("emerge_email_sent", { p_id: row.id, p_provider_id: res.data?.id ?? null });
      sent++;
    } catch (err) {
      await rpc("emerge_email_failed", { p_id: row.id, p_error: err instanceof Error ? err.message : String(err) });
    }
    await sleep(250); // stay inside Resend's per-second limit
  }
  return { claimed: rows.length, sent };
}
