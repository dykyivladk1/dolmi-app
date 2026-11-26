# Dolmi

A live interpreter for iPhone. It listens to the person talking to you and speaks the translation into your
headphones while they are still talking.

- Hears more than 70 languages and recognises the language by itself.
- Speaks 13: Russian, English, German, Spanish, French, Italian, Portuguese, Chinese, Japanese, Korean, Hindi,
  Indonesian and Vietnamese. You pick one on the main screen.
- Shows the translation as text, and optionally the original next to it.
- **Suggestion mode** (optional): describe the conversation beforehand ("I want to buy a winter jacket, size M, up to
  80 euros") and the app suggests what to say next in the other person's language, with the pronunciation written in
  your letters and the meaning in your language. Without it the app only translates.
- A liquid orb is the start button. It breathes, speeds up while connecting or thinking, deforms with the voice and
  turns gold while you speak. If it cannot be drawn, or with Reduce Motion on, a simple orb is shown.
- Is built to keep translating with the screen locked.

Built with SwiftUI, Metal, OpenAI's `gpt-realtime-translate` and, for the suggestions, `gpt-6-luna`. The app's
interface is in Russian and it appears on the home screen as «Переводчик».

## Requirements

- iPhone with iOS 17 or later, and an internet connection (a slow one adds a lot of delay)
- A Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An OpenAI API key. Translation costs about $0.034 per minute (about $2 per hour). Suggestion mode and showing the
  original text add speech recognition, about $0.017 per minute; the suggestions themselves cost very little.

## Install

In `project.yml`, set `DEVELOPMENT_TEAM` (and, if Xcode asks for it, `PRODUCT_BUNDLE_IDENTIFIER`) to your own.
Then, with the iPhone connected and unlocked:

```bash
xcodegen generate
xcodebuild -project Dolmetscher.xcodeproj -scheme Dolmetscher -destination 'generic/platform=iOS' \
  -derivedDataPath build -allowProvisioningUpdates build
xcrun devicectl device install app --device "<your iPhone's name>" \
  build/Build/Products/Debug-iphoneos/Dolmetscher.app
```

On the iPhone, turn on Developer Mode (Settings → Privacy & Security) and trust your developer profile
(Settings → General → VPN & Device Management) if asked. With a free Apple developer account the app stops opening
after 7 days; install it again with the same commands.

## Use

1. Paste your OpenAI key in the app's settings. It is stored only in the iPhone's keychain.
2. Choose the language to translate into.
3. For suggestions, switch to «С подсказками», choose the other person's language and describe the conversation.
   Otherwise stay on «Только перевод» (translation only).
4. Put your headphones in, tap the orb and hold the iPhone near the speaker.
5. Tap the orb again to stop; the last sentence is still finished. The app also stops by itself after an hour.

In suggestion mode the first sentences appear right away. New ones follow when the other person pauses, and
«Другие варианты» asks for different ones. Say something in your own language, such as "ask whether they take cards",
to get it in theirs. Your notes and the recognised speech are sent to OpenAI.

The app does not recognise voices. It assumes you are speaking when it hears your language or a suggested sentence,
which needs suggestion mode or «Показывать оригинал» (show the original). When you speak the other language
yourself, you also hear it translated back.

Speech that is already in the chosen language may produce no output. By default the iPhone's microphone listens,
which picks up the other person better; the settings let you use the headphones' microphone instead.

## Test without a phone

`tools/check` sends a recording through the app's translation client from the Mac:

```bash
say -v Thomas -o french.wav --data-format=LEI16@24000 "Bonjour, comment allez-vous ?"
swiftc -o check Sources/TranslationClient.swift tools/check/main.swift
OPENAI_API_KEY=sk-... ./check french.wav translation.pcm en
```

The last argument is the language to translate into. The run costs a few cents.
