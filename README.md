# Undertone

Free, open source dictation for Mac that you can check. Hold a key, speak, and clean text appears where your cursor is. No account, no word limit, no subscription.

Most dictation apps ask you to trust them. Undertone shows its work:

- **It cannot phone home.** Once its models are installed, it asks macOS to refuse every connection it tries. Press "Test It" and watch it fail.
- **Every word has a receipt.** Open any dictation, see which words were kept, changed or left out, and click one to hear that moment.
- **Fix it by saying so.** "No, I said Qwen" repairs what was just typed and remembers the spelling. So do "change Tuesday to Friday" and "scratch that".
- **Nowhere to type? It waits.** Click any text field and your words land there.
- **Blind hearing test.** Two speech models transcribe your own recordings, you pick the better text without knowing which wrote it.
- **See how you speak.** Fillers in 100 words, week by week, and the phrases you lean on.

We looked at 962 other open source dictation projects and [did not find most of these anywhere else](docs/landscape.md).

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
| Say "no, I said…" | Fix what was just typed |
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

Audio and dictated text never leave the Mac. Text you edit by voice leaves it only if you set up a custom server yourself. History is a local SQLite file, recordings are deleted after 7 days by default, and both can be turned off. There is no analytics. The only network requests are the model downloads, and after those the app cuts itself off. That covers Undertone and anything it starts, not other apps. It stays online if you use a custom server, and keeps one local port open if you use Ollama.

## Develop

```bash
swift test
```

```bash
swift run undertone-cli transcribe recording.wav
```

`Sources/UndertoneCore` is the logic, without any UI. `Sources/Undertone` is the app. [docs/wispr-flow-teardown.md](docs/wispr-flow-teardown.md) explains how Wispr Flow works. To change how text is formatted, add a line to [spec/behaviour.txt](spec/behaviour.txt): see [CONTRIBUTING.md](CONTRIBUTING.md).

MIT licensed. Components are listed in [THIRD_PARTY.md](THIRD_PARTY.md).
