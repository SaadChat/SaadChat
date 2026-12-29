// Optional Firebase App Check check for our functions.
//
// The app sends its App Check token in the header "X-Firebase-AppCheck".
//  - APP_CHECK_ENFORCE not "true" (the default): the token is only checked and
//    logged. Nothing is refused, so a sideloaded APK (which fails Play Integrity)
//    keeps working.
//  - APP_CHECK_ENFORCE = "true": requests without a valid token are refused (401).
//    Switch this on only when your real build passes Play Integrity.
// Secrets: FIREBASE_PROJECT_NUMBER (the number, not the id) and APP_CHECK_ENFORCE.
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5";
import { fail } from "./http.ts";

const JWKS = createRemoteJWKSet(new URL("https://firebaseappcheck.googleapis.com/v1/jwks"));

/** Returns a Response to send back (refuse), or null to carry on. */
export async function checkAppCheck(req: Request): Promise<Response | null> {
  const enforce = (Deno.env.get("APP_CHECK_ENFORCE") ?? "") === "true";
  const projectNumber = Deno.env.get("FIREBASE_PROJECT_NUMBER") ?? "";
  const token = req.headers.get("x-firebase-appcheck") ?? "";

  if (!token) {
    if (enforce) return fail("app_check", "This request did not come from the real SaadChat app.", 401);
    console.log("App Check: no token (not enforced)");
    return null;
  }
  if (!projectNumber) {
    if (enforce) return fail("app_check", "App Check is not set up on the server.", 500);
    return null;
  }
  try {
    await jwtVerify(token, JWKS, {
      issuer: `https://firebaseappcheck.googleapis.com/${projectNumber}`,
      audience: `projects/${projectNumber}`,
    });
    return null;
  } catch (err) {
    console.log("App Check: invalid token:", (err as Error).message);
    if (enforce) return fail("app_check", "This request did not come from the real SaadChat app.", 401);
    return null;
  }
}
