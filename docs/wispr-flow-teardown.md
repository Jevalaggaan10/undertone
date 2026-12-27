# How Wispr Flow works, and what Undertone does differently

Based on Wispr Flow 1.6.1948 for macOS, examined in December 2026: its bundle layout, linked system APIs, local database schema and log strings, plus public sources. No code, prompts, artwork or models were copied.

## Architecture

| Part | What it is |
|---|---|
| Shell | Electron. The app is 623 MB on disk. The main script is 12 MB, and the dashboard, status bar, context menu and scratchpad are separate renderers |
| Helper | A Swift app, "Wispr Flow Companion", handles the hotkey, Accessibility, clipboard and screen capture |
| Speech | Runs on Wispr's servers. Audio is Opus-encoded and streamed over a WebSocket |
| Cleanup | Runs on servers. A Baseten case study describes fine-tuned Llama models |
| Storage | Local SQLite through Sequelize, with 197 migrations since May 2024 |
| Telemetry | Endpoints for PostHog, Segment, Sentry and Datadog appear in the bundle |

Wispr [describes](https://wisprflow.ai/post/technical-challenges) a 700 ms budget: under 200 ms for speech, under 200 ms for the language model, up to 200 ms for the network. Its own speech model, [Canto](https://wisprflow.ai/canto-1-results), replaced several recognisers run in parallel in September 2026.

## Techniques worth knowing

- **Clipboard insertion.** Text is offered through a lazy pasteboard provider. When the target app asks for the data, the paste worked. If nobody asks, it failed. The old clipboard is then restored. Undertone uses the same system feature, written from scratch.
- **Learning from edits.** After inserting, it watches the text field to see what the user changes. The schema records edit distance and correction counts.
- **Context.** The schema has columns for text box contents, Accessibility text and HTML, the page address and a screenshot. In the install examined, the screenshot, Accessibility and text box columns were all empty, so what is collected depends on settings.
- **Fallbacks.** Separate columns track a second recogniser and a second formatter for each dictation.

## How Wispr formats text

Learned from 898 before-and-after pairs in one user's own local history, and from Wispr's help pages. Rules were written from half of the pairs and checked on the other half. No model was trained on Wispr's output.

| Behaviour | What the pairs show | Undertone |
|---|---|---|
| Sentence openers | "So" dropped 77% of the time, "And" 82%, "Like" 97%. "Okay," kept 75% | Same |
| "Like" as filler | About two thirds removed. "Like this" and "something like" always stay | Same |
| Numbers | Most become digits, and "one" stays a word when it is a pronoun | Same |
| Lists | 17 of 898, stored as HTML. Triggered by counting words, repeated openings and long runs | Clear cues only |
| Paragraphs | None under 60 words, nearly always above 110, about 58 words each | Same |
| Slang | "Gonna" always becomes "going to" | Same |
| Code | Variable names go in backticks | No |

## Features and where Undertone stands

| Feature | Wispr Flow | Undertone 0.3 |
|---|---|---|
| Price | Free up to a weekly limit, then $15 a month, or $12 paid yearly | Free, no limit |
| Works offline | No. Saves the audio to retry | Yes |
| Account | Required | None |
| Source code | Closed | Open, MIT |
| Security audits | SOC 2 Type II, ISO 27001 | None |
| Hold to talk, hands-free, cancel | Yes | Yes |
| Filler removal, self-correction, lists | Yes | Yes. Finds fewer of the lists nobody asked for |
| Dictionary, snippets, learned words | Yes | Yes, with import |
| Style per app | Yes | Yes |
| Edit selected text by voice, saved transforms | Yes | Yes |
| Live words while speaking | Not seen in the bundle or docs | Yes |
| Languages | 100+ | 14, or 25 European with another model. Cleanup is full in English, basic in German, none in others |
| Meeting notes, calendar, teams, sync | Yes | No |
| Windows, Linux, iPhone, iPad, Android | Yes | No, Mac only |

The free plan [warns at 2,000 words a week and stops at 5,000](https://docs.wisprflow.ai/articles/4760791189) on desktop.

## Measurements

MacBook with M2 and 16 GB, macOS 26.5, one speaker, mostly British English. Recordings were played through the live path as if spoken, with pauses at their real length.

Wait after releasing the key, 151 real dictations:

| | Median | 90th percentile | 99th percentile |
|---|---|---|---|
| Undertone 0.2 | 160 ms | 336 ms | 786 ms |
| Wispr Flow, as it logged itself for the same clips | 574 ms | 843 ms | 1275 ms |

Undertone's figure leaves out stopping the microphone and pasting. Wispr's may include them. In all 151, live transcription kept the end of every dictation. Which app is more accurate was not measured, because nobody has typed out what was really said in those recordings.

Speech models:

| Model | Word errors, 250 LibriSpeech test-other clips | Difference from Wispr's transcript, 101 dictations | Median time |
|---|---|---|---|
| Cohere Transcribe 2.0 Nano (default) | 4.14% | 4.70% | 128 ms and 156 ms |
| Parakeet Ultra | 4.73% | 5.97% | 53 ms and 65 ms |

Names, 60 of them read by six computer voices with American, English, Irish, Indian and German accents, 360 clips, version 0.3.1:

| | Name spelled correctly |
|---|---|
| Not in the dictionary | 173 (48%) |
| In the dictionary | 281 (78%) |

The matching was adjusted on half of the names. On the other half it went from 102 to 145 of 180. With all 60 names saved, 9 of 898 real dictations changed, and each change looked like a name that had been misheard. Names that sound nothing like their spelling, such as Nguyen or Niamh, are still often missed.

German words inside English sentences, 40 sentences in five computer voices, 200 clips, version 0.3.2. The rules were adjusted on half of the sentences. This is the other half:

| | Before | With the German word check |
|---|---|---|
| One speaker switching between English and German pronunciation | 20 of 69 | 39 of 69 |
| Indian English voice reading everything | 1 of 23 | 9 of 23 |
| German voice reading everything | 20 of 23 | 21 of 23 |

Only about 800 listed words and the user's dictionary are found this way; other German words come out no better than before. Of 260 real, almost purely English dictations, 2 changed: one name was corrected and one misheard word became a different wrong word. The check adds about 100 ms to the median wait (207 to 304 ms on 31 real dictations, on battery). It is on by default only when German is among the Mac's languages. Wispr Flow was not tested on these clips.

Formatting, starting from Wispr's own raw transcripts, share of words that differ from Wispr's final text:

| | Half used to write the rules | Unseen half |
|---|---|---|
| Unformatted | 13.5% | 12.7% |
| Undertone 0.2 | 9.3% | 8.9% |

Wispr made 17 lists in these pairs. Undertone made 5 of them and none that Wispr did not.

Cleanup models on 60 of the harder dictations, after the rules: Whispy Cleanup v2 11.3% different at a median 148 ms, OpenWhispr Text Edit 0.8B 11.4% at 221 ms, Muesli v15 0.8B 11.8% at 201 ms.

Memory: 49 MB with the speech model, 261 MB with the cleanup model loaded, 143 MB after it is freed. The app is 33 MB, and the two models take about 1.1 GB on disk.

## Other open source options

[Handy](https://github.com/cjpais/Handy) (MIT) covers Windows and Linux. [VoiceInk](https://tryvoiceink.com) and [FluidVoice](https://github.com/altic-dev/FluidVoice) (both GPLv3) are mature Mac apps. OpenWhispr (MIT) is cross-platform. None of their code is used here. They were compared from public descriptions, not tested.

Undertone is not affiliated with Wispr. Wispr Flow is their trademark. Its prices and features were checked on 25 December 2026.
