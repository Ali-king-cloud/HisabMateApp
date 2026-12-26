"use strict";
// Optional paid benchmark. Accept only consented raw 16 kHz mono PCM16
// samples and references outside the project. Never print speech or secrets.
const fs = require("node:fs");
const path = require("node:path");
const { interpret, transcribe } = require("./providers");
function tokens(text) {
  return text
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
    .split(/\s+/)
    .filter(Boolean);
}
function errors(reference, actual) {
  const row = Array.from({ length: actual.length + 1 }, (_, i) => i);
  for (const word of reference) {
    let diagonal = row[0]++;
    for (let j = 1; j < row.length; j++) {
      const v = Math.min(
        row[j] + 1,
        row[j - 1] + 1,
        diagonal + Number(word !== actual[j - 1]),
      );
      diagonal = row[j];
      row[j] = v;
    }
  }
  return row.at(-1);
}
async function evaluate(manifest) {
  const entries = JSON.parse(fs.readFileSync(manifest, "utf8"));
  if (
    !entries.length ||
    entries.length > 20 ||
    !process.env.GROQ_API_KEY ||
    !process.env.GEMINI_API_KEY
  )
    throw Error("setup");
  for (const { file, reference, language, intents } of entries) {
    if (
      !["en", "ur", "auto"].includes(language) ||
      !file.endsWith(".pcm") ||
      !tokens(reference).length
    )
      throw Error("input");
    const pcm = fs.readFileSync(path.resolve(path.dirname(manifest), file));
    const t = performance.now();
    const { text } = await transcribe(pcm, language, process.env.GROQ_API_KEY);
    const middle = performance.now();
    const { result, usage } = await interpret(text, process.env.GEMINI_API_KEY);
    const expected = tokens(reference);
    const outputTokens = usage.totalTokenCount - usage.promptTokenCount;
    console.log(
      JSON.stringify({
        language,
        wer: errors(expected, tokens(text)) / expected.length,
        exactIntentSequence:
          JSON.stringify(result.transactions.map((e) => e.intent)) ===
          JSON.stringify(intents),
        groqMs: Math.round(middle - t),
        geminiMs: Math.round(performance.now() - middle),
        groqEstimatedUSD: (Math.max(10, pcm.length / 32000) * 0.04) / 3600,
        geminiEstimatedUSD:
          (usage.promptTokenCount * 0.25 + outputTokens * 1.5) / 1e6,
      }),
    );
  }
}
if (require.main === module) {
  if (process.argv[2] !== "--send-consented-audio") {
    throw Error("Explicit permission required");
  }
  evaluate(process.argv[3]).catch(() => {
    console.error("Check secrets, fixtures or provider availability.");
    process.exitCode = 1;
  });
}
module.exports = { tokens, errors };
