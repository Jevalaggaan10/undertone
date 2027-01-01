<div align="center">

<img src="docs/images/icon.png" width="150" alt="Undertone icon">

# Undertone

Free, open source dictation for Mac.<br>
Hold a key, speak, and clean text appears.

[![Download](https://img.shields.io/badge/Download-for_Mac-2ea879?style=flat-square)](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg)
[![Release](https://img.shields.io/github/v/release/Jevalaggaan10/undertone?style=flat-square&label=Release)](https://github.com/Jevalaggaan10/undertone/releases/latest)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-555?style=flat-square)
[![MIT license](https://img.shields.io/badge/License-MIT-555?style=flat-square)](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/receipt-dark.png">
  <img src="docs/images/receipt-light.png" width="640" alt="Every word you said, with the ones Undertone left out crossed out, above the text it typed">
</picture>

</div>

## Features

- **Private.** Runs on your Mac. Once set up, macOS blocks its network access, and a button lets you test that.
- **Fast.** Text is ready about 160 ms after you let go.
- **Clean.** Drops "um", follows "no wait, Friday", and formats numbers, lists and paragraphs.
- **Checkable.** See every word it kept or left out, and click one to hear it.
- **Learns names.** Say "no, I said Uni Saarland" and it corrects the text, then recognises the name by sound next time.
- **Knows code.** Writes `kubectl`, `useEffect` and `iter` instead of "cube control", "use effect" and "ether", and picks up names like `fetchUserProfile` from the code on your screen. They are read on your Mac and forgotten after each dictation.
- **Writes maths.** "n plus 1 to the power of 2n" becomes (n + 1)²ⁿ, or LaTeX in Overleaf. Your pauses show where the brackets go. If a formula can be read two ways, your words stay as they are.
- **Learns from corrections.** Fix a word after dictating and Undertone remembers it, together with how you say it. The next dictation already uses it. Then it is tried on your earlier recordings, and dropped if anything else would change.
- **Speaks Denglisch.** Catches German words like Anmeldung or Krankenkasse inside English sentences.
- **Yours.** Dictionary, snippets and a writing style for each app.

## Undertone vs Wispr Flow

| | Undertone | Wispr Flow |
|---|---|---|
| Price | **Free** | [$15 a month](https://wisprflow.ai/pricing), or free with a weekly limit |
| Word limit | **None** | [5,000 a week](https://docs.wisprflow.ai/articles/4760791189) on the free desktop plan |
| Account | **None** | [Required](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) |
| Your voice | **Stays on your Mac** | [Sent to the cloud](https://wisprflow.ai/privacy) |
| Offline | **Yes** | [No](https://docs.wisprflow.ai/articles/2772472373-what-is-flow) |
| Median wait | **160 ms** | 574 ms |
| Source | **Open** | Closed |

<sub>Waits are from the same 151 dictations.</sub>

## Install

1. [Download Undertone](https://github.com/Jevalaggaan10/undertone/releases/latest/download/Undertone.dmg) and drag it to Applications. It needs an Apple Silicon Mac.
2. Open it. macOS will warn you, because the app is not signed with a paid Apple account. Go to **System Settings > Privacy & Security** and click **Open Anyway**.
3. Allow the microphone and Accessibility. Its models (1.1 GB) download once.

Or build it with Xcode: `./scripts/build-app.sh`

## Use

| Key | Action |
|---|---|
| Hold **Fn** | Dictate |
| Double-tap **Fn** | Dictate hands-free, tap to finish |
| **Fn + Control** | Change selected text by voice |
| **Escape** | Cancel |

## Contributing

Typed something wrong? Add one line to [spec/behaviour.txt](spec/behaviour.txt). No Swift needed. See [CONTRIBUTING](.github/CONTRIBUTING.md).

## License

[MIT](LICENSE)
