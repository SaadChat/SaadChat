// Firebase helpers for the Edge Functions, using ONLY the service-account JSON
// that you store as the Supabase secret FIREBASE_SERVICE_ACCOUNT_JSON.
// (No Firebase Blaze plan needed: these are plain Google REST calls.)
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@5";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cachedAccount: ServiceAccount | null = null;

export function serviceAccount(): ServiceAccount {
  if (cachedAccount) return cachedAccount;
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!raw) throw new Error("Secret FIREBASE_SERVICE_ACCOUNT_JSON is not set");
  const parsed = JSON.parse(raw) as ServiceAccount;
  if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT_JSON is not a valid service account file");
  }
  cachedAccount = parsed;
  return parsed;
}

// ------------------------------------------------------------------ login

const JWKS = createRemoteJWKSet(
  new URL("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com"),
);

/** Checks a Firebase ID token sent by the app and returns the user's uid. */
export async function verifyFirebaseIdToken(idToken: string): Promise<string> {
  const account = serviceAccount();
  const { payload } = await jwtVerify(idToken, JWKS, {
    issuer: `https://securetoken.google.com/${account.project_id}`,
    audience: account.project_id,
  });
  if (!payload.sub) throw new Error("Token has no user");
  return payload.sub;
}

/** Makes a Firebase "custom token": the app signs in with it (signInWithCustomToken). */
export async function createCustomToken(uid: string, claims: Record<string, unknown>): Promise<string> {
  const account = serviceAccount();
  const key = await importPKCS8(account.private_key, "RS256");
  const now = Math.floor(Date.now() / 1000);
  return await new SignJWT({ uid, claims })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(account.client_email)
    .setSubject(account.client_email)
    .setAudience("https://identitytoolkit.googleapis.com/google.identity.identitytoolkit.v1.IdentityToolkit")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
}

// ------------------------------------------------------------- Google APIs

const DEFAULT_SCOPE =
  "https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/firebase.messaging";
const cachedAccess = new Map<string, { token: string; expiresAt: number }>();

/** An OAuth access token (cached for ~50 minutes per scope). Default: Firestore + FCM. */
export async function googleAccessToken(scope: string = DEFAULT_SCOPE): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const cached = cachedAccess.get(scope);
  if (cached && cached.expiresAt > now + 60) return cached.token;

  const account = serviceAccount();
  const key = await importPKCS8(account.private_key, "RS256");
  const assertion = await new SignJWT({ scope })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(account.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error(`Google token request failed (${response.status})`);
  const data = await response.json();
  const entry = { token: data.access_token as string, expiresAt: now + Math.min(Number(data.expires_in ?? 3600), 3000) };
  cachedAccess.set(scope, entry);
  return entry.token;
}

// --------------------------------------------------------------- Firestore

// deno-lint-ignore no-explicit-any
function decodeValue(value: any): unknown {
  if (value === null || value === undefined) return null;
  if ("stringValue" in value) return value.stringValue;
  if ("integerValue" in value) return Number(value.integerValue);
  if ("doubleValue" in value) return Number(value.doubleValue);
  if ("booleanValue" in value) return value.booleanValue;
  if ("timestampValue" in value) return value.timestampValue;
  if ("nullValue" in value) return null;
  if ("arrayValue" in value) return (value.arrayValue.values ?? []).map(decodeValue);
  if ("mapValue" in value) {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value.mapValue.fields ?? {})) out[k] = decodeValue(v);
    return out;
  }
  return null;
}

/** Reads one document (admin access, rules do not apply). null if it does not exist. */
export async function firestoreGet(path: string): Promise<Record<string, unknown> | null> {
  const account = serviceAccount();
  const access = await googleAccessToken();
  const url = `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents/${path}`;
  const response = await fetch(url, { headers: { Authorization: `Bearer ${access}` } });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`Firestore read failed (${response.status})`);
  const doc = await response.json();
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(doc.fields ?? {})) out[k] = decodeValue(v);
  return out;
}

// --------------------------------------------------------------------- FCM

/** Sends a DATA-ONLY push (the app decides what to show). Never throws. */
export async function sendFcmData(
  token: string,
  data: Record<string, string>,
  ttlSeconds = 60,
): Promise<void> {
  try {
    const account = serviceAccount();
    const access = await googleAccessToken();
    const response = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: { token, data, android: { priority: "HIGH", ttl: `${ttlSeconds}s` } },
      }),
    });
    if (!response.ok) console.log("FCM refused a push:", response.status, await response.text());
  } catch (err) {
    console.log("FCM error:", (err as Error).message);
  }
}

// --------------------------------------------------------- Firestore (write)

// deno-lint-ignore no-explicit-any
function encodeValue(value: unknown): any {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") return { integerValue: String(Math.trunc(value)) };
  if (value instanceof Date) return { timestampValue: value.toISOString() };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(encodeValue) } };
  return { stringValue: String(value) };
}

function encodeFields(fields: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(fields)) out[k] = encodeValue(v);
  return out;
}

function documentsBase(): string {
  return `https://firestore.googleapis.com/v1/projects/${serviceAccount().project_id}/databases/(default)/documents`;
}

/** Creates a document with an automatic id inside `collectionPath` and returns the id. */
export async function firestoreCreate(collectionPath: string, fields: Record<string, unknown>): Promise<string> {
  const access = await googleAccessToken();
  const response = await fetch(`${documentsBase()}/${collectionPath}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: encodeFields(fields) }),
  });
  if (!response.ok) throw new Error(`Firestore create failed (${response.status})`);
  const doc = await response.json();
  return String(doc.name).split("/").pop() as string;
}

/** Changes some fields of an existing document. */
export async function firestorePatch(
  path: string,
  fields: Record<string, unknown>,
  removeFields: string[] = [],
): Promise<void> {
  const access = await googleAccessToken();
  const mask = [...Object.keys(fields), ...removeFields]
    .map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`)
    .join("&");
  const response = await fetch(`${documentsBase()}/${path}?${mask}&currentDocument.exists=true`, {
    method: "PATCH",
    headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
    body: JSON.stringify({ fields: encodeFields(fields) }),
  });
  if (!response.ok) throw new Error(`Firestore patch failed (${response.status})`);
}

/** true if the document exists (admin access). */
export async function firestoreExists(path: string): Promise<boolean> {
  const access = await googleAccessToken();
  const response = await fetch(`${documentsBase()}/${path}`, { headers: { Authorization: `Bearer ${access}` } });
  if (response.status === 404) return false;
  if (!response.ok) throw new Error(`Firestore read failed (${response.status})`);
  return true;
}

/** Adds `value` to an array field (only if it is not in it yet), atomically. */
export async function firestoreAddToArray(docPath: string, field: string, value: string): Promise<void> {
  const access = await googleAccessToken();
  const project = serviceAccount().project_id;
  const name = `projects/${project}/databases/(default)/documents/${docPath}`;
  const response = await fetch(`https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents:commit`, {
    method: "POST",
    headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      writes: [{
        transform: {
          document: name,
          fieldTransforms: [{ fieldPath: field, appendMissingElements: { values: [{ stringValue: value }] } }],
        },
        currentDocument: { exists: true },
      }],
    }),
  });
  if (!response.ok) throw new Error(`Firestore commit failed (${response.status})`);
}

export async function firestoreDelete(path: string): Promise<void> {
  const access = await googleAccessToken();
  const response = await fetch(`${documentsBase()}/${path}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${access}` },
  });
  if (!response.ok && response.status !== 404) throw new Error(`Firestore delete failed (${response.status})`);
}

/** Paths (relative to documents/) of the documents in `collectionId` where `field` == `value`. */
export async function firestoreFindPaths(collectionId: string, field: string, value: string): Promise<string[]> {
  const access = await googleAccessToken();
  const response = await fetch(`${documentsBase()}:runQuery`, {
    method: "POST",
    headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId }],
        where: { fieldFilter: { field: { fieldPath: field }, op: "EQUAL", value: { stringValue: value } } },
        limit: 500,
      },
    }),
  });
  if (!response.ok) throw new Error(`Firestore query failed (${response.status})`);
  const rows = (await response.json()) as Array<{ document?: { name: string } }>;
  const prefix = `projects/${serviceAccount().project_id}/databases/(default)/documents/`;
  return rows.filter((r) => r.document).map((r) => r.document!.name.replace(prefix, ""));
}
