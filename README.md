# SarYay — Burmese + English AI keyboard for iPhone

SarYay (စာရေး) is an open-source iPhone keyboard for **Burmese (Myanmar Unicode)** and **English**,
with AI writing tools and voice typing powered by Google Gemini.

> မြန်မာ developer များအတွက် လမ်းညွှန်ကို [အောက်တွင်](#မြန်မာဘာသာ-လမ်းညွှန်) ဖတ်ပါ။

## Features

- **Two keyboards in one app:** "SarYay – English" and "SarYay – မြန်မာ". Switch with the 🌐 key.
- **Burmese typing done right:** standard Myanmar Unicode (never Zawgyi), with automatic visual-order fixing (type ေ first and it lands in the right place), word suggestions, and double-space for `။`.
- **English typing:** autocorrect, suggestions, auto-capitalisation, caps lock, double-space for `.`, and **slide-to-type** (swipe across letters).
- **AI tools (Gemini):** Improve, Rewrite, Professional, Shorten, Grammar fix, and Translate (Burmese ⇄ English, chosen automatically).
- **Voice typing:** English uses Apple's on-device speech recognition. Burmese uses Gemini, sent phrase by phrase so text appears while you speak. Failed recordings are kept so you can retry.
- **Quality of life:** clipboard history, emoji panel, space-bar cursor slide, swipe down to hide the keyboard, key sounds and haptics.
- **Privacy:** AI stays off until the user agrees on a consent screen. Your Gemini key lives only on your server, never in the app.

## How it works

```
iPhone keyboard ──HTTPS + x-app-token──▶ Supabase Edge Function (su-write) ──▶ Gemini API
      ▲                                              (holds GEMINI_API_KEY)
      │ App Group (shared storage) + Darwin notifications
SarYay app — records voice (keyboards cannot use the microphone on iOS)
```

| Folder | What it is |
|---|---|
| `App/` | The container app: setup guide, voice recorder, clipboard, settings, AI consent screen |
| `KeyboardExtension/` | The keyboard (one codebase, built twice: English and Burmese) |
| `Shared/` | Code used by the app and both keyboards (config, settings, voice bridge, clipboard) |
| `supabase/functions/su-write/` | The server: one Edge Function for all AI tasks |
| `tools/` | `setup.py` (your private config + Xcode project) and `make_pbxproj.py` |

## What you need

- A Mac with **Xcode** (recent version) and an iPhone. A free Apple ID works for your own phone; App Store release needs the Apple Developer Program.
- A **Gemini API key** — free from [Google AI Studio](https://aistudio.google.com/apikey).
- A free **Supabase** account and the [Supabase CLI](https://supabase.com/docs/guides/cli).
- Python 3 (already on macOS).

## Setup

### 1. Get the code

Download **SarYay-v1.0.zip** from the [latest release](https://github.com/SuPhoneMo/SarYay/releases/latest) and unzip it, or clone with git:

```bash
git clone https://github.com/SuPhoneMo/SarYay.git
cd SarYay
```

### 2. Deploy the server (Supabase Edge Function)

1. Create a new project at [supabase.com](https://supabase.com). Use a **separate project** just for this keyboard — don't mix it with business data.
2. Copy its **project ref** (the `xxxx` in `https://xxxx.supabase.co`).
3. Make a long random password for the app (this is your `APP_TOKEN`):
   ```bash
   python3 -c "import secrets; print(secrets.token_urlsafe(32))"
   ```
4. Save your secrets and deploy:
   ```bash
   supabase login
   supabase secrets set --project-ref <ref> GEMINI_API_KEY=<your-gemini-key> APP_TOKEN=<your-app-token>
   supabase functions deploy su-write --project-ref <ref> --no-verify-jwt
   ```
   Optional: `GEMINI_MODEL=<model name>` to use a different Gemini model than the default in `index.ts`.
5. Test it:
   ```bash
   curl -s https://<ref>.supabase.co/functions/v1/su-write \
     -H "Content-Type: application/json" -H "x-app-token: <your-app-token>" \
     -d '{"task":"translate","text":"Good morning"}'
   ```
   You should get `{"result":"မင်္ဂလာနံနက်ခင်းပါ"}` or similar.

### 3. Create your private config and Xcode project

```bash
python3 tools/setup.py
```

It asks for:

- **Apple Team ID**: Xcode → Settings → Accounts → your team. You can leave it empty and choose the team in Xcode later.
- **Bundle id**: something unique to you, e.g. `com.yourname.saryay`. The keyboards become `.Keyboard` and `.KeyboardMY`, and the App Group becomes `group.com.yourname.saryay`.
- **Edge Function URL**: `https://<ref>.supabase.co/functions/v1/su-write`
- **APP_TOKEN**: the same value you saved in Supabase.

This writes `Shared/Config.swift`, the two `.entitlements` files and `BurmeseAI.xcodeproj`. All of them are in `.gitignore`, so your token and ids never get committed.

### 4. Build and install

1. Open `BurmeseAI.xcodeproj`.
2. For each of the 3 targets (**BurmeseAI**, **BurmeseAIKeyboard**, **BurmeseAIKeyboardMY**) → *Signing & Capabilities*: check your team and that **App Groups** shows `group.<your bundle id>` ticked. If Xcode says the group doesn't exist, press ↻ or + to register it.
3. Choose your iPhone at the top and press **Run ▶**. (The Release scheme is used so typing is fast.)
4. On the iPhone, if asked: Settings → General → VPN & Device Management → trust your developer certificate. Turn on **Developer Mode** if iOS asks.

### 5. Turn on the keyboards

On the iPhone: **Settings → General → Keyboard → Keyboards → Add New Keyboard → SarYay**. Add both **SarYay – English** and **SarYay – မြန်မာ**, then tap each one and turn on **Allow Full Access** (needed for AI, voice and clipboard; without it the keyboards still type).

Open the SarYay app once and agree on the AI consent screen.

### 6. Voice typing

iOS does not let keyboards use the microphone, so the SarYay **app** records and the keyboard receives the text:

1. Tap 🎤 on the keyboard. The first time, it opens SarYay; allow Microphone (and Speech Recognition for English).
2. Press **Start** in the app's Voice tab, then swipe back to your chat app. The orange dot in the status bar means it's listening.
3. Speak; text appears in the keyboard. Tap 🎤 again to stop.

## Offline voice: Whisper vs Gemini

You **can** make Burmese voice typing work offline by running OpenAI's **Whisper** on the iPhone, for example with [WhisperKit](https://github.com/argmaxinc/WhisperKit) (Core ML, on-device). Whisper supports Burmese (`my`).

This project uses **Gemini instead because the Burmese quality is much better**. Whisper's accuracy for Burmese is much lower than for major languages (more wrong words and misspellings), while Gemini handles everyday Burmese and mixed Burmese–English speech well.

If you want to try offline Whisper:

- Run it in the **app** (`App/VoiceEngine.swift`), not the keyboard. Keyboard extensions have a small memory limit and no microphone.
- Larger models give better Burmese but are big downloads (roughly 0.6–1.5 GB) and slower on older iPhones. Small models fit easily but Burmese accuracy drops a lot.
- A good design is a setting: *Offline (Whisper)* vs *Best quality (Gemini)*, with Gemini as the default.
- English already works offline through Apple's speech recogniser.

## Server API

`POST /functions/v1/su-write` with header `x-app-token: <APP_TOKEN>`.

| Request body | Response |
|---|---|
| `{"task":"improve"\|"rewrite"\|"professional"\|"shorten"\|"grammar"\|"translate","text":"…"}` | `{"result":"…"}` |
| `{"task":"suggest","text":"<text before cursor>"}` (Burmese suggestions) | `{"suggestions":["…"]}` |
| `{"task":"transcribe","lang":"my"\|"en","audio":"<base64>","mimeType":"audio/aiff"}` | `{"result":"…"}` |

Errors return `{"error":"…"}` with 400, 401 (wrong token) or 502 (Gemini error). The function never logs user text or audio.

## Troubleshooting

| Problem | Fix |
|---|---|
| AI buttons say "Password mismatch" | `appToken` in `Shared/Config.swift` must equal the `APP_TOKEN` Supabase secret. |
| AI/voice do nothing | Turn on **Allow Full Access** for the keyboard, and accept the consent screen in the app. |
| Clipboard/voice results don't reach the keyboard | All 3 targets must have the same App Group, matching `appGroup` in `Config.swift`. Re-run `tools/setup.py --force`. |
| Voice hears nothing | Check the mic with Voice Memos. If that's silent too, it's the iPhone's microphone or a Bluetooth device, not the app. |
| Burmese text in the wrong order | Make sure the text field uses a Unicode font; Zawgyi fonts show Unicode text wrongly. |
| Typing feels slow | Build with the Release scheme (default) and run on the phone, not with the debugger attached. |

## App Store notes

If you publish your own build:

- **5.1.2(i):** apps that send personal data to third-party AI must ask first. The consent screen in `App/ConsentView.swift` does this — keep it.
- **4.4.1:** keyboards may not open other apps. Opening your own app for voice is a grey area; reviewers may ask about it, so explain why (keyboards cannot use the microphone).
- **3.1.1:** if you charge for AI features inside the app, use Apple In-App Purchase.
- Use your own name, icon and bundle id, and a privacy policy that says text and voice go to Google Gemini.
- See `THIRD_PARTY_NOTICES.md`: the English word list isn't licensed for commercial use.

## Contributing

Issues and pull requests are welcome, especially Burmese suggestion quality, more layouts (Shan, Mon, Karen), and offline voice. Please never commit `Shared/Config.swift` or any keys.

## License

MIT — see [LICENSE](LICENSE). The English word list has its own terms, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## မြန်မာဘာသာ လမ်းညွှန်

SarYay (စာရေး) သည် iPhone အတွက် **မြန်မာ (Unicode)** နှင့် **English** keyboard ဖြစ်ပြီး Google Gemini ဖြင့် AI စာရေးကိရိယာများနှင့် အသံဖြင့်စာရိုက်ခြင်း ပါဝင်သည်။ Open source ဖြစ်၍ မိမိဘာသာ ပြင်ဆင်အသုံးပြုနိုင်ပါသည်။

### ပါဝင်သည့်အရာများ

- မြန်မာ keyboard နှင့် English keyboard နှစ်ခု (🌐 ဖြင့် ပြောင်းနိုင်)
- Unicode သာ (Zawgyi မဟုတ်)၊ ေ ကို အရင်ရိုက်လည်း နေရာမှန်သို့ အလိုအလျောက်ရွှေ့ပေးသည်၊ space နှစ်ချက်နှိပ်လျှင် `။`
- AI ကိရိယာများ — စာပြင်ရန်၊ ပြန်ရေးရန်၊ ယဉ်ကျေးသောပုံစံ၊ အတိုချုံ့ရန်၊ သဒ္ဒါပြင်ရန်၊ မြန်မာ ⇄ English ဘာသာပြန်
- အသံဖြင့်စာရိုက်ခြင်း — မြန်မာအသံကို Gemini ဖြင့် စာပြောင်းသည်
- Clipboard မှတ်တမ်း၊ emoji၊ space bar ဆွဲ၍ cursor ရွှေ့ခြင်း

### Setup အဆင့်များ

0. **Code ရယူရန်** — [Latest release](https://github.com/SuPhoneMo/SarYay/releases/latest) မှ **SarYay-v1.0.zip** ကို download လုပ်ပြီး unzip လုပ်ပါ (သို့မဟုတ် `git clone`)။
1. **လိုအပ်သည်များ** — Mac (Xcode)၊ iPhone၊ [Google AI Studio](https://aistudio.google.com/apikey) မှ Gemini API key (အခမဲ့)၊ Supabase account (အခမဲ့) နှင့် Supabase CLI။
2. **Server တင်ရန်** — Supabase တွင် project အသစ်တစ်ခု ဖန်တီးပါ (စီးပွားရေး data ရှိသည့် project နှင့် မရောပါနှင့်)။ ထို့နောက်—
   ```bash
   python3 -c "import secrets; print(secrets.token_urlsafe(32))"   # APP_TOKEN အတွက် စကားဝှက်
   supabase login
   supabase secrets set --project-ref <ref> GEMINI_API_KEY=<key> APP_TOKEN=<token>
   supabase functions deploy su-write --project-ref <ref> --no-verify-jwt
   ```
3. **ကိုယ်ပိုင် config ပြုလုပ်ရန်** — `python3 tools/setup.py` ကို run ပါ။ Apple Team ID၊ bundle id (ဥပမာ `com.yourname.saryay`)၊ Edge Function URL နှင့် APP_TOKEN တို့ကို မေးပါမည်။ ထွက်လာသော `Shared/Config.swift` သည် `.gitignore` ထဲတွင်ရှိ၍ GitHub သို့ မရောက်ပါ။
4. **Build** — `BurmeseAI.xcodeproj` ကိုဖွင့်ပြီး target ၃ ခုစလုံး၏ *Signing & Capabilities* တွင် team နှင့် App Group (`group.<bundle id>`) မှန်ကန်ကြောင်း စစ်ပါ။ iPhone ကိုရွေးပြီး **Run ▶** နှိပ်ပါ။
5. **Keyboard ဖွင့်ရန်** — iPhone Settings → General → Keyboard → Keyboards → Add New Keyboard → **SarYay** (English နှင့် မြန်မာ နှစ်ခုလုံး ထည့်ပါ)။ ထို့နောက် တစ်ခုချင်းစီကိုနှိပ်ပြီး **Allow Full Access** ဖွင့်ပါ။ SarYay app ကိုဖွင့်ပြီး AI သဘောတူညီချက်ကို လက်ခံပါ။
6. **အသံဖြင့်ရိုက်ရန်** — iOS က keyboard များကို microphone သုံးခွင့်မပေးသောကြောင့် SarYay app က အသံဖမ်းပြီး keyboard သို့ စာပို့ပေးသည်။ 🎤 နှိပ် → app ထဲတွင် Start → chat app သို့ ပြန်သွား → ပြောပါ။ Status bar တွင် လိမ္မော်ရောင်အစက် ပေါ်နေလျှင် နားထောင်နေသည်။

### Offline (Whisper) နှင့် Gemini

မြန်မာအသံကို internet မလိုဘဲ (offline) စာပြောင်းချင်လျှင် OpenAI ၏ **Whisper** ကို iPhone ပေါ်တွင် တိုက်ရိုက် run နိုင်ပါသည် ([WhisperKit](https://github.com/argmaxinc/WhisperKit) ဖြင့်)။ Whisper သည် မြန်မာဘာသာကို ထောက်ပံ့ပါသည်။

သို့သော် ဤ project တွင် **Gemini ကို သုံးထားသည်မှာ မြန်မာစာ အရည်အသွေး ပိုကောင်းသောကြောင့်** ဖြစ်သည်။ Whisper ၏ မြန်မာစာတွင် စကားလုံးမှားနှင့် စာလုံးပေါင်းမှား များစွာ ပါတတ်ပြီး Gemini က နေ့စဉ်ပြောဆိုသော မြန်မာစကားနှင့် မြန်မာ–English ရောပြောသည်ကိုပါ ကောင်းစွာ နားလည်ပါသည်။

Whisper စမ်းချင်လျှင်—
- Keyboard ထဲတွင်မဟုတ်ဘဲ **app** (`App/VoiceEngine.swift`) ထဲတွင် run ပါ (keyboard တွင် memory နည်းပြီး mic မရှိ)။
- Model ကြီးလေ မြန်မာစာ ပိုမှန်လေဖြစ်သော်လည်း download အရွယ် (ခန့်မှန်း 0.6–1.5 GB) ကြီးပြီး iPhone အဟောင်းများတွင် နှေးပါသည်။
- Setting တစ်ခုအဖြစ် *Offline (Whisper)* နှင့် *အရည်အသွေးအကောင်းဆုံး (Gemini)* ရွေးခိုင်းပြီး Gemini ကို default ထားရန် အကြံပြုပါသည်။

### အရေးကြီးသတိပေးချက်

- `Shared/Config.swift`၊ API key သို့မဟုတ် APP_TOKEN ကို GitHub သို့ ဘယ်တော့မှ commit မလုပ်ပါနှင့်။
- App Store သို့ တင်မည်ဆိုလျှင် ကိုယ်ပိုင်အမည်၊ icon၊ bundle id နှင့် privacy policy သုံးပါ။ AI consent screen ကို မဖြုတ်ပါနှင့် (Apple guideline 5.1.2)။
- English word list (`words_en.txt`) သည် စီးပွားရေးအတွက် အသုံးပြုခွင့် မရှိပါ — `THIRD_PARTY_NOTICES.md` ကိုကြည့်ပါ။

မေးခွန်းများ၊ ပြင်ဆင်ချက်များကို GitHub Issues / Pull Requests မှတစ်ဆင့် ပေးပို့နိုင်ပါသည်။ 🙏
