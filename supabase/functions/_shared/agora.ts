/**
 * A stable, unique-enough Agora UID for each SaadChat user.
 * In one Agora channel every person needs their OWN UID, and the UID inside the
 * token must be the UID used in joinChannel. The server decides it (here) and
 * sends it to the app together with the token, so they always match.
 *
 * FNV-1a (32 bit) of the Firebase uid, kept to 31 bits and never 0.
 */
export function agoraUidFor(firebaseUid: string): number {
  const bytes = new TextEncoder().encode(firebaseUid);
  let hash = 0x811c9dc5;
  for (const b of bytes) {
    hash ^= b;
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  const uid = hash & 0x7fffffff;
  return uid === 0 ? 1 : uid;
}
