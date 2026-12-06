// ConsentView.swift  (app only)
// AIConsentView — shown once: explains that AI features send text/voice to Google Gemini.
// AI stays off until the user agrees (also good practice for App Store guideline 5.1.2).

import SwiftUI

// MARK: - AI consent

struct AIConsentView: View {
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "sparkles")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                Text("Allow AI features?")
                    .font(.largeTitle.bold())
                Text("AI ကိုသုံးမလား?")
                    .font(.title3)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 12) {
                    point("sparkles", "✨ Improve, Rewrite, Translate and the grammar check send the text you choose to **Google Gemini**.")
                    point("mic", "Burmese voice sends your recording to **Google Gemini** to turn it into text.")
                    point("text.bubble", "Burmese smart words send the last few words you typed.")
                    point("lock", "Nothing is sent while you just type. We don't keep your text or voice on our server.")
                    point("iphone", "English voice, swipe typing, emoji and clipboard stay on your iPhone.")
                }

                Text("ရွေးထားတဲ့စာ (သို့) အသံကို Google Gemini ဆီ ပို့ပြီး AI နဲ့ ပြင်/ဘာသာပြန်ပေးပါတယ်။ ရိုက်နေရုံနဲ့ ဘာမှမပို့ပါ။ Settings မှာ အချိန်မရွေး ပိတ်လို့ရပါတယ်။")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Button {
                    Account.aiConsent = true
                    onDone()
                } label: {
                    Text("Allow AI features").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    Account.aiConsent = false
                    onDone()
                } label: {
                    Text("Not now — keyboard only").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Text("You can change this any time in Settings › AI features.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
        }
    }

    private func point(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(.tint)
            Text(text)
        }
    }
}
