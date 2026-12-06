// Supabase Edge Function (Deno): SarYay keyboard (iPhone) -> this function -> Gemini API.
// One endpoint for all tools, so clients stay simple and the Gemini key stays on the server.
//
// Request JSON:
//   { "task": "improve" | "rewrite" | "professional" | "shorten" | "translate" | "grammar", "text": "..." }
//   { "task": "suggest", "text": "<text before the cursor>" }
//   { "task": "transcribe", "lang": "en" | "my", "audio": "<base64>", "mimeType": "audio/aiff" }
// Response JSON:
//   { "result": "..." }  |  { "suggestions": ["...", ...] }  |  { "error": "..." }
//
// Secrets: GEMINI_API_KEY, APP_TOKEN, optional GEMINI_MODEL

const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const APP_TOKEN = Deno.env.get("APP_TOKEN") ?? "";
const MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.8-flash";

const OUTPUT_RULE =
  "Return only the final text. No quotation marks, no explanations, no headings, no alternative versions.";

// Writing tools work in the language of the input: Burmese stays Burmese, English stays English.
const SAME_LANGUAGE =
  "Write in the same language as the input: Burmese stays Burmese (standard Myanmar Unicode, never Zawgyi), English stays English, and mixed Burmese-English stays mixed.";
const KEEP_ALL =
  "Keep every sentence and every idea. Never drop, merge away or summarize content.";

// Translation must be complete: Gemini sometimes drops middle sentences of longer texts.
const TRANSLATE_ALL =
  "Translate the WHOLE text, sentence by sentence, from the first word to the last. Every sentence in the input must appear in the translation, in the same order, with the same line breaks. Never skip, shorten, merge or summarize anything.";

const WRITING_TASKS: Record<string, string> = {
  improve:
    `Fix grammar, spelling and punctuation and improve clarity and flow. ${SAME_LANGUAGE} ${KEEP_ALL} Keep the writer's voice and about the same length.`,
  rewrite:
    `Rewrite this text so it reads better and more naturally. You may restructure sentences. ${SAME_LANGUAGE} ${KEEP_ALL}`,
  professional:
    `Rewrite this text in a clear, polite, professional tone suitable for business messages. ${SAME_LANGUAGE} ${KEEP_ALL}`,
  shorten:
    `Shorten this text to about half its length, keeping the key meaning and the most important details. ${SAME_LANGUAGE}`,
  grammar:
    `Correct only grammar, spelling, punctuation and clearly wrong word choices. Make the smallest changes needed and do not rephrase sentences that are already correct. ${SAME_LANGUAGE} ${KEEP_ALL} If the text is already correct, return it exactly unchanged.`,
};

const SUGGEST_PROMPT = `You power the suggestion bar of a Burmese mobile keyboard.
The input is the text before the cursor. Its last word may be unfinished.
Return up to 3 continuations in standard Myanmar Unicode (never Zawgyi). Each continuation is the exact characters to APPEND after the cursor: either the rest of the unfinished word, or the next word if the last word is complete. Keep each one short (one word or a very short phrase). Never repeat text that is already written. Most likely first.
Output JSON only: {"suggestions": ["...", "...", "..."]}`;

const MYANMAR_CHARS = /[က-႟]/;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });
}

function buildInstruction(task: string, text: string, lang: string): string | null {
  if (task in WRITING_TASKS) return `${WRITING_TASKS[task]}\n${OUTPUT_RULE}`;

  if (task === "translate") {
    // Direction is decided by the text itself: Burmese in -> English out, otherwise -> Burmese.
    return MYANMAR_CHARS.test(text)
      ? `Translate this Burmese text into natural, fluent English. ${TRANSLATE_ALL}\n${OUTPUT_RULE}`
      : `Translate this text into natural, fluent Burmese written in standard Myanmar Unicode (never Zawgyi). Use everyday wording a native speaker would use, not word-for-word translation. ${TRANSLATE_ALL}\n${OUTPUT_RULE}`;
  }

  if (task === "transcribe") {
    return lang === "my"
      ? `Transcribe this speech in Burmese, written in standard Myanmar Unicode (never Zawgyi). Keep English words the speaker uses in English. Add natural punctuation (၊ ။). If there is no clear speech, return nothing.\n${OUTPUT_RULE}`
      : `Transcribe this English speech accurately with natural punctuation. If there is no clear speech, return nothing.\n${OUTPUT_RULE}`;
  }

  if (task === "suggest") return SUGGEST_PROMPT;

  return null;
}

async function callGemini(
  instruction: string,
  parts: unknown[],
  generationConfig: Record<string, unknown>,
): Promise<{ ok: true; text: string } | { ok: false; status: number }> {
  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": GEMINI_API_KEY },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: instruction }] },
        contents: [{ role: "user", parts }],
        generationConfig,
      }),
    },
  );

  if (!response.ok && response.status === 400 && "thinkingConfig" in generationConfig) {
    // This model doesn't accept the fast setting: try again without it.
    const { thinkingConfig: _, ...rest } = generationConfig;
    return callGemini(instruction, parts, rest);
  }

  if (!response.ok) {
    // Log status only, never the user's text or audio.
    console.error("gemini error", response.status);
    return { ok: false, status: response.status };
  }

  const data = await response.json();
  const text: string = (data?.candidates?.[0]?.content?.parts ?? [])
    .map((p: { text?: string }) => p.text ?? "")
    .join("")
    .trim();
  return { ok: true, text };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  if (!APP_TOKEN || req.headers.get("x-app-token") !== APP_TOKEN) {
    return json({ error: "unauthorized" }, 401);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid json" }, 400);
  }

  const task = String(body.task ?? "").toLowerCase().trim();

  const text = String(body.text ?? "").trim().slice(0, 8000);
  const lang = String(body.lang ?? "en").toLowerCase();
  const audio = String(body.audio ?? "").replace(/\s/g, "");
  const mimeType = String(body.mimeType ?? "audio/aiff");

  const instruction = buildInstruction(task, text, lang);
  if (!instruction) return json({ error: `unknown task: ${task}` }, 400);

  // --- Burmese word suggestions (keyboard) ---
  if (task === "suggest") {
    if (!text) return json({ suggestions: [] });
    const gemini = await callGemini(instruction, [{ text: text.slice(-200) }], {
      responseMimeType: "application/json",
      temperature: 0.3,
      maxOutputTokens: 512,
    });
    if (!gemini.ok) return json({ suggestions: [] }, 502);
    let suggestions: string[] = [];
    try {
      const parsed = JSON.parse(gemini.text);
      if (Array.isArray(parsed?.suggestions)) {
        suggestions = parsed.suggestions
          .filter((s: unknown): s is string => typeof s === "string" && s.trim().length > 0)
          .slice(0, 3);
      }
    } catch {
      // Model returned non-JSON; fall through with an empty list.
    }
    return json({ suggestions });
  }

  // --- Writing tools and voice ---
  let parts: unknown[];
  if (task === "transcribe") {
    if (!audio) return json({ error: "no audio" }, 400);
    parts = [{ inlineData: { mimeType, data: audio } }];
  } else {
    if (!text) return json({ error: "no text" }, 400);
    parts = [{ text }];
  }

  const gemini = await callGemini(instruction, parts, {
    temperature: task === "transcribe" || task === "grammar" ? 0 : task === "translate" ? 0.2 : 0.4,
    maxOutputTokens: 8192,
  });
  if (!gemini.ok) return json({ error: `Gemini error ${gemini.status}` }, 502);
  // Live voice sends short pieces; a piece with no speech is not an error.
  if (!gemini.text && task === "transcribe") return json({ result: "" });
  if (!gemini.text) return json({ error: "empty result" }, 502);
  return json({ result: gemini.text });
});
