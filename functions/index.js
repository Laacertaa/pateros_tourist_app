const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { https } = require("firebase-functions/v2");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const sgMail = require("@sendgrid/mail");

initializeApp();
const db = getFirestore();

// ---------- FCM Notification Function ----------
exports.sendUserNotification = onDocumentCreated(
  "users/{userId}/notifications/{notificationId}",
  async (event) => {
    const snapshot = event.data;
    const context = event.params;
    const data = snapshot.data();
    const userId = context.userId;

    try {
      const userDoc = await db.collection("users").doc(userId).get();
      const userData = userDoc.data();
      if (!userData?.fcmTokens?.length) return;

      const fcmTokens = userData.fcmTokens;

      let fromUserData = { username: "Someone", avatar: "" };
      if (data.fromUserId) {
        const fromUserDoc = await db.collection("users").doc(data.fromUserId).get();
        if (fromUserDoc.exists) fromUserData = fromUserDoc.data();
      }

      let body = "You have a new notification";
      switch (data.type) {
        case "like": body = `@${fromUserData.username} liked your post`; break;
        case "comment":
        case "reply": body = `@${fromUserData.username} commented on your post`; break;
        default: body = `You have a notification from @${fromUserData.username}`;
      }

      const message = {
        tokens: fcmTokens,
        notification: { title: "Pateros App", body, image: fromUserData.avatar || undefined },
        android: { notification: { channelId: "pateros_channel", sound: "quack" } },
        data: { postId: data.postId || "", type: data.type || "", fromUserId: data.fromUserId || "" },
      };

      const response = await getMessaging().sendEachForMulticast(message);
      const invalidTokens = response.responses.map((res, idx) => !res.success ? fcmTokens[idx] : null).filter(Boolean);
      if (invalidTokens.length) {
        const validTokens = fcmTokens.filter((t) => !invalidTokens.includes(t));
        await userDoc.ref.update({ fcmTokens: validTokens });
      }
    } catch (err) {
      console.error("Error sending notification:", err);
    }
  }
);

// ---------- SendGrid Email Reply Function (no auth, public) ----------
sgMail.setApiKey(process.env.SENDGRID_API_KEY);

exports.sendSupportReply = https.onRequest(async (req, res) => {
  if (req.method !== "POST") {
    return res.status(405).send({ error: "Method not allowed" });
  }

  const { toEmail, subject, body, contactMessageId } = req.body;

  if (!toEmail || !subject || !body) {
    return res.status(400).send({ error: "toEmail, subject, and body are required" });
  }

  try {
    const verifiedSendGridEmail = "jpgumapac@paterostechnologicalcollege.edu.ph";

    await sgMail.send({
      to: toEmail,
      from: verifiedSendGridEmail,
      subject,
      text: body,
    });

    if (contactMessageId) {
      await db.collection("contact_messages")
        .doc(contactMessageId)
        .collection("replies")
        .add({
          body,
          sentAt: new Date(),
          from: verifiedSendGridEmail,
        });
    }

    return res.status(200).send({ success: true, message: "Email sent successfully" });
  } catch (err) {
    console.error("Error sending email:", err);
    return res.status(500).send({ error: "Failed to send email" });
  }
});
