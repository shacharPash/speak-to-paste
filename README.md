# Speak to Paste

![Speak to Paste: press a shortcut, speak, press it again](assets/banner.png)

**Press a shortcut, speak, press it again: what you said is pasted wherever your cursor is, anywhere on your Mac.**

Hebrew-first (the [ivrit.ai](https://huggingface.co/ivrit-ai/whisper-large-v3-turbo-ggml) model), with a second model for English: each dictation is pasted in the language you spoke. Fully local, free and unlimited: no account, and no audio ever leaves your Mac. One command to install; updates are one click in the app.

[לקריאה בעברית](README.he.md)

## Requirements

- An Apple Silicon Mac (M1 or newer). Intel Macs are not supported.
- macOS 14 (Sonoma) or newer.
- About 3 GB of free disk space (2 GB for Hebrew only).

## Install

Open Terminal (`Cmd + Space`, type `Terminal`, press Enter) and paste:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/shacharPash/speak-to-paste/main/install.sh)"
```

The script downloads the app, the Hebrew model (1.6 GB) and the English model (0.9 GB), verifies them, configures everything and opens the app. No password, nothing else to install. On a Mac with 8 GB of memory it asks before adding the English model, which uses about 1.2 GB more memory. Add `_ --hebrew-only` or `_ --with-english` at the end of the command to choose yourself.

Already have OpenSuperWhisper from an earlier version of this script? Its settings and models are reused, and it is closed but not removed, because both apps use the same shortcut.

Then grant two one-time permissions in the app window by clicking **Grant Access** next to each:

- **Microphone Access**: allow it in the popup.
- **Accessibility Access**: System Settings opens; switch Speak to Paste on. This is what lets it paste the text for you.

## Use

1. Put the cursor in any text field: WhatsApp, Slack, mail, the browser, your editor.
2. Press `Option` + `` ` `` (the key left of 1) and speak.
3. Press it again. A second or two later the text is pasted at the cursor.

Prefer push-to-talk? Hold the shortcut while you speak and release at the end; both styles work. The shortcut can be changed in the app's settings. The first transcription after launch is slower while the model loads.

**Languages:** tuned for Hebrew, including English terms inside Hebrew sentences, which come out in Latin letters (PR, full access, KPI). With the English model, full English sentences are detected and pasted in English. The parrot in the menu bar switches between Auto, Hebrew and English, copies the last transcription, and lets you enable **Always Copy to Clipboard** to keep every dictation in the clipboard even if no text field was focused.

## Update

When a new version is out, you get one notification and **Update to Speak to Paste …** shows at the top of the parrot's menu. Click it: Speak to Paste closes, updates and opens again by itself, in under a minute, with no Terminal. It never closes in the middle of a dictation: the update waits until the text is pasted. Settings you changed yourself, the models and the Microphone and Accessibility permissions stay as they were (every version is signed with the same certificate, so to macOS it is the same app).

**The only network request the app makes is this version check.** When it opens and once a day, it reads the version number in [install.sh](install.sh) on GitHub and compares it with its own. Nothing else is sent: no audio, no text, no usage data. To turn the check off, untick **Check for Updates** in the parrot's menu.

Running the install command again also updates, and is the way to update from version 0.1.0.2 or older, which have no Update item. It updates what changed and skips the rest. Settings you changed yourself are kept. To restore the recommended settings, add `--reset-settings`:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/shacharPash/speak-to-paste/main/install.sh)" _ --reset-settings
```

## Troubleshooting

- **The text is not pasted:** the Accessibility permission is missing. Open System Settings, Privacy & Security, Accessibility, enable Speak to Paste, then quit and reopen the app.
- **The shortcut does nothing:** another app may already use it. Pick a different shortcut in the app's settings.
- **An English sentence came out in Hebrew:** this happens occasionally in Auto mode. Pick English from the menu bar icon. If it happens every time, run the command again with `_ --with-english`.
- **The download was interrupted:** run the same command again; it resumes where it stopped.
- **An update from the menu did not finish:** Speak to Paste opens again as it was and says so. The details are in `~/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en/update.log`; running the install command updates it as well.

## What the script does

- Checks for an Apple Silicon Mac with macOS 14 or newer.
- Downloads Speak to Paste from its [GitHub release](https://github.com/shacharPash/speak-to-paste/releases) and verifies its checksum and its signing certificate before installing. The app is signed with a self-signed certificate and is not notarized by Apple.
- Downloads the models from Hugging Face (ivrit.ai for Hebrew, ggerganov/whisper.cpp for English) and verifies their checksums.
- On first install, writes the settings and skips the app's onboarding screen, which would otherwise reset the language to the system language and change the shortcut.
- When the app is running, asks it to close and waits until no dictation is in progress, then replaces it and opens it again.
- Everything is in one readable file: [install.sh](install.sh).

## Credits

- [OpenSuperWhisper](https://github.com/Starmel/OpenSuperWhisper) by Starmel, open source (MIT), is the app that Speak to Paste is a fork of. It does the recording, transcription and pasting; the fork adds the Hebrew/English routing.
- The Hebrew speech model is by [ivrit.ai](https://huggingface.co/ivrit-ai/whisper-large-v3-turbo-ggml).
- The English model is OpenAI's Whisper large-v3-turbo, in the [whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp) format.
- This project is the fork's source, and the installer and configuration that connect everything in one command.

## Source

The app's source is in [`app/`](app). [FORK.md](app/FORK.md) lists the fork's changes, and the [app's README](app/Readme.md#building-locally) explains how to build it.

## Uninstall

This removes Speak to Paste, its models and its settings. An original OpenSuperWhisper install is not touched.

```bash
osascript -e 'quit app id "io.github.shacharpash.opensuperwhisper-he-en"'; rm -rf "/Applications/Speak to Paste.app" "$HOME/Applications/Speak to Paste.app" "$HOME/Library/Application Support/io.github.shacharpash.opensuperwhisper-he-en"; defaults delete io.github.shacharpash.opensuperwhisper-he-en
```

## License

[MIT](LICENSE). The app in `app/` is under its own [MIT license](app/LICENSE), with the [upstream credit](app/NOTICE).
