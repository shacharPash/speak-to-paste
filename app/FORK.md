# OpenSuperWhisper HE-EN

A small fork of [OpenSuperWhisper](https://github.com/Starmel/OpenSuperWhisper) 0.1.0 by
Vyacheslav Kornienko (Starmel), released under the MIT license. All credit for the app goes
to the upstream project. This fork changes one behavior and nothing else.

## What it changes

Hebrew fine-tunes of Whisper, such as the ivrit.ai models, always detect Hebrew, so English
dictation in auto mode comes out as Hebrew transliteration. This fork adds a Hebrew/English
check before each dictation when the language setting is **auto**:

| Detection (standard large-v3-turbo) | Transcribed by | Language |
| --- | --- | --- |
| English is more likely than Hebrew and at least 0.4 | standard large-v3-turbo | `en` |
| Hebrew is more likely than English and at least 0.5 | the model selected in the app | `he` |
| Anything else, or detection unavailable | the model selected in the app | auto (as upstream) |

- A fixed language (anything other than auto) behaves exactly as upstream.
- If the detection model is missing or fails to load, every dictation runs exactly as upstream.
- Hebrew text is unchanged: forcing `he` on the selected model gives the same text as upstream
  auto mode, and skips the model's own detection pass.

## Detection model

`ggml-large-v3-turbo-q8_0.bin` from
[ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp), 874,188,075 bytes,
sha256 `317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1`, placed at:

```
~/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en/language-id/ggml-large-v3-turbo-q8_0.bin
```

It is kept outside `whisper-models/` so it does not appear in the model picker. It adds about
1.2 GB of memory while the app runs (measured peak footprint: 1.3 GB for this model, 2.1 GB for
the ivrit.ai turbo model).

## Differences from upstream builds

- Bundle id `io.github.shacharpash.opensuperwhisper-he-en`, name "OpenSuperWhisper HE-EN",
  version 0.1.0.1. It has its own settings, models folder and permissions, so it can sit next
  to an upstream install. Both use the same default shortcut, so run one at a time.
- Signed with a free self-signed certificate (`Scripts/create-signing-cert.sh`), not an Apple
  Developer ID, and not notarized. Releases signed with the same certificate keep the app's
  Microphone and Accessibility permissions across updates.

## Build and test

Needs Xcode (license accepted), and Homebrew `cmake`, `rust` and `libomp`.

```bash
git submodule update --init --recursive
Scripts/create-signing-cert.sh
Scripts/build-he-en.sh
Scripts/test-he-en.sh
```

The build script writes the app, a release zip and its sha256 to `build/he-en/`. The test
script runs the routing unit tests, and the model tests when both models are present (clips
are rendered with macOS `say` into a temporary folder; no audio is stored in the repository).

Do not run the whole upstream test target on a Mac that is in use: `ClipboardUtilPasteIntegrationTests`
switches keyboard layouts, quits and opens TextEdit, overwrites the clipboard and posts keystrokes.
`Scripts/test-he-en.sh` runs only the routing tests.
