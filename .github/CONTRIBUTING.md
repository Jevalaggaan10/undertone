# Contributing

**Wrong formatting?** Add a line to [spec/behaviour.txt](../spec/behaviour.txt): what you said, `=>`, what should have been typed. That is a complete contribution. The tests run every line, so it stays failing until someone fixes it. No Swift needed.

```bash
swift run undertone-cli spec
```

**Changing code?** `swift test` has to pass. `Sources/UndertoneCore` holds the logic and has no UI. Rules must never add words the speaker did not say.

**Privacy rules:** nothing may leave the Mac without the user setting it up, and no analytics. Do not attach recordings or dictated text to issues unless they are your own and you are happy for them to be public.
