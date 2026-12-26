"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  transcribe,
  interpret,
  validate,
  wav,
  groqAvailable,
} = require("./providers");
const text = "Ahmed ko 500 diye";
const event = {
  source: text,
  person: "Ahmed",
  amount: "500",
  date: "",
  status: "unclear",
  intent: "unknown",
  category: "Other",
  relatedTo: -1,
  ambiguity: "Purpose?",
  explanation: "Payment to Ahmed.",
};
const result = { requires_confirmation: true, transactions: [event] };
for (const bad of [
  { person: "Ali" },
  { date: "yesterday" },
  { source: "500 diye" },
  { relatedTo: 0 },
  { intent: "save" },
  { amount: "5000" },
  { status: "sent" },
  { write: true },
]) {
  test("reject " + JSON.stringify(bad), () =>
    assert.throws(() =>
      validate({ ...result, transactions: [{ ...event, ...bad }] }, text),
    ),
  );
}
test("a negative prefix cannot be dropped", () =>
  assert.throws(() => validate(result, "not " + text)));
test("confirmation mandatory", () =>
  assert.throws(() =>
    validate({ ...result, requires_confirmation: false }, text),
  ));
test("bounded mono PCM", () => {
  assert.throws(() => wav(Buffer.alloc(999)));
  assert.throws(() => wav(Buffer.alloc(960002)));
  assert.throws(() => wav(Buffer.alloc(32001)));
  const h = wav(Buffer.alloc(32000));
  assert.equal(h.readUInt32LE(24), 16000);
  assert.equal(h.readUInt32LE(40), 32000);
  assert.equal(h.length, 32044);
});
for (const language of ["ur", "en", "auto"]) {
  test("Whisper multipart " + language, async () => {
    const output = await transcribe(
      Buffer.alloc(16000),
      language,
      "fixture",
      async (url, options) => {
        assert.equal(new URL(url).hostname, "api.groq.com");
        assert.equal(
          options.body.get("language"),
          language === "auto" ? null : language,
        );
        assert.equal(options.body.get("model"), "whisper-large-v3-turbo");
        assert.equal(options.body.get("file").size, 16044);
        return Response.json({ text: "  احمد کو ۵۰۰ دیے  " });
      },
    );
    assert.equal(output.text, "  احمد کو ۵۰۰ دیے  ");
  });
}
test("Gemini returns evidence only; no history or audio", async () => {
  const out = await interpret(text, "fixture", async (url, options) => {
    assert.equal(new URL(url).hostname, "generativelanguage.googleapis.com");
    const data = JSON.parse(options.body);
    assert.deepEqual(data.contents, [{ role: "user", parts: [{ text }] }]);
    assert.ok(data.generationConfig.responseJsonSchema);
    return Response.json({
      candidates: [
        {
          finishReason: "STOP",
          content: { parts: [{ text: JSON.stringify(result) }] },
        },
      ],
    });
  });
  assert.deepEqual(out.result, result);
});
test("timeout, malformed response and rate limit fail closed", async () => {
  await assert.rejects(
    interpret(text, "", async () => {
      throw Error("timeout");
    }),
  );
  await assert.rejects(
    interpret(text, "", async () => Response.json({ candidates: [] })),
  );
  await assert.rejects(
    transcribe(
      Buffer.alloc(8000),
      "auto",
      "",
      async () => new Response("", { status: 429 }),
    ),
  );
});
test("Groq preflight uses authenticated model discovery without transcription", async () => {
  const ready = await groqAvailable("fixture", async (url, options) => {
    assert.equal(new URL(url).pathname, "/openai/v1/models");
    assert.equal(options.method, "GET");
    assert.equal(options.headers.Authorization, "Bearer fixture");
    return Response.json({ data: [{ id: "whisper-large-v3-turbo" }] });
  });
  assert.equal(ready, true);
  assert.equal(
    await groqAvailable("fixture", async () => new Response("", { status: 401 })),
    false,
  );
  assert.equal(
    await groqAvailable("fixture", async () => Response.json({ data: [] })),
    false,
  );
});
test("Firebase handlers refuse unauthenticated calls locally", async () => {
  const endpoints = require("./index");
  for (const handler of Object.values(endpoints)) {
    await new Promise((resolve, reject) => {
      const res = {
        set() {},
        setHeader() {},
        getHeader() {},
        on() {},
        sendStatus(code) {
          try {
            assert.equal(code, 401);
            resolve();
          } catch (e) {
            reject(e);
          }
        },
      };
      handler({ method: "POST", headers: {}, get() {} }, res).catch(reject);
    });
  }
});

test("loopback adapter passes bounded audio and text through both handlers", async (t) => {
  const app = require("./local");
  const auth = require("firebase-admin/auth").getAuth();
  t.mock.method(auth, "verifyIdToken", async () => ({
    uid: "local-unit-test",
  }));
  process.env.GROQ_API_KEY = "test-only";
  process.env.GEMINI_API_KEY = "test-only";
  const localFetch = global.fetch;
  t.mock.method(global, "fetch", async (url, opts) => {
    if (new URL(url).hostname === "api.groq.com") {
      if (new URL(url).pathname.endsWith("/models")) {
        return Response.json({ data: [{ id: "whisper-large-v3-turbo" }] });
      }
      assert.equal(opts.body.get("file").size, 32044);
      return Response.json({ text });
    }
    assert.equal(new URL(url).hostname, "generativelanguage.googleapis.com");
    return Response.json({
      candidates: [
        {
          finishReason: "STOP",
          content: { parts: [{ text: JSON.stringify(result) }] },
        },
      ],
    });
  });
  const server = app.listen(0, "127.0.0.1");
  await require("node:events").once(server, "listening");
  t.after(() => server.close());
  const root =
    "http://127.0.0.1:" + server.address().port + "/hisaabmateapp/us-central1/";
  const call = (method, body, type) =>
    localFetch(root + method, {
      method: "POST",
      body,
      headers: { authorization: "Bearer fixture", "content-type": type },
    });
  const first = await call(
    "voiceTranscript",
    Buffer.alloc(32000),
    "application/octet-stream",
  );
  assert.equal(first.status, 200);
  assert.deepEqual(await first.json(), { text });
  const second = await call(
    "interpretEntry",
    JSON.stringify({ text }),
    "application/json",
  );
  assert.equal(second.status, 200);
  assert.deepEqual(await second.json(), result);
  const status = await call(
    "assistantStatus",
    JSON.stringify({ check: true }),
    "application/json",
  );
  assert.equal(status.status, 200);
  assert.deepEqual(await status.json(), { voice: true });
  const extra = await call(
    "interpretEntry",
    JSON.stringify({ text, history: [] }),
    "application/json",
  );
  assert.equal(extra.status, 400);
  const invalid = await call(
    "voiceTranscript",
    Buffer.alloc(3),
    "application/octet-stream",
  );
  assert.equal(invalid.status, 400);
});
