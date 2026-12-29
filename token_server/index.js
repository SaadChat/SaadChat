// SaadChat token server (optional alternative to the Supabase function `agora-token`).
// Run this if you prefer your own Node host. The app talks to both the same way.
//
//   GET /token?channel=<chatId or groupId>
//   Authorization: Bearer <Firebase ID token of the logged-in user>
//   -> { "token": "...", "uid": 123456, "expiresIn": 3600 }
//
// The SERVER decides the Agora UID (a stable unique number per user), puts it in
// the token and sends it back, so the UID in the token always matches the UID the
// app uses in joinChannel(). Every person in a group call gets a different UID.
//
// Environment variables (set them on your host, NEVER commit them, NEVER put them in the app):
//   AGORA_APP_ID
//   AGORA_APP_CERTIFICATE
//   GOOGLE_APPLICATION_CREDENTIALS   path to the Firebase service-account file
const express = require("express");
const { RtcTokenBuilder, RtcRole } = require("agora-token");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");

initializeApp();

const APP_ID = process.env.AGORA_APP_ID;
const APP_CERTIFICATE = process.env.AGORA_APP_CERTIFICATE;
if (!APP_ID || !APP_CERTIFICATE) {
  console.error("Set AGORA_APP_ID and AGORA_APP_CERTIFICATE first.");
  process.exit(1);
}

const LIFETIME_SECONDS = 3600;

/** FNV-1a (32 bit) of the Firebase uid, kept to 31 bits, never 0. Same as supabase/functions/_shared/agora.ts */
function agoraUidFor(firebaseUid) {
  let hash = 0x811c9dc5;
  for (const byte of Buffer.from(firebaseUid, "utf8")) {
    hash ^= byte;
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  const uid = hash & 0x7fffffff;
  return uid === 0 ? 1 : uid;
}

const app = express();

app.get("/token", async (req, res) => {
  try {
    // 1) Only logged-in SaadChat users.
    const header = req.headers.authorization || "";
    const idToken = header.startsWith("Bearer ") ? header.slice(7) : "";
    if (!idToken) return res.status(401).json({ error: "Missing login" });
    const decoded = await getAuth().verifyIdToken(idToken);
    const uid = decoded.uid;

    // 2) Only people who belong to this chat or group (channel name = chat / group id).
    const channel = String(req.query.channel || "");
    if (!channel || channel.length > 200) return res.status(400).json({ error: "Missing channel" });
    const db = getFirestore();
    let members = [];
    const chat = await db.collection("chats").doc(channel).get();
    if (chat.exists) {
      members = chat.data().participants || [];
    } else {
      const group = await db.collection("groups").doc(channel).get();
      if (group.exists) members = group.data().members || [];
    }
    if (!members.includes(uid)) return res.status(403).json({ error: "Not in this chat" });

    // 3) The token, made for exactly this channel and this UID.
    const agoraUid = agoraUidFor(uid);
    const token = RtcTokenBuilder.buildTokenWithUid(
      APP_ID,
      APP_CERTIFICATE,
      channel,
      agoraUid,
      RtcRole.PUBLISHER,
      LIFETIME_SECONDS,
      LIFETIME_SECONDS
    );
    return res.json({ token, uid: agoraUid, expiresIn: LIFETIME_SECONDS });
  } catch (err) {
    console.log("Token error:", err.message);
    return res.status(401).json({ error: "Not allowed" });
  }
});

const port = process.env.PORT || 8080;
app.listen(port, () => console.log(`Token server running on port ${port}`));
