"use strict";
const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const { interpret, transcribe, groqAvailable } = require("./providers");
initializeApp();
const groq = defineSecret("GROQ_API_KEY");
const gemini = defineSecret("GEMINI_API_KEY");

// Only counters, never transcripts or user records. Client rules deny access
// to this top-level collection. Both endpoints share a budget.
const devCounts = new Map();
async function reserve(uid) {
  if (process.env.FUNCTIONS_EMULATOR === "true") {
    const minute = Math.floor(Date.now() / 60000);
    const last = devCounts.get(uid);
    const calls = last?.minute === minute ? last.calls + 1 : 1;
    devCounts.set(uid, { minute, calls });
    return calls <= 8;
  }
  const db = getFirestore();
  const ref = db
    .collection("_assistantUsage")
    .doc(Buffer.from(uid).toString("base64url"));
  return db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data() || {};
    const minute = Math.floor(Date.now() / 60000);
    const day = Math.floor(minute / 1440);
    const burst = current.minute === minute ? current.burst : 0;
    const calls = current.day === day ? current.calls : 0;
    if (burst >= 8 || calls >= 80) return false;
    tx.set(ref, { minute, day, burst: burst + 1, calls: calls + 1 });
    return true;
  });
}
function endpoint(secret, voice) {
  return onRequest(
    {
      region: "us-central1",
      timeoutSeconds: 30,
      secrets: [secret],
      maxInstances: 3,
      concurrency: 8,
      cors: true,
    },
    async (req, res) => {
      res.set("Cache-Control", "no-store");
      if (req.method !== "POST") return res.sendStatus(405);
      const token = /^Bearer (\S+)$/.exec(req.get("authorization") || "")?.[1];
      if (!token) return res.sendStatus(401);
      let uid;
      try {
        ({ uid } = await getAuth().verifyIdToken(token));
      } catch {
        return res.sendStatus(401);
      }
      const lang = req.query.language || "auto";
      const text = req.body?.text;
      if (
        voice
          ? !req.is("application/octet-stream") ||
            !["auto", "ur", "en"].includes(lang) ||
            req.rawBody.length < 8000 ||
            req.rawBody.length > 960000 ||
            req.rawBody.length % 2
          : !req.is("application/json") ||
            typeof text !== "string" ||
            !text.trim() ||
            text.length > 500 ||
            Object.keys(req.body).length !== 1
      )
        return res.sendStatus(400);
      try {
        if (!(await reserve(uid))) return res.sendStatus(429);
        if (voice)
          return res.json(await transcribe(req.rawBody, lang, secret.value()));
        const { result } = await interpret(text, secret.value());
        return res.json(result);
      } catch (error) {
        console.error(
          voice ? "Voice transcription failed." : "Entry interpretation failed.",
          error,
        );
        return res.sendStatus(503);
      }
    },
  );
}
exports.voiceTranscript = endpoint(groq, true);
exports.interpretEntry = endpoint(gemini, false);
exports.assistantStatus = onRequest(
  {
    region: "us-central1",
    timeoutSeconds: 10,
    secrets: [groq],
    maxInstances: 3,
    concurrency: 8,
    cors: true,
  },
  async (req, res) => {
    res.set("Cache-Control", "no-store");
    if (req.method !== "POST") return res.sendStatus(405);
    const token = /^Bearer (\S+)$/.exec(req.get("authorization") || "")?.[1];
    if (!token) return res.sendStatus(401);
    let uid;
    try {
      ({ uid } = await getAuth().verifyIdToken(token));
    } catch {
      return res.sendStatus(401);
    }
    if (
      !req.is("application/json") ||
      req.body?.check !== true ||
      Object.keys(req.body).length !== 1
    )
      return res.sendStatus(400);
    try {
      if (!(await reserve(uid))) return res.sendStatus(429);
      return res.json({ voice: await groqAvailable(groq.value()) });
    } catch (error) {
      console.error("Voice availability check failed.", error);
      return res.json({ voice: false });
    }
  },
);
