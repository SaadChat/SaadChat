// send-push: real push notifications WITHOUT the Firebase Blaze plan.
// The app calls this right after it writes a message / starts a call:
//
//   POST  Authorization: Bearer <Firebase ID token of the sender>
//   { type: "message", chatId, isGroup, preview }
//   { type: "call",     callId }                 (ring the other phones)
//   { type: "call_end", callId }                 (stop the ringing)
//
// The function checks the sender really belongs to the chat / is the caller,
// reads the other people's push tokens (Firestore, admin access) and sends a
// data-only push through FCM HTTP v1. The app decides how to show it.
//
// Secret: FIREBASE_SERVICE_ACCOUNT_JSON (Supabase secrets ONLY).
import { createClient } from "npm:@supabase/supabase-js@2";
import { corsHeaders, fail, json } from "../_shared/http.ts";
import { firestoreExists, firestoreGet, sendFcmData, verifyFirebaseIdToken } from "../_shared/firebase.ts";
import { checkAppCheck } from "../_shared/appcheck.ts";

const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.map((v) => String(v)) : [];
}

/** Push tokens of `uids`, without the people who blocked `senderId`. */
async function tokensOf(uids: string[], senderId: string): Promise<string[]> {
  const tokens: string[] = [];
  for (const uid of uids) {
    try {
      if (await firestoreExists(`users/${uid}/blocked/${senderId}`)) continue;
    } catch (_err) { /* if the check fails, send anyway */ }
    const user = await firestoreGet(`users/${uid}`);
    const token = user ? String(user.fcmToken ?? "") : "";
    if (token) tokens.push(token);
  }
  return tokens;
}

/** At most 60 pushes per minute per sender (stops abuse). */
async function tooMany(uid: string): Promise<boolean> {
  const key = `push:${uid}`;
  const since = new Date(Date.now() - 60_000).toISOString();
  const { count } = await supabase
    .from("rate_events")
    .select("id", { count: "exact", head: true })
    .eq("key", key)
    .gte("created_at", since);
  if ((count ?? 0) >= 60) return true;
  await supabase.from("rate_events").insert({ key });
  return false;
}

async function handleMessage(uid: string, body: Record<string, unknown>): Promise<Response> {
  const chatId = String(body.chatId ?? "");
  const isGroup = body.isGroup === true;
  const preview = String(body.preview ?? "").slice(0, 200);
  if (!chatId) return fail("bad_request", "Missing chatId.");

  const chat = await firestoreGet(`${isGroup ? "groups" : "chats"}/${chatId}`);
  if (!chat) return fail("not_found", "Chat not found.", 404);
  const members = strings(isGroup ? chat.members : chat.participants);
  if (!members.includes(uid)) return fail("forbidden", "You are not in this chat.", 403);

  const sender = await firestoreGet(`users/${uid}`);
  const senderName = sender ? String(sender.name ?? "New message") : "New message";
  const title = isGroup ? String(chat.name ?? "New group message") : senderName;
  const text = isGroup ? `${senderName}: ${preview}` : preview;

  const tokens = await tokensOf(members.filter((m) => m !== uid), uid);
  await Promise.all(
    tokens.map((token) =>
      sendFcmData(token, { type: "message", chatId, isGroup: String(isGroup), title, body: text })
    ),
  );
  return json({ ok: true, sent: tokens.length });
}

async function handleCall(uid: string, body: Record<string, unknown>): Promise<Response> {
  const callId = String(body.callId ?? "");
  if (!callId) return fail("bad_request", "Missing callId.");

  const call = await firestoreGet(`calls/${callId}`);
  if (!call) return fail("not_found", "Call not found.", 404);
  if (String(call.callerId) !== uid) return fail("forbidden", "Only the caller can ring.", 403);
  if (String(call.status) !== "ringing") return json({ ok: true, sent: 0 });

  const isGroup = call.isGroup === true;
  const title = isGroup && call.groupName ? String(call.groupName) : String(call.callerName ?? "Incoming call");
  const isVideo = call.isVideo === true;
  const tokens = await tokensOf(strings(call.receiverIds), uid);
  await Promise.all(
    tokens.map((token) =>
      sendFcmData(
        token,
        {
          type: "call",
          callId,
          title,
          body: isVideo ? "Incoming video call" : "Incoming voice call",
          isVideo: String(isVideo),
          isGroup: String(isGroup),
        },
        45,
      )
    ),
  );
  return json({ ok: true, sent: tokens.length });
}

/** The caller hung up before an answer: tell the other phones to stop ringing. */
async function handleCallEnd(uid: string, body: Record<string, unknown>): Promise<Response> {
  const callId = String(body.callId ?? "");
  if (!callId) return fail("bad_request", "Missing callId.");

  const call = await firestoreGet(`calls/${callId}`);
  if (!call) return fail("not_found", "Call not found.", 404);
  if (String(call.callerId) !== uid) return fail("forbidden", "Only the caller can stop the ring.", 403);

  const tokens = await tokensOf(strings(call.receiverIds), uid);
  await Promise.all(tokens.map((token) => sendFcmData(token, { type: "call_cancel", callId }, 30)));
  return json({ ok: true, sent: tokens.length });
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
    if (await tooMany(uid)) return fail("rate_limited", "Too many requests.", 429);

    const body = (await req.json()) as Record<string, unknown>;
    if (body.type === "message") return await handleMessage(uid, body);
    if (body.type === "call") return await handleCall(uid, body);
    if (body.type === "call_end") return await handleCallEnd(uid, body);
    return fail("bad_request", "Unknown type.");
  } catch (err) {
    console.log("send-push error:", (err as Error).message);
    return fail("server_error", "Push server problem.", 500);
  }
});
