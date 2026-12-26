"use strict";
// Use the same handlers on loopback without a cloud deployment or Firestore writes.
process.env.FUNCTIONS_EMULATOR = "true";
process.env.GCLOUD_PROJECT = "hisaabmateapp";
process.env.FIREBASE_CONFIG = JSON.stringify({
  projectId: process.env.GCLOUD_PROJECT,
});
const express = require("express");
const handlers = require("./index");
const app = express();
app.disable("x-powered-by");
app.use(express.raw({ type: "application/octet-stream", limit: 960000 }));
app.use(express.json({ limit: "4kb" }));
for (const [name, handler] of Object.entries(handlers)) {
  app.all("/hisaabmateapp/us-central1/" + name, (req, res) => {
    req.rawBody = Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0);
    handler(req, res).catch(() => res.sendStatus(503));
  });
}
app.use((error, req, res, next) => res.sendStatus(400));
if (require.main === module) {
  if (!process.env.GROQ_API_KEY || !process.env.GEMINI_API_KEY)
    throw Error("Set both server secrets first.");
  app.listen(5001, "127.0.0.1", () =>
    console.log("Assistant listening on loopback port 5001"),
  );
}
module.exports = app;
