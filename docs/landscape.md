# What other open source dictation apps do

On 25 December 2026 we searched GitHub with 22 queries, added well-known projects by hand and downloaded the README of every result: 1,119 repositories, of which 962 are dictation projects with a real README. We then searched those texts for features and read the matches for the rare ones by hand.

A README does not list everything an app does, and keyword search misses unusual wording. Read "none found" as "nobody describes it", not as proof that it does not exist.

## Nearly everyone has the same list

| Feature | Share of 962 READMEs |
|---|---|
| Works offline | 72% |
| Hold a key to talk | 59% |
| Cleanup with a language model | 47% |
| History | 47% |
| Custom dictionary | 30% |
| Translation | 27% |
| Screen context | 23% |
| Coding agents | 18% |
| Live preview | 17% |
| Meeting notes | 14% |
| Style per app | 12% |

These are keyword counts, so they are rough.

## What we could not find elsewhere

| Undertone feature | What we found |
|---|---|
| Network cut off by the kernel, with a button to test it | None. One project uses a no-network sandbox in its tests |
| Click a spoken word to hear it, with removed words shown | None. One plays a whole recording per commit |
| Text waits for your next click when there is nowhere to type | None |
| Blind test of speech models on your own recordings | A few let you benchmark on your voice. None found that hide the model and let you judge |
| Filler rate and speech habits over time | None. Several show words per minute |

Fixing just-typed text by voice exists in a few small projects, including [VoxScribe](https://github.com/ahmedhmam1994/voxscribe-ai-voice-dictation) and [Plainsay](https://github.com/conrader/plainsay). We found none that also learns the spelling from it.

## What people ask for

The most-wanted open issues in Handy, FluidVoice, VoiceInk, OpenWhispr, Epicenter, Hex, FreeFlow and Amical, sorted by votes:

- **Pasting the clipboard instead of the words**, Handy's most discussed bug, with 94 comments. Undertone waits until the other app has finished reading before it restores the clipboard.
- **First words lost** because recording starts late: VoiceInk, Amical and FreeFlow. Undertone shows "Starting" until audio really arrives, but does not record before the key is pressed.
- **Knowing who is speaking**, the top request in FluidVoice. Not in Undertone.
- **Language following the keyboard layout:** Handy, VoiceInk and OpenWhispr. Not in Undertone.
- **Dictated questions being answered instead of typed:** FluidVoice and others. See `CleanupGuard.swift`.
