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

**[Download for Mac](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg)** · [How it compares with Wispr Flow](#undertone-and-wispr-flow)

Needs an Apple Silicon Mac with macOS 14 or later. Voice edits use Apple Intelligence on macOS 26, or Ollama.

## Install

**[Download Undertone for Mac](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg)** (Apple Silicon, macOS 14 or later)

1. Open the file and drag Undertone to Applications.
2. Open it. macOS says it cannot check the app, because it is not signed with a paid Apple developer account. Click Done.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Undertone. You do this once per version.
4. Allow the microphone and Accessibility. Undertone then downloads its two models once, about 1.1 GB together.

If you would rather not run an app Apple has not checked, build it yourself. It needs Xcode:

```bash
./scripts/build-app.sh
```

Then move `dist/Undertone.app` to Applications. Each [release](https://github.com/Jevalaggaan10/undertone/releases) lists the download's SHA-256.

macOS asks for both permissions again after every update or rebuild, because the app has no developer signature. Set `SIGN_ID` to your own signing identity to avoid that in your builds.

## Undertone and Wispr Flow

| | Undertone 0.3 | Wispr Flow |
|---|---|---|
| Price | Free | Free with a weekly limit, or [$15 a month, $12 if paid yearly](https://wisprflow.ai/pricing) |
| Word limit | None | Free plan on desktop: [warning at 2,000 a week, stop at 5,000](https://docs.wisprflow.ai/articles/4760791189) |
| Account | None | [Required](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) |
| Where speech becomes text | On your Mac | [Always in the cloud](https://wisprflow.ai/privacy) |
| Works without internet | Yes, after the first download | [No](https://docs.wisprflow.ai/articles/2772472373-what-is-flow). Saves the audio to retry |
| Source code | Open, MIT | Closed |
| Wait after you let go, median | **160 ms** | 574 ms |
| Wait after you let go, slowest 1 in 10 | **336 ms** or more | 843 ms or more |
| Size on disk | 33 MB app and 1.1 GB of models | 623 MB app |
| Cleanup, self-correction, lists, paragraphs | Yes, but catches fewer lists | Yes |
| Dictionary, snippets, style by app, voice edits | Yes | Yes |
| See what the cleanup changed | Word by word. Click a word to hear it | [Shows the original text](https://docs.wisprflow.ai/articles/5373093536-how-do-i-use-smart-formatting-and-backtrack) and can undo the cleanup |
| Fix text already typed by saying "No, I said…" | Yes | Not found. [Corrects you within one dictation](https://docs.wisprflow.ai/articles/5373093536-how-do-i-use-smart-formatting-and-backtrack) |
| Languages | 14, or 25 with another model. Cleanup in English only | **100+** |
| Platforms | Mac with Apple Silicon | **Mac, Windows, Linux, iPhone, iPad, Android** |
| Meeting notes, teams, sync between devices | No | **Yes** |
| Security audits | None | **SOC 2 Type II, ISO 27001** |

**Pick Wispr Flow** if you need your phone or Windows, a language other than English cleaned up, meeting notes, or company support. **Pick Undertone** if you want it free, private, offline and fast on a Mac.

About the numbers: the waits come from the same 151 real dictations by one person on an M2 MacBook, using Undertone 0.2 and Wispr Flow's own log. Undertone's leave out stopping the microphone and pasting, and Wispr's may include them. We have not measured which is more accurate, because nobody has typed out what was really said in those recordings. Wispr Flow was version 1.6.1948, and its prices and features were checked on 25 December 2026. "Not found" means we did not find it in its help pages. [Full method and results](docs/wispr-flow-teardown.md).

Undertone is not affiliated with Wispr. Wispr Flow is their trademark.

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
