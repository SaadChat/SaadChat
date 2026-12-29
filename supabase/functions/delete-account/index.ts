// delete-account: the person deletes their SaadChat account (Settings > Delete my account).
//
//   POST  Authorization: Bearer <Firebase ID token>      { confirm: "DELETE" }
//
// Steps (each one is tried on its own and the answer lists what worked):
//   1. free the @username        2. delete their statuses
//   3. wipe the public profile (name becomes "Deleted account"; photo, about, push token and e-mail removed)
//   4. delete the Firebase login record (so old sessions stop working)
// Chats stay for the other people (like WhatsApp) but show "Deleted account". Files on Supabase (photos, voice,
// video) cannot be deleted from here: the links are unguessable and nobody has them once the messages are gone.
//
// Secret: FIREBASE_SERVICE_ACCOUNT_JSON.
import { corsHeaders, fail, json } from "../_shared/http.ts";
import {
  firestoreDelete,
  firestoreFindPaths,
  firestoreGet,
  firestorePatch,
  googleAccessToken,
  serviceAccount,
  verifyFirebaseIdToken,
} from "../_shared/firebase.ts";
import { checkAppCheck } from "../_shared/appcheck.ts";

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
    const body = (await req.json()) as Record<string, unknown>;
    if (body.confirm !== "DELETE") return fail("bad_request", "Confirmation is missing.");

    const steps: Record<string, string> = {};
    const user = await firestoreGet(`users/${uid}`);
    const username = user ? String(user.username ?? "") : "";

    try {
      if (username) await firestoreDelete(`usernames/${username}`);
      steps.username = "freed";
    } catch (err) {
      steps.username = `failed: ${(err as Error).message}`;
    }

    try {
      const paths = await firestoreFindPaths("statuses", "userId", uid);
      for (const path of paths) await firestoreDelete(path);
      steps.statuses = `deleted ${paths.length}`;
    } catch (err) {
      steps.statuses = `failed: ${(err as Error).message}`;
    }

    try {
      await firestorePatch(
        `users/${uid}`,
        {
          deleted: true,
          name: "Deleted account",
          username: "",
          about: "",
          photoUrl: "",
          fcmToken: "",
          activeSessionId: "deleted",
          isOnline: false,
        },
        ["email", "privacy"],
      );
      steps.profile = "wiped";
    } catch (err) {
      steps.profile = `failed: ${(err as Error).message}`;
    }

    // Best effort: remove the Firebase login record (Identity Toolkit admin API).
    try {
      const access = await googleAccessToken("https://www.googleapis.com/auth/cloud-platform");
      const response = await fetch(
        `https://identitytoolkit.googleapis.com/v1/projects/${serviceAccount().project_id}/accounts:delete`,
        {
          method: "POST",
          headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
          body: JSON.stringify({ localId: uid }),
        },
      );
      steps.login = response.ok ? "deleted" : `not deleted (${response.status})`;
    } catch (err) {
      steps.login = `failed: ${(err as Error).message}`;
    }

    return json({ ok: true, steps });
  } catch (err) {
    console.log("delete-account error:", (err as Error).message);
    return fail("server_error", "Account deletion had a problem. Try again.", 500);
  }
});
