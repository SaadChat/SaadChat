// agora-token: makes Agora RTC tokens for calls (the production path; no temp tokens).
//
//   GET ?channel=<chatId or groupId>      Authorization: Bearer <Firebase ID token>
//   -> { token, uid, expiresIn }
//
// The UID is decided HERE (a stable unique number per user), put inside the token,
// and sent back, so the UID used by the app in joinChannel() always matches the
// token. Every person in a group call gets a different UID.
//
// Secrets: AGORA_APP_ID, AGORA_APP_CERTIFICATE (server only, NEVER in the app),
//          FIREBASE_SERVICE_ACCOUNT_JSON.
import * as agora from "npm:agora-token@2.0.5";
import { corsHeaders, fail, json } from "../_shared/http.ts";
import { agoraUidFor } from "../_shared/agora.ts";
import { firestoreGet, verifyFirebaseIdToken } from "../_shared/firebase.ts";
import { checkAppCheck } from "../_shared/appcheck.ts";

// deno-lint-ignore no-explicit-any
const builderModule = agora as any;
const RtcTokenBuilder = builderModule.RtcTokenBuilder ?? builderModule.default?.RtcTokenBuilder;
const RtcRole = builderModule.RtcRole ?? builderModule.default?.RtcRole;

const APP_ID = Deno.env.get("AGORA_APP_ID") ?? "";
const APP_CERTIFICATE = Deno.env.get("AGORA_APP_CERTIFICATE") ?? "";
const LIFETIME_SECONDS = 3600; // 1 hour. The app renews it during long calls.

function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.map((v) => String(v)) : [];
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "GET") return fail("method", "Use GET.", 405);

  const blocked = await checkAppCheck(req);
  if (blocked) return blocked;

  try {
    if (!APP_ID || !APP_CERTIFICATE) {
      return fail("server_error", "AGORA_APP_ID / AGORA_APP_CERTIFICATE are not set on the server.", 500);
    }
    if (!RtcTokenBuilder || !RtcRole) {
      return fail("server_error", "The Agora token library could not be loaded.", 500);
    }

    // 1) Only logged-in SaadChat users.
    const header = req.headers.get("authorization") ?? "";
    const idToken = header.startsWith("Bearer ") ? header.slice(7) : "";
    if (!idToken) return fail("unauthorized", "Missing login.", 401);
    let uid: string;
    try {
      uid = await verifyFirebaseIdToken(idToken);
    } catch (_err) {
      return fail("unauthorized", "Login not accepted.", 401);
    }

    // 2) Only people who belong to this chat or group (the channel name IS the chat / group id).
    const channel = new URL(req.url).searchParams.get("channel") ?? "";
    if (!channel || channel.length > 200) return fail("bad_request", "Missing channel.");
    const chat = await firestoreGet(`chats/${channel}`);
    const group = chat ? null : await firestoreGet(`groups/${channel}`);
    const members = chat ? strings(chat.participants) : group ? strings(group.members) : [];
    if (!members.includes(uid)) return fail("forbidden", "You are not in this chat or group.", 403);

    // 3) The token, made for exactly this channel and this UID.
    const agoraUid = agoraUidFor(uid);
    const token = RtcTokenBuilder.buildTokenWithUid(
      APP_ID,
      APP_CERTIFICATE,
      channel,
      agoraUid,
      RtcRole.PUBLISHER,
      LIFETIME_SECONDS,
      LIFETIME_SECONDS,
    );
    return json({ token, uid: agoraUid, expiresIn: LIFETIME_SECONDS });
  } catch (err) {
    console.log("agora-token error:", (err as Error).message);
    return fail("server_error", "Token server problem.", 500);
  }
});
