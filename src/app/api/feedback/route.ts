import { rpc } from "@/lib/db";
import { bool, json, readJson, str } from "@/lib/request";

// Saves (or changes) one guest's answer to "how did the night leave you feeling".
export async function POST(req: Request) {
  const body = await readJson(req);
  const token = str(body.token, 100);
  const message = str(body.message, 2000);
  const share = bool(body.share);
  const updates = bool(body.updates);
  // Local preview without Supabase: the sample link saves nowhere.
  if (process.env.NODE_ENV !== "production" && !process.env.SUPABASE_SERVICE_ROLE_KEY) {
    return json({ result: token === "sample" ? (message ? "saved" : "empty") : "invalid" });
  }
  const r = await rpc("emerge_save_feedback", { p_token: token, p_message: message, p_share: share, p_updates: updates });
  return json({ result: r.result });
}
