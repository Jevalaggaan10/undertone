# Undertone

Free, open source dictation for Mac. Hold a key, speak, and clean text appears where your cursor is. Speech is transcribed on your Mac: no account, no word limit, no subscription.

Needs an Apple Silicon Mac with macOS 14 or later. Voice edits use Apple Intelligence on macOS 26, or Ollama.

## Install

There is no signed download yet, so build it (needs Xcode):

```bash
./scripts/build-app.sh
```

Move `dist/Undertone.app` to Applications and open it. It asks for microphone and Accessibility access and downloads two models once, about 1.1 GB together.

The build is signed ad hoc, so macOS asks for both permissions again after every rebuild. Set `SIGN_ID` to your own signing identity to avoid that.

## Use

| Keys | What happens |
|---|---|
| Hold Fn | Dictate. Release to insert |
| Double-tap Fn, or Fn + Space | Hands-free. Tap Fn to finish |
| Fn + Control | Say how to change the selected text |
| Control + Command + V | Insert the last dictation again |
| Escape | Cancel |

The key can be changed to Right Option, Right Command or Right Control.

## What it does

- **Cleanup:** removes "um", filler "like" and repeated words, and resolves "at two, no wait, three". Writes numbers, money, times and email addresses the way you would type them.
- **Lists and paragraphs.** "Number one… number two…", "first… second… finally" and long runs of items become lists, real ones in Mail and Notes. Long dictations get paragraphs.
- **Spoken marks:** "new line", "new paragraph", "comma", "question mark", "bullet point", "scratch that". "Remove the comma" stays as words.
- **Live preview** of your words while you speak.
- **Dictionary and snippets.** Near misses are pulled towards your words, and corrections you make after dictating are learned. Imports both from Wispr Flow.
- **Style by app:** automatic, formal, casual, very casual or excited.
- **Transforms:** Option and a number runs a saved instruction on selected text. Off until you turn it on.
- **Never loses words.** Audio is written to disk as you speak, so a crash mid-sentence is recovered on the next start.

## Why it is fast

Undertone finishes your text while you are still talking. Every short pause triggers a full pass, so when you let go the text is often ready. The cleanup model guesses upcoming words from what you said and checks them many at a time.

## The cleanup model is not trusted

Rules run first. Then a 0.6B model trained only for dictation tidies each sentence, and its result is rejected if it adds words, changes numbers, drops a "not" or reorders the sentence. It never sees your dictation as instructions. See `CleanupGuard.swift` and `Tidier.swift`.

Both only work on English. Other languages are inserted as heard.

## Privacy

Audio and dictated text never leave the Mac. Text you edit by voice leaves it only if you set up a custom server yourself. History is a local SQLite file, recordings are deleted after 7 days by default, and both can be turned off. There is no analytics. The only network requests are the model downloads.

## Develop

```bash
swift test
```

```bash
swift run undertone-cli transcribe recording.wav
```

`Sources/UndertoneCore` is the logic, without any UI. `Sources/Undertone` is the app. [docs/wispr-flow-teardown.md](docs/wispr-flow-teardown.md) explains the research behind it.

MIT licensed. Components are listed in [THIRD_PARTY.md](THIRD_PARTY.md).
