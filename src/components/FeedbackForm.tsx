"use client";

import { useState } from "react";
import { StateShell } from "./StateShell";

const MESSAGES: Record<string, string> = {
  empty: "Write a line or two first.",
  invalid: "This link isn’t valid any more. Reply to the email instead.",
  error: "Something went wrong. Try again.",
};

export function FeedbackForm(props: { token: string; first: string; message: string; share: boolean; askUpdates: boolean }) {
  const [message, setMessage] = useState(props.message);
  const [share, setShare] = useState(props.share);
  const [updates, setUpdates] = useState(false);
  // Once they've said yes here, don't ask again on a second visit to the form.
  const [askUpdates, setAskUpdates] = useState(props.askUpdates);
  const [joined, setJoined] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [saved, setSaved] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (!message.trim()) return setError(MESSAGES.empty);
    setBusy(true);
    setError("");
    try {
      const r = await (
        await fetch("/api/feedback", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ token: props.token, message, share, updates: askUpdates && updates }),
        })
      ).json();
      if (r.result === "saved") {
        setSaved(true);
        if (askUpdates && updates) {
          setJoined(true);
          setAskUpdates(false);
        }
        window.scrollTo(0, 0);
      }
      else setError(MESSAGES[r.result] ?? MESSAGES.error);
    } catch {
      setError(MESSAGES.error);
    }
    setBusy(false);
  }

  if (saved) {
    return (
      <StateShell>
        <p className="eyebrow">Got it</p>
        <h1>
          Thank you,
          <br />
          {props.first || "friend"}.
        </h1>
        <p>We’ll read every word.</p>
        <p className="small muted">
          {share ? "You’re happy for us to share it with your first name." : "We’ll keep it to ourselves."}
        </p>
        {joined && <p>You’re on the list for future Emerge events, so there’s more news to come. Every email has a link to stop them.</p>}
        <button className="button outline" type="button" onClick={() => setSaved(false)}>
          Change what I wrote
        </button>
      </StateShell>
    );
  }

  return (
    <StateShell>
      <p className="eyebrow">Friday 27 November</p>
      <h1>
        How did
        <br />
        it feel?
      </h1>
      <p>{props.first ? `${props.first}, how did the night leave you feeling? A` : "How did the night leave you feeling? A"} line or two is plenty. We’d love to build on your thoughts.</p>
      <form className="rsvp-form feedback-form" noValidate onSubmit={submit}>
        <div className="error" role="alert" hidden={!error}>
          {error}
        </div>
        <div className="field">
          <label htmlFor="fb-message">How the night left you feeling</label>
          <textarea
            id="fb-message"
            name="message"
            rows={6}
            maxLength={2000}
            value={message}
            onChange={(e) => setMessage(e.target.value)}
          />
        </div>
        <label className="check">
          <input type="checkbox" name="share" checked={share} onChange={(e) => setShare(e.target.checked)} />
          <span>Happy for Emerge to share this with my first name.</span>
        </label>
        {askUpdates && (
          <label className="check">
            <input type="checkbox" name="updates" checked={updates} onChange={(e) => setUpdates(e.target.checked)} />
            <span>Tell me about future Emerge events. You can stop at any time.</span>
          </label>
        )}
        <button className="button" type="submit" disabled={busy}>
          {busy ? "Sending" : "Send it"} <span aria-hidden="true">↗︎</span>
        </button>
      </form>
    </StateShell>
  );
}
