// email-otp: passwordless login for SaadChat (NO password, NO magic link).
//
//   POST { action: "request", email, deviceId }          -> sends a 6-digit code by email
//   POST { action: "verify",  email, code, deviceId }    -> checks the code, answers { customToken, email }
//   POST { action: "google",  idToken, deviceId }        -> Google Sign-In, answers { customToken, email }
//
// The app signs in to Firebase with `customToken` (signInWithCustomToken).
// Security: only Gmail (dots and +tags removed first), per-IP / per-device / per-email
// rate limits, codes expire after 10 minutes, 5 wrong tries kill the code,
// codes are stored only as a hash.
//
// Secrets (Supabase > Edge Functions > Secrets, or `supabase secrets set`):
//   FIREBASE_SERVICE_ACCOUNT_JSON, RESEND_API_KEY, RESEND_FROM, OTP_PEPPER, GOOGLE_WEB_CLIENT_ID
import { createClient } from "npm:@supabase/supabase-js@2";
import { clientIp, corsHeaders, fail, json } from "../_shared/http.ts";
import { normalizeGmail } from "../_shared/gmail.ts";
import {
  createCustomToken,
  firestoreCreate,
  firestoreGet,
  firestorePatch,
  sendFcmData,
  verifyFirebaseIdToken,
} from "../_shared/firebase.ts";
import { checkAppCheck } from "../_shared/appcheck.ts";

const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});

const PEPPER = Deno.env.get("OTP_PEPPER") ?? "";
const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY") ?? "";
const RESEND_FROM = Deno.env.get("RESEND_FROM") ?? "";
const GOOGLE_WEB_CLIENT_ID = Deno.env.get("GOOGLE_WEB_CLIENT_ID") ?? "";

const CODE_MINUTES = 10;
const MAX_ATTEMPTS = 5;
const HOUR = 60 * 60 * 1000;
const MINUTE = 60 * 1000;
const DAY = 24 * HOUR;

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

// ------------------------------------------------------------ rate limits

async function eventCount(key: string, windowMs: number): Promise<number> {
  const since = new Date(Date.now() - windowMs).toISOString();
  const { count, error } = await supabase
    .from("rate_events")
    .select("id", { count: "exact", head: true })
    .eq("key", key)
    .gte("created_at", since);
  if (error) throw new Error(`rate limit read failed: ${error.message}`);
  return count ?? 0;
}

/** true = this key already did too many things in the time window. */
async function isLimited(key: string, max: number, windowMs: number): Promise<boolean> {
  return (await eventCount(key, windowMs)) >= max;
}

async function addEvents(keys: string[]): Promise<void> {
  const { error } = await supabase.from("rate_events").insert(keys.map((key) => ({ key })));
  if (error) console.log("rate limit write failed:", error.message);
  // Tidy up old rows now and then.
  if (Math.random() < 0.05) {
    const old = new Date(Date.now() - 2 * DAY).toISOString();
    await supabase.from("rate_events").delete().lt("created_at", old);
  }
}

const TOO_MANY = "Too many tries. Please wait a while and try again.";

// ----------------------------------------------------------------- helpers

async function userIdFor(emailNorm: string): Promise<string> {
  return "u_" + (await sha256Hex(emailNorm)).slice(0, 28);
}

async function loginAnswer(emailNorm: string): Promise<Response> {
  const uid = await userIdFor(emailNorm);
  const customToken = await createCustomToken(uid, { gmail: emailNorm });
  return json({ customToken, email: emailNorm });
}

async function sendCodeEmail(to: string, code: string): Promise<void> {
  if (!RESEND_API_KEY || !RESEND_FROM) throw new Error("RESEND_API_KEY / RESEND_FROM are not set");
  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${RESEND_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      from: RESEND_FROM,
      to: [to],
      subject: `${code} is your SaadChat code`,
      text: `Your SaadChat login code is ${code}\n\nIt works for ${CODE_MINUTES} minutes. If you did not ask for it, ignore this email.`,
      html: `<div style="font-family:Arial,sans-serif;max-width:420px">
        <h2 style="color:#0B7A5F">SaadChat</h2>
        <p>Your login code is</p>
        <p style="font-size:34px;letter-spacing:8px;font-weight:bold">${code}</p>
        <p>It works for ${CODE_MINUTES} minutes.<br>If you did not ask for it, ignore this email.</p></div>`,
    }),
  });
  if (!response.ok) {
    console.log("Resend refused the email:", response.status, await response.text());
    throw new Error("email_send_failed");
  }
}

// ---------------------------------------------------------------- actions

function newCode(): string {
  return String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, "0");
}

/** Checks the email and the rate limits of a "send me a code" request. Returns the normalized email, or a Response to send back. */
async function guardRequest(req: Request, body: Record<string, unknown>): Promise<string | Response> {
  const emailNorm = normalizeGmail(String(body.email ?? ""));
  if (!emailNorm) return fail("not_gmail", "Only @gmail.com addresses can be used.");

  const ip = clientIp(req);
  const device = String(body.deviceId ?? "").slice(0, 64);
  if (device.length < 8) return fail("bad_device", "Update the app and try again.");

  const ipKey = `rq:ip:${ip}`;
  const devKey = `rq:dev:${device}`;
  const mailKey = `rq:em:${emailNorm}`;
  if (
    (await isLimited(ipKey, 12, HOUR)) ||
    (await isLimited(devKey, 8, HOUR)) ||
    (await isLimited(mailKey, 3, 10 * MINUTE)) ||
    (await isLimited(mailKey, 8, DAY))
  ) {
    return fail("rate_limited", TOO_MANY, 429);
  }
  await addEvents([ipKey, devKey, mailKey]);
  return emailNorm;
}

/** Stores the (hashed) code. `requestPath` = the login request shown on the other phone, if any. */
async function storeCode(emailNorm: string, code: string, requestPath: string | null): Promise<boolean> {
  const codeHash = await sha256Hex(`${code}:${emailNorm}:${PEPPER}`);
  const expiresAt = new Date(Date.now() + CODE_MINUTES * MINUTE).toISOString();

  // A code asked for before is replaced: tell that phone it is not valid any more.
  const { data: old } = await supabase.from("email_otps").select("request_path").eq("email_norm", emailNorm).maybeSingle();
  if (old?.request_path) {
    try {
      await firestorePatch(String(old.request_path), { status: "replaced" });
    } catch (_err) { /* the request may be gone already */ }
  }

  const { error } = await supabase.from("email_otps").upsert({
    email_norm: emailNorm,
    code_hash: codeHash,
    expires_at: expiresAt,
    attempts: 0,
    created_at: new Date().toISOString(),
    request_path: requestPath,
  });
  if (error) console.log("email_otps write failed:", error.message);
  return !error;
}

async function emailTheCode(emailNorm: string, code: string): Promise<Response | null> {
  try {
    await sendCodeEmail(emailNorm, code);
    return null;
  } catch (_err) {
    return fail("email_failed", "The email could not be sent. Try again in a minute.", 502);
  }
}

/** "Try another way": the code always goes to the email. */
async function requestCode(req: Request, body: Record<string, unknown>): Promise<Response> {
  const guard = await guardRequest(req, body);
  if (typeof guard !== "string") return guard;
  const code = newCode();
  if (!(await storeCode(guard, code, null))) {
    return fail("server_error", "The login server has a problem. Try again in a minute.", 500);
  }
  return (await emailTheCode(guard, code)) ?? json({ ok: true, via: "email" });
}

/**
 * WhatsApp style: if this account is already logged in on a phone (active session + push token),
 * the code is shown INSIDE the SaadChat app on that phone (a login request document + a push).
 * If there is no such phone, the code is sent by email instead.
 */
async function requestDeviceCode(req: Request, body: Record<string, unknown>): Promise<Response> {
  const guard = await guardRequest(req, body);
  if (typeof guard !== "string") return guard;
  const emailNorm = guard;
  const uid = await userIdFor(emailNorm);

  let user: Record<string, unknown> | null = null;
  try {
    user = await firestoreGet(`users/${uid}`);
  } catch (err) {
    console.log("users read failed:", (err as Error).message);
  }
  const fcmToken = user ? String(user.fcmToken ?? "") : "";
  // A phone is "logged in" when the account has a live session. The push token is NOT needed for that:
  // the app on that phone watches its login requests itself and shows the code as soon as it is open.
  // (Before, an empty push token - for example notifications switched off - sent the code to the email even
  // though a phone was logged in.) A session that nobody has used for 30 days is treated as gone.
  const sessionId = user ? String(user.activeSessionId ?? "") : "";
  const sessionLive = sessionId !== "" && sessionId !== "deleted" && !sessionId.startsWith("revoked_");
  const seen = user && user.lastSeen ? Date.parse(String(user.lastSeen)) : NaN;
  const stale = !Number.isNaN(seen) && Date.now() - seen > 30 * 24 * 3600 * 1000;
  const hasDevice = !!user && user.deleted !== true && sessionLive && !stale;

  const code = newCode();
  let requestPath: string | null = null;
  if (hasDevice) {
    try {
      const id = await firestoreCreate(`users/${uid}/loginRequests`, {
        code,
        status: "pending",
        createdAt: new Date(),
      });
      requestPath = `users/${uid}/loginRequests/${id}`;
    } catch (err) {
      console.log("login request not written:", (err as Error).message);
    }
  }

  if (!(await storeCode(emailNorm, code, requestPath))) {
    return fail("server_error", "The login server has a problem. Try again in a minute.", 500);
  }

  if (requestPath) {
    // The push wakes a phone whose app is closed. Without a push token the code still shows when the app is opened.
    if (fcmToken !== "") {
      await sendFcmData(
        fcmToken,
        {
          type: "login_request",
          title: "Login request",
          body: "Someone is trying to log in to your SaadChat account. Open the app to see the code.",
        },
        600,
      );
    }
    return json({ ok: true, via: "device" });
  }
  return (await emailTheCode(emailNorm, code)) ?? json({ ok: true, via: "email" });
}

/** The logged-in phone says "it was not me": destroy the code. */
async function denyRequest(_req: Request, body: Record<string, unknown>): Promise<Response> {
  const emailNorm = normalizeGmail(String(body.email ?? ""));
  if (!emailNorm) return fail("not_gmail", "Only @gmail.com addresses can be used.");
  let uid: string;
  try {
    uid = await verifyFirebaseIdToken(String(body.idToken ?? ""));
  } catch (_err) {
    return fail("unauthorized", "Login not accepted.", 401);
  }
  if (uid !== (await userIdFor(emailNorm))) return fail("forbidden", "This is not your account.", 403);

  const { data: row } = await supabase.from("email_otps").select("request_path").eq("email_norm", emailNorm).maybeSingle();
  await supabase.from("email_otps").delete().eq("email_norm", emailNorm);
  if (row?.request_path) {
    try {
      await firestorePatch(String(row.request_path), { status: "denied" });
    } catch (_err) { /* already gone */ }
  }
  return json({ ok: true });
}

async function verifyCode(req: Request, body: Record<string, unknown>): Promise<Response> {
  const emailNorm = normalizeGmail(String(body.email ?? ""));
  const code = String(body.code ?? "").trim();
  if (!emailNorm) return fail("not_gmail", "Only @gmail.com addresses can be used.");
  if (!/^\d{6}$/.test(code)) return fail("bad_code", "Enter the 6 digits from the email.");

  const ip = clientIp(req);
  const device = String(body.deviceId ?? "").slice(0, 64);
  const ipKey = `vf:ip:${ip}`;
  const devKey = `vf:dev:${device}`;
  const mailKey = `vf:em:${emailNorm}`; // also limits a guessing attack spread over many phones
  if (
    (await isLimited(ipKey, 60, HOUR)) ||
    (await isLimited(devKey, 40, HOUR)) ||
    (await isLimited(mailKey, 30, HOUR))
  ) {
    return fail("rate_limited", TOO_MANY, 429);
  }
  await addEvents([ipKey, devKey, mailKey]);

  const { data: row, error } = await supabase
    .from("email_otps")
    .select("*")
    .eq("email_norm", emailNorm)
    .maybeSingle();
  if (error) return fail("server_error", "The login server has a problem. Try again in a minute.", 500);
  if (!row) return fail("no_code", "No code was asked for this email. Send a new code.");

  if (new Date(row.expires_at).getTime() < Date.now()) {
    await supabase.from("email_otps").delete().eq("email_norm", emailNorm);
    return fail("expired", "This code expired. Send a new code.");
  }
  if (row.attempts >= MAX_ATTEMPTS) {
    await supabase.from("email_otps").delete().eq("email_norm", emailNorm);
    return fail("too_many_attempts", "Too many wrong codes. Send a new code.", 429);
  }

  const expected = await sha256Hex(`${code}:${emailNorm}:${PEPPER}`);
  if (!safeEqual(expected, String(row.code_hash))) {
    await supabase.from("email_otps").update({ attempts: row.attempts + 1 }).eq("email_norm", emailNorm);
    return fail("wrong_code", "Wrong code. Check the 6 digits and try again.");
  }

  await supabase.from("email_otps").delete().eq("email_norm", emailNorm); // one use only
  if (row.request_path) {
    try {
      await firestorePatch(String(row.request_path), { status: "used" });
    } catch (_err) { /* already gone */ }
  }
  return await loginAnswer(emailNorm);
}

async function googleLogin(req: Request, body: Record<string, unknown>): Promise<Response> {
  const idToken = String(body.idToken ?? "");
  if (idToken.length < 20) return fail("bad_token", "Google did not give a login token.");
  if (!GOOGLE_WEB_CLIENT_ID) return fail("server_error", "Google login is not set up on the server.", 500);

  const ip = clientIp(req);
  const device = String(body.deviceId ?? "").slice(0, 64);
  const ipKey = `go:ip:${ip}`;
  const devKey = `go:dev:${device}`;
  if ((await isLimited(ipKey, 30, HOUR)) || (await isLimited(devKey, 20, HOUR))) {
    return fail("rate_limited", TOO_MANY, 429);
  }
  await addEvents([ipKey, devKey]);

  // Google checks the signature for us.
  const response = await fetch(`https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`);
  if (!response.ok) return fail("bad_token", "Google login could not be checked. Try again.", 401);
  const info = await response.json();
  if (info.aud !== GOOGLE_WEB_CLIENT_ID) return fail("bad_token", "This Google login is not for SaadChat.", 401);
  if (String(info.email_verified) !== "true") return fail("not_verified", "This Google email is not verified.", 401);

  const emailNorm = normalizeGmail(String(info.email ?? ""));
  if (!emailNorm) return fail("not_gmail", "Only @gmail.com addresses can be used.");
  return await loginAnswer(emailNorm);
}

// ------------------------------------------------------------------ server

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const blocked = await checkAppCheck(req);
  if (blocked) return blocked;

  try {
    const body = (await req.json()) as Record<string, unknown>;
    switch (body.action) {
      case "request":
        return await requestCode(req, body);
      case "request_device":
        return await requestDeviceCode(req, body);
      case "deny":
        return await denyRequest(req, body);
      case "verify":
        return await verifyCode(req, body);
      case "google":
        return await googleLogin(req, body);
      default:
        return fail("bad_action", "Unknown action.");
    }
  } catch (err) {
    console.log("email-otp error:", (err as Error).message);
    return fail("server_error", "The login server has a problem. Try again in a minute.", 500);
  }
});
