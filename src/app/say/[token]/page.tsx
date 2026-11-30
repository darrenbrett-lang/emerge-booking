import { connection } from "next/server";
import { FeedbackForm } from "@/components/FeedbackForm";
import { StateShell } from "@/components/StateShell";
import { db } from "@/lib/db";
import { firstName } from "@/lib/event";

export const metadata = { title: "Emerge · How did it feel?", robots: { index: false, follow: false } };

// Each guest's own link from the thank-you email (Darren, 30 Nov 2026). Open
// after the night, unlike the booking pages, which show the holding page.
export default async function SayPage({ params }: { params: Promise<{ token: string }> }) {
  await connection();
  const { token } = await params;

  let found: { first: string; message: string; share: boolean; askUpdates: boolean } | null = null;
  if (process.env.NODE_ENV !== "production" && !process.env.SUPABASE_SERVICE_ROLE_KEY) {
    if (token === "sample") found = { first: "Sue", message: "", share: false, askUpdates: true };
  } else {
    const { data: b } = await db()
      .from("bookings")
      .select("id, guest:guests(name, anonymised_at, marketing_consent)")
      .eq("feedback_token", token)
      .eq("status", "confirmed")
      .maybeSingle();
    const guest = b?.guest as unknown as { name: string; anonymised_at: string | null; marketing_consent: boolean } | null;
    if (b && guest && !guest.anonymised_at) {
      const { data: f } = await db().from("feedback").select("message, share_ok").eq("booking_id", b.id).maybeSingle();
      found = {
        first: firstName(guest.name),
        message: f?.message ?? "",
        share: f?.share_ok ?? false,
        // Only ask people who haven't already said yes to future events.
        askUpdates: !guest.marketing_consent,
      };
    }
  }

  if (!found) {
    return (
      <StateShell>
        <p className="eyebrow">Emerge</p>
        <h1>
          This link
          <br />
          isn’t working.
        </h1>
        <p>Reply to the email it came in and tell us there instead. We read every one.</p>
      </StateShell>
    );
  }

  return <FeedbackForm token={token} first={found.first} message={found.message} share={found.share} askUpdates={found.askUpdates} />;
}
