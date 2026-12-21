# Speak to Paste

A small fork of [OpenSuperWhisper](https://github.com/Starmel/OpenSuperWhisper) 0.1.0 by
Vyacheslav Kornienko (Starmel), released under the MIT license. All credit for the app goes
to the upstream project. This fork adds Hebrew/English routing and a few small conveniences around it.

## What it changes

Hebrew fine-tunes of Whisper, such as the ivrit.ai models, always detect Hebrew, so English
dictation in auto mode comes out as Hebrew transliteration. This fork adds a Hebrew/English
check before each dictation when the language setting is **auto**:

| Detection (standard large-v3-turbo) | Transcribed by | Language |
| --- | --- | --- |
| English is more likely than Hebrew and at least 0.4 | standard large-v3-turbo | `en` |
| Hebrew is more likely than English and at least 0.5 | the model selected in the app | `he` |
| Anything else, or detection unavailable | the model selected in the app | auto (as upstream) |

- Hebrew is in the language list. Fixed Hebrew forces `he` on the selected model, which gives
  the same text as upstream auto mode and skips the model's own detection pass.
- Fixed English decodes with the standard large-v3-turbo model forced to `en`, because Hebrew
  fine-tunes still write some English in Hebrew script when forced to `en`. Without the
  detection model it falls back to the selected model with `en`, as upstream does.
- Any other fixed language behaves exactly as upstream.
- If the detection model is missing or fails to load, every dictation runs exactly as upstream.

## Other changes

- The menu bar menu shows the active language on a single **Language: …** row with a submenu for
  Auto (Hebrew + English), Hebrew and English; all other languages remain available in Settings.
- Copy Last Transcription in the menu bar copies the newest transcription, for a dictation that
  did not paste because no text field had focus. Always Copy to Clipboard right under it (also in
  Settings → Transcription → Output Options) keeps every transcription in the clipboard instead of
  restoring the previous clipboard after pasting, so dictations are still ready to paste even when
  no text field was focused. The line under it shows which model and language produced it.
- Each recording in the history shows the model and language that transcribed it. Click that line
  to transcribe the recording again in Hebrew or English; only the history text changes.
- The app has its own name and its own parrot icon, in the app bundle and in the menu bar. It runs as
  a menu bar agent (`LSUIElement`), so the menu bar menu opens over full-screen Spaces even when the
  main window is open.
- Every row of the menu bar menu has an icon; the row with the app's name shows the app's icon.
- Built-in vs. external microphone detection checks the CoreAudio transport type so Apple Bluetooth
  headsets (such as AirPods) are not treated as built-in defaults. Bluetooth recording checks live
  audio metering, retries when a Bluetooth HFP stream starts silent, and discards all-zero recordings
  rather than sending silence to Whisper. Microphone selection is also available in Settings.
- In-app updates (`OpenSuperWhisper/Updates/`). When it opens and once a day, the app reads `APP_VERSION`
  in the repository's `install.sh` on GitHub; that is its only network request, and **Check for Updates**
  in the menu bar menu turns it off. A newer version shows **Update to Speak to Paste …** at the top of the
  menu and one notification. Update runs the same `install.sh`, which leaves a `quit-request` file in the
  app's Application Support folder; the app closes at the first moment no dictation is recording,
  transcribing or pasting, and the installer replaces it and opens it again. If a dictation keeps it busy
  for 3 minutes, the installer withdraws the request, leaves the app as it is and exits with code 75.

## Detection model

`ggml-large-v3-turbo-q8_0.bin` from
[ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp), 874,188,075 bytes,
sha256 `317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1`, placed at:

```
~/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en/language-id/ggml-large-v3-turbo-q8_0.bin
```

It is kept outside `whisper-models/` so it does not appear in the model picker. It is loaded only
while the language is auto or English, and adds about 1.2 GB of memory then (measured peak
footprint: 1.3 GB for this model, 2.1 GB for the ivrit.ai turbo model).

## Differences from upstream builds

- Bundle id `io.github.shacharpash.opensuperwhisper-he-en`, name "Speak to Paste",
  version 0.1.0.3. It has its own settings, models folder and permissions, so it can sit next
  to an upstream install. Both use the same default shortcut, so run one at a time.
- Signed with a free self-signed certificate, "shacharPash Code Signing"
  (`Scripts/create-signing-cert.sh`), not an Apple Developer ID, and not notarized. Releases signed with the same certificate keep the app's
  Microphone and Accessibility permissions across updates.

## Build and test

Needs Xcode (license accepted), and Homebrew `cmake`, `rust` and `libomp`. Run these from `app/`:

```bash
git submodule update --init --recursive
Scripts/create-signing-cert.sh
Scripts/build-he-en.sh
Scripts/test-he-en.sh
../tests/test-install.sh
```

The build script writes the app, a release zip and its sha256 to `app/build/he-en/`. `Scripts/pin-release.sh`
then pins that zip's version and sha256 in `install.sh`, and refuses a build signed with another certificate. The test
script runs the fork's unit tests, and the model tests when both models are present (clips
are rendered with macOS `say` into a temporary folder; no audio is stored in the repository).
It signs the test host with the same certificate as the app, so permission entries recorded
during a test run match the app. `../tests/test-install.sh` checks the installer's side of an update
(version comparison, and closing the app only once no dictation is in progress) with a stand-in app in a
temporary folder.

To try an update before publishing it, point the app at local copies:
`defaults write io.github.shacharpash.opensuperwhisper-he-en updateScript file:///…/install.sh` and
`defaults write io.github.shacharpash.opensuperwhisper-he-en updateZipURL file:///…/Speak-to-Paste-….zip`,
then delete both keys.

`Scripts/make-icons.swift` regenerates `AppIcon.icns` and `tray_icon.pdf`, and
`Scripts/make-third-party-licenses.sh` regenerates `THIRD_PARTY_LICENSES.md`, which the build
copies into the app.

Do not run the whole upstream test target on a Mac that is in use: `ClipboardUtilPasteIntegrationTests`
switches keyboard layouts, quits and opens TextEdit, overwrites the clipboard and posts keystrokes.
`Scripts/test-he-en.sh` runs only the routing tests.
