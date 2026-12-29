// join-group: join a group with an invite code (the code is made by a group admin).
//
//   POST  Authorization: Bearer <Firebase ID token>     { code: "ABCDEFGH23" }
//   -> { ok: true, groupId, groupName } or an error
//
// The app cannot add itself to a group (the Firestore rules forbid it). This function checks the
// code with admin access and adds the person. Secret: FIREBASE_SERVICE_ACCOUNT_JSON.
import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders, fail, json } from "../_shared/http.ts";
import { firestoreAddToArray, firestoreGet, verifyFirebaseIdToken } from "../_shared/firebase.ts";
import { checkAppCheck } from "../_shared/appcheck.ts";

const MAX_MEMBERS = 256;

const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

/** At most 20 join attempts per hour per person (stops code guessing). */
async function tooMany(uid: string): Promise<boolean> {
  const key = `join:${uid}`;
  const since = new Date(Date.now() - 3_600_000).toISOString();
  const { count } = await supabase
    .from("rate_events")
    .select("id", { count: "exact", head: true })
    .eq("key", key)
    .gte("created_at", since);
  if ((count ?? 0) >= 20) return true;
  await supabase.from("rate_events").insert({ key });
  return false;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const blocked = await checkAppCheck(req);
  if (blocked) return blocked;

  try {
    const header = req.headers.get("authorization") ?? "";
    const idToken = header.startsWith("Bearer ") ? header.slice(7) : "";
    if (!idToken) return fail("unauthorized", "Missing login.", 401);
    let uid: string;
    try {
      uid = await verifyFirebaseIdToken(idToken);
    } catch (_err) {
      return fail("unauthorized", "Login not accepted.", 401);
    }
    if (await tooMany(uid)) return fail("rate_limited", "Too many tries. Wait a while.", 429);

    const body = (await req.json()) as Record<string, unknown>;
    const code = String(body.code ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    if (code.length < 8 || code.length > 16) return fail("bad_code", "This code is not valid.", 400);

    const invite = await firestoreGet(`groupInvites/${code}`);
    if (!invite || invite.enabled !== true) {
      return fail("invalid_code", "This invite link does not work any more.", 404);
    }
    const groupId = String(invite.groupId ?? "");
    const group = groupId ? await firestoreGet(`groups/${groupId}`) : null;
    if (!group) return fail("not_found", "This group does not exist any more.", 404);

    const members = Array.isArray(group.members) ? group.members.map((m) => String(m)) : [];
    if (members.includes(uid)) return json({ ok: true, groupId, groupName: String(group.name ?? ""), already: true });
    if (members.length >= MAX_MEMBERS) return fail("group_full", "This group is full.", 409);

    await firestoreAddToArray(`groups/${groupId}`, "members", uid);
    return json({ ok: true, groupId, groupName: String(group.name ?? "") });
  } catch (err) {
    console.log("join-group error:", (err as Error).message);
    return fail("server_error", "Could not join the group. Try again.", 500);
  }
});
