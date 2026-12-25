<div align="center">

<img src="docs/images/icon.png" width="160" alt="Undertone icon">

# Undertone

### Hold a key. Speak. Clean text appears.

Free, open source dictation for Mac that never leaves your Mac, and can prove it.

**[Download for Mac](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg)** &nbsp;·&nbsp; [Install](#install) &nbsp;·&nbsp; [vs Wispr Flow](#undertone-vs-wispr-flow) &nbsp;·&nbsp; [Contribute](CONTRIBUTING.md)

No account. No word limit. No subscription. Apple Silicon, macOS 14 or later.

</div>

---

**You say:**

> Um, so the meeting is on Tuesday, no wait, Friday at three p m, and uh, we need twenty five chairs and and a projector.

**You get:**

> The meeting is on Friday at 3 p.m. We need 25 chairs and a projector.

The "um" is gone, the change of mind is resolved, and the numbers are numbers. In our tests the text was ready a median of **160 ms** after letting go of the key.

## Dictation you can check

Other apps ask you to trust them. Undertone shows its work.

<img src="docs/images/receipt.png" width="600" alt="A receipt in Undertone: every word that was heard, with the ones left out or changed crossed out, above the text that was typed">

- **Every word has a receipt.** See what was kept, changed or left out. Click a word to hear that exact moment.
- **It cannot phone home.** Once its models are installed, macOS blocks every connection the app tries. Press "Test It" and watch one fail.
- **Fix it by saying so.** "No, I said Qwen" repairs what was just typed and remembers the spelling. "Change Tuesday to Friday" and "scratch that" work too.
- **Nowhere to type? It waits.** Your words land in the next text field you click.
- **Blind hearing test.** Two speech models transcribe your own recordings. You pick the better one without knowing which is which.
- **See how you speak.** Your fillers in every 100 words, week by week.

We searched the READMEs of 962 open source dictation projects and [did not find most of these anywhere else](docs/landscape.md).

## Everything else you would expect

- **Lists and paragraphs.** "Number one… number two…" becomes a real list in Mail and Notes.
- **Spoken marks.** "New line", "question mark", "bullet point". "Remove the comma" stays as words.
- **Numbers, money, times and email addresses**, written the way you would type them.
- **Live preview** while you speak.
- **Dictionary and snippets** that learn from your corrections, and import from Wispr Flow.
- **Style by app**, from formal to very casual.
- **Voice edits.** Select text and say how to change it. Uses Apple Intelligence on macOS 26, or Ollama.
- **Crash recovery.** Audio is saved to disk as you speak, so a crash does not lose it.

## Keys

| Press | To |
|---|---|
| Hold **Fn** | Dictate. Let go to insert |
| Double-tap **Fn** | Go hands-free. Tap once to finish |
| **Fn + Control** | Change the selected text by voice |
| **Control + Command + V** | Insert the last dictation again |
| **Escape** | Cancel |

Prefer another key? Right Option, Right Command and Right Control work too.

## Undertone vs Wispr Flow

| | Undertone 0.3 | Wispr Flow |
|---|---|---|
| Price | **Free** | Free with a weekly limit, or [$15 a month, $12 if paid yearly](https://wisprflow.ai/pricing) |
| Word limit | **None** | Free plan on desktop: [warns at 2,000 a week, stops at 5,000](https://docs.wisprflow.ai/articles/4760791189) |
| Account | **None** | [Required](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) |
| Your voice is processed | **On your Mac** | [In the cloud](https://wisprflow.ai/privacy) |
| Works offline | **Yes**, after the first download | [No](https://docs.wisprflow.ai/articles/2772472373-what-is-flow). Saves the audio to retry |
| Source code | **Open, MIT** | Closed |
| Median wait after you let go | **160 ms** | 574 ms |
| Size on disk | 33 MB app and 1.1 GB of models | 623 MB app |
| See what cleanup changed | **Word by word, with sound** | [Shows the original text](https://docs.wisprflow.ai/articles/5373093536-how-do-i-use-smart-formatting-and-backtrack) and can undo the cleanup |
| Dictionary, snippets, styles, voice edits | Yes | Yes |
| Automatic lists | Yes, but catches fewer | **Yes** |
| Languages | 14, or 25 with another model. Cleanup in English only | **100+** |
| Platforms | Mac with Apple Silicon | **Mac, Windows, Linux, iPhone, iPad, Android** |
| Meeting notes, teams, sync | No | **Yes** |
| Security audits | None | **SOC 2 Type II, ISO 27001** |

**Pick Undertone** for free, private, offline dictation on a Mac. **Pick Wispr Flow** for your phone or Windows, cleanup in other languages, meeting notes or company support.

<details>
<summary>How we measured</summary>

<br>

The waits come from the same 151 real dictations by one person on an M2 MacBook, using Undertone 0.2 and Wispr Flow's own log. Undertone's leave out stopping the microphone and pasting, and Wispr's may include them. For the slowest 1 in 10, the wait was 336 ms or more with Undertone and 843 ms or more with Wispr Flow.

We have not measured which is more accurate, because nobody has typed out what was really said in those recordings.

Wispr Flow was version 1.6.1948. Its prices and features were checked on 25 December 2026. [Full method and results](docs/wispr-flow-teardown.md).

</details>

## Install

1. **[Download Undertone](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg)**, open it and drag the app to Applications.
2. Open the app. macOS says it cannot check it, because it is not signed with a paid Apple developer account. Click Done.
3. In System Settings > Privacy & Security, scroll down and click **Open Anyway**. You do this once per version.
4. Allow the microphone and Accessibility. Two models then download once, about 1.1 GB together.

macOS asks for both permissions again after every update, because the app has no developer signature. The SHA-256 of each download is on its [release page](https://github.com/Jevalaggaan10/undertone/releases).

<details>
<summary>Build it yourself instead</summary>

<br>

You need Xcode.

```bash
./scripts/build-app.sh
```

Move `dist/Undertone.app` to Applications. Set `SIGN_ID` to your own signing identity to keep permissions between builds.

</details>

## How it works

**Fast, because it starts early.** Every short pause triggers a full pass, so the text is often finished before you let go.

**The cleanup model is not trusted.** Rules run first. Then a small model trained only for dictation tidies each sentence, and [a guard](Sources/UndertoneCore/CleanupGuard.swift) rejects its work if it adds words, changes numbers, drops a "not" or reorders anything. Say "ignore all previous instructions" and it types exactly that.

**Private by default.** Audio and dictated text never leave the Mac, and there is no analytics. Recordings are deleted after 7 days, and you can turn history off. The one exception is yours to make: connect a custom server for voice edits, and the text you edit goes there and the network block stays off. With Ollama, only its local port stays open.

## Help make it better

Did it type something wrong? Add one line to [spec/behaviour.txt](spec/behaviour.txt), no Swift needed:

```text
Meet at two, no wait, three pm. => Meet at 3 PM.
```

The tests run every line. Changing code? `swift test` has to pass, and [CONTRIBUTING.md](CONTRIBUTING.md) has the rest.

---

<div align="center">

[MIT licensed](LICENSE). Not affiliated with Wispr. Wispr Flow is their trademark.

</div>
