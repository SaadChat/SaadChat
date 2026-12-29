// SaadChat Cloud Functions: real push notifications.
//
//  1) New 1-to-1 message  -> push to the other person
//     title = sender name, body = message text (or "📷 Photo")
//  2) New group message   -> push to every other member
//     title = group name,  body = "Sender: text"
//  3) New call            -> high-priority push "Incoming video/voice call"
//
// Needs the Firebase Blaze plan to deploy. See README ("Real push notifications").
// Deploy:  firebase deploy --only functions
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");

initializeApp();

const REGION = "asia-south1"; // same region as your Firestore database

/** Reads the saved push tokens of some people. Empty tokens (logged out / notifications off) are skipped. */
async function tokensFor(uids) {
  const db = getFirestore();
  const tokens = [];
  for (const uid of uids) {
    const doc = await db.collection("users").doc(uid).get();
    const token = doc.exists ? doc.data().fcmToken : "";
    if (token) tokens.push(token);
  }
  return tokens;
}

/** Sends one notification to many tokens. Never throws, so one bad token cannot stop the rest. */
async function sendToTokens(tokens, payload) {
  for (const token of tokens) {
    try {
      await getMessaging().send({ token, ...payload });
    } catch (err) {
      console.log("Push failed:", err.message);
    }
  }
}

function previewOf(message) {
  if (message.deletedForEveryone) return "This message was deleted";
  return message.type === "image" ? "📷 Photo" : message.text;
}

// ---------------------------------------------------------------- 1) chat messages
exports.sendMessageNotification = onDocumentCreated(
  { document: "chats/{chatId}/messages/{messageId}", region: REGION },
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const message = snap.data();
    const chatId = event.params.chatId;

    const chatDoc = await getFirestore().collection("chats").doc(chatId).get();
    if (!chatDoc.exists) return;
    const chat = chatDoc.data();

    const senderId = message.senderId;
    const recipients = (chat.participants || []).filter((uid) => uid !== senderId);
    const senderName = (chat.participantNames && chat.participantNames[senderId]) || "New message";

    const tokens = await tokensFor(recipients);
    await sendToTokens(tokens, {
      notification: { title: senderName, body: previewOf(message) },
      data: { chatId, isGroup: "false", type: "message" },
      android: { priority: "high", notification: { channelId: "saadchat_messages" } },
    });
  }
);

// ---------------------------------------------------------------- 2) group messages
exports.sendGroupMessageNotification = onDocumentCreated(
  { document: "groups/{groupId}/messages/{messageId}", region: REGION },
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const message = snap.data();
    const groupId = event.params.groupId;

    const groupDoc = await getFirestore().collection("groups").doc(groupId).get();
    if (!groupDoc.exists) return;
    const group = groupDoc.data();

    const recipients = (group.members || []).filter((uid) => uid !== message.senderId);
    const tokens = await tokensFor(recipients);
    await sendToTokens(tokens, {
      notification: {
        title: group.name || "New group message",
        body: `${message.senderName || "Someone"}: ${previewOf(message)}`,
      },
      data: { chatId: groupId, isGroup: "true", type: "message" },
      android: { priority: "high", notification: { channelId: "saadchat_messages" } },
    });
  }
);

// ---------------------------------------------------------------- 3) calls
exports.sendCallNotification = onDocumentCreated(
  { document: "calls/{callId}", region: REGION },
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const call = snap.data();
    if (call.status !== "ringing") return;

    const tokens = await tokensFor(call.receiverIds || []);
    const title = call.isGroup && call.groupName ? call.groupName : call.callerName || "Incoming call";
    await sendToTokens(tokens, {
      notification: {
        title,
        body: call.isVideo ? "Incoming video call" : "Incoming voice call",
      },
      data: { type: "call", callId: event.params.callId, isGroup: String(!!call.isGroup) },
      android: { priority: "high", notification: { channelId: "saadchat_calls" } },
    });
  }
);
