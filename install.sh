#!/bin/bash
#
# speak-to-paste: press a shortcut, speak, press it again, and the text is pasted at your cursor.
# Speak to Paste (OpenSuperWhisper that pastes English dictation in English)
# + the ivrit.ai Hebrew Whisper model, for macOS.
# Installs or updates the app, downloads and verifies the models, applies the
# recommended configuration on first install and launches the app.
# Safe to re-run: the same command installs and updates. Apple Silicon only.
# The app's "Update" menu item runs this same script, and its update check reads APP_VERSION below.
#
# Usage:
#   bash install.sh                    install, or update to the pinned versions
#   bash install.sh --reset-settings   also restore the recommended settings
#   bash install.sh --hebrew-only      skip the English model (874 MB download, about 1.2 GB of memory)
#   bash install.sh --with-english     add the English model
#   On Macs with 8 GB of memory the installer asks once before adding the English model.

set -euo pipefail

APP_NAME="Speak to Paste"
APP_BUNDLE_ID="io.github.shacharpash.opensuperwhisper-he-en"
APP_VERSION="0.1.0.2"
# The first version that closes by itself when the installer asks (QUIT_REQUEST), after any dictation in progress.
QUIT_REQUEST_SINCE="0.1.0.3"
APP_ZIP_URL="${SPEAK_TO_PASTE_APP_ZIP_URL:-https://github.com/shacharPash/speak-to-paste/releases/download/${APP_VERSION}/Speak-to-Paste-${APP_VERSION}-macos-arm64.zip}"
APP_ZIP_SHA256="b8dd4be0092c0d0e86fa2d50d47fbdd48c9df56b1312e020e95b905b195fd0d3"
APP_CERT_SHA256="8b94733dc5420aa47696365f8b3dc18bd461d178206ee4cf4886385b3cbc6184"

UPSTREAM_APP_NAME="OpenSuperWhisper"
UPSTREAM_BUNDLE_ID="ru.starmel.OpenSuperWhisper"

MODEL_URL="https://huggingface.co/ivrit-ai/whisper-large-v3-turbo-ggml/resolve/2130c78e4a9cb4914cc4df91a1c3031407789705/ggml-model.bin?download=true"
MODEL_SHA256="c8090411113357097bfafc2b8e228ec1639fa7f5fe4ecb5d054ac0ccef8641b1"
MODEL_BYTES=1624555275
MODEL_FILE="ggml-ivrit-large-v3-turbo.bin"

EN_MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q8_0.bin?download=true"
EN_MODEL_SHA256="317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1"
EN_MODEL_BYTES=874188075
EN_MODEL_FILE="ggml-large-v3-turbo-q8_0.bin"

PREFS_DOMAIN="$APP_BUNDLE_ID"
UPSTREAM_PREFS_DOMAIN="$UPSTREAM_BUNDLE_ID"
SETUP_MARKER_KEY="speakToPasteSetupRevision"
ENGLISH_KEY="speakToPasteEnglishModel"
SETUP_REVISION=2
APP_DIR="/Applications"
DATA_DIR="$HOME/Library/Application Support/$APP_BUNDLE_ID"
MODEL_DIR="$DATA_DIR/whisper-models"
EN_MODEL_DIR="$DATA_DIR/language-id"
UPSTREAM_MODEL_DIR="$HOME/Library/Application Support/$UPSTREAM_BUNDLE_ID/whisper-models"
QUIT_REQUEST="$DATA_DIR/quit-request"
UPDATE_FAILED_FLAG="$DATA_DIR/update-failed"
# How long the installer waits for a dictation in progress to finish before it leaves the app as it is.
BUSY_WAIT_SECONDS=180
# Exit code for "the app stayed busy with a dictation": the app's Update item stays quiet and lets you try later.
BUSY=75

RESET_SETTINGS=0
ENGLISH_CHOICE=""
APP_PATH=""
UPSTREAM_PATH=""
WORK_DIR=""
APP_WAS_RUNNING=0
OLD_APP=""
STAGED=""

if [ -t 1 ]; then
  BOLD=$'\033[1m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; RESET=$'\033[0m'
else
  BOLD=""; GREEN=""; YELLOW=""; RED=""; RESET=""
fi

step() { printf '\n%s==> %s%s\n' "$BOLD" "$1" "$RESET"; }
ok()   { printf '  %sok%s  %s\n' "$GREEN" "$RESET" "$1"; }
warn() { printf '  %s!!%s  %s\n' "$YELLOW" "$RESET" "$1"; }
die()  { printf '\n%sError:%s %s\n' "$RED" "$RESET" "$1" >&2; exit "${2:-1}"; }

cleanup() {
  if [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ]; then
    rm -rf "$WORK_DIR"
  fi
  if [ -n "$STAGED" ] && [ -d "$STAGED" ]; then
    rm -rf "$STAGED"
  fi
}

# On a failure after the app was closed: put the old app back if the new one is not in place, and open the app
# again. When the update came from the app's Update item and the app is still the old version, it says so on launch.
reopen_after_failure() {
  local status=$? app
  cleanup
  [ "$status" -ne 0 ] || return 0
  if [ -n "$OLD_APP" ] && [ -d "$OLD_APP" ] && [ ! -d "$(dirname "$OLD_APP")/$APP_NAME.app" ]; then
    mv "$OLD_APP" "$(dirname "$OLD_APP")/$APP_NAME.app" 2>/dev/null || true
  fi
  if [ "$APP_WAS_RUNNING" = "1" ] && ! app_is_running "$APP_NAME" && app="$(find_app "$APP_NAME")"; then
    if [ "${SPEAK_TO_PASTE_FROM_APP:-}" = "1" ] && [ "$(app_version "$app")" != "$APP_VERSION" ]; then
      : > "$UPDATE_FAILED_FLAG" 2>/dev/null || true
    fi
    open "$app" >/dev/null 2>&1 || true
  fi
}

sha256_of()   { shasum -a 256 "$1" | awk '{print $1}'; }
file_bytes()  { stat -f %z "$1"; }
app_version() { defaults read "$1/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "0"; }

version_lt() {
  local IFS=. i x y
  local -a a b
  read -r -a a <<< "$1"
  read -r -a b <<< "$2"
  for i in 0 1 2 3; do
    x="${a[$i]:-0}"; x="${x%%[!0-9]*}"; x="${x:-0}"
    y="${b[$i]:-0}"; y="${y%%[!0-9]*}"; y="${y:-0}"
    [ "$x" -lt "$y" ] && return 0
    [ "$x" -gt "$y" ] && return 1
  done
  return 1
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --reset-settings) RESET_SETTINGS=1 ;;
      --hebrew-only) ENGLISH_CHOICE=off ;;
      --with-english) ENGLISH_CHOICE=on ;;
      -h|--help)
        printf 'Usage: install.sh [--reset-settings] [--hebrew-only | --with-english]\n'
        printf '  Installs or updates Speak to Paste with the ivrit.ai Hebrew model.\n'
        printf '  --reset-settings  also restore the recommended settings\n'
        printf '  --hebrew-only     skip the English model (874 MB download, about 1.2 GB of memory)\n'
        printf '  --with-english    add the English model\n'
        exit 0 ;;
      *) die "Unknown option: $1" ;;
    esac
    shift
  done
}

check_platform() {
  step "Checking this Mac"
  [ "$(uname -s)" = "Darwin" ] || die "This setup is for macOS only."
  if [ "$(uname -m)" != "arm64" ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" != "1" ]; then
    die "This setup needs an Apple Silicon Mac (M1 or newer). $APP_NAME does not run on Intel Macs."
  fi
  local version major
  version="$(sw_vers -productVersion)"
  major="${version%%.*}"
  [ "$major" -ge 14 ] || die "macOS 14 (Sonoma) or newer is required. This Mac runs macOS $version."
  ok "Apple Silicon, macOS $version"
}

find_app() {
  local dir
  for dir in "$APP_DIR" "$HOME/Applications"; do
    if [ -d "$dir/$1.app" ]; then
      printf '%s\n' "$dir/$1.app"
      return 0
    fi
  done
  return 1
}

# -a: when the app's Update item runs this script, the app is one of its ancestors, which pgrep skips otherwise.
app_is_running() { pgrep -af "/$1\\.app/Contents/MacOS/" >/dev/null 2>&1; }

# The app closes by itself at the first moment no dictation is in progress, so an update never cuts one off.
# If it stays busy, the request is withdrawn and the app is left as it was.
request_app_quit() {
  local waited=0
  mkdir -p "$DATA_DIR"
  : > "$QUIT_REQUEST" || die "Could not ask $APP_NAME to close."
  while [ "$waited" -lt "$BUSY_WAIT_SECONDS" ] && app_is_running "$APP_NAME"; do
    sleep 1
    waited=$((waited + 1))
  done
  rm -f "$QUIT_REQUEST"
  if app_is_running "$APP_NAME"; then
    APP_WAS_RUNNING=0
    die "$APP_NAME is busy with a dictation. It was left as it was; try again when it is done." "$BUSY"
  fi
}

quit_app_if_running() {
  local name="${1:-$APP_NAME}" bundle_id="${2:-$APP_BUNDLE_ID}" waited=0 running
  app_is_running "$name" || return 1
  if [ "$name" = "$APP_NAME" ]; then
    APP_WAS_RUNNING=1
    running="$(find_app "$APP_NAME")" || running=""
    if [ -n "$running" ] && ! version_lt "$(app_version "$running")" "$QUIT_REQUEST_SINCE"; then
      request_app_quit
      return 0
    fi
  fi
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
  while [ "$waited" -lt 10 ]; do
    app_is_running "$name" || return 0
    sleep 1
    waited=$((waited + 1))
  done
  pkill -af "/$name\\.app/Contents/MacOS/" >/dev/null 2>&1 || true
  sleep 1
}

verify_app_signature() {
  local app="$1" identifier cert_prefix="$WORK_DIR/signing-cert"
  codesign --verify --deep --strict "$app" >/dev/null 2>&1 || die "Signature check failed for $app."
  identifier="$(codesign -dv "$app" 2>&1 | sed -n 's/^Identifier=//p')"
  [ "$identifier" = "$APP_BUNDLE_ID" ] || die "Unexpected app identifier '$identifier' in $app."
  codesign -d --extract-certificates="$cert_prefix" "$app" >/dev/null 2>&1 || true
  [ -f "${cert_prefix}0" ] && [ "$(sha256_of "${cert_prefix}0")" = "$APP_CERT_SHA256" ] \
    || die "Unexpected signing certificate on $app."
}

download_app_zip() {
  curl -fL --retry 3 --progress-bar -o "$1" "$APP_ZIP_URL"
}

install_app() {
  step "$APP_NAME app"
  local existing="" installed="" target_dir="$APP_DIR"
  if existing="$(find_app "$APP_NAME")"; then
    installed="$(app_version "$existing")"
    if ! version_lt "$installed" "$APP_VERSION"; then
      APP_PATH="$existing"
      ok "Up to date: version $installed at $APP_PATH"
      return 0
    fi
    target_dir="$(dirname "$existing")"
    printf '  updating %s -> %s\n' "$installed" "$APP_VERSION"
  fi

  WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/speak-to-paste.XXXXXX")" || die "Could not create a temporary folder."
  local zip="$WORK_DIR/app.zip"
  download_app_zip "$zip" || die "Could not download $APP_NAME. Check your internet connection and run the script again."
  [ "$(sha256_of "$zip")" = "$APP_ZIP_SHA256" ] || die "The downloaded $APP_NAME archive failed its checksum. Run the same command again."
  ditto -x -k "$zip" "$WORK_DIR/unpacked" || die "Could not unpack the $APP_NAME archive."
  local src="$WORK_DIR/unpacked/$APP_NAME.app"
  [ -d "$src" ] || die "The archive does not contain $APP_NAME.app."
  verify_app_signature "$src"

  if [ ! -w "$target_dir" ]; then
    [ -z "$existing" ] || die "No write access to $target_dir to update $APP_NAME."
    target_dir="$HOME/Applications"
    mkdir -p "$target_dir"
    warn "No write access to $APP_DIR, installing into $target_dir instead"
  fi

  STAGED="$target_dir/.$APP_NAME.app.new"
  rm -rf "$STAGED"
  ditto "$src" "$STAGED" || die "Could not copy $APP_NAME into $target_dir."

  quit_app_if_running || true
  # Renames only, so a failure halfway leaves an app to put back (see reopen_after_failure).
  if [ -d "$target_dir/$APP_NAME.app" ]; then
    OLD_APP="$target_dir/.$APP_NAME.app.old"
    rm -rf "$OLD_APP"
    mv "$target_dir/$APP_NAME.app" "$OLD_APP" || die "Could not move the old $APP_NAME aside."
  fi
  mv "$STAGED" "$target_dir/$APP_NAME.app" || die "Could not put the new $APP_NAME in place."
  STAGED=""
  if [ -n "$OLD_APP" ]; then
    rm -rf "$OLD_APP"
    OLD_APP=""
  fi

  APP_PATH="$target_dir/$APP_NAME.app"
  ok "Installed $APP_NAME $APP_VERSION at $APP_PATH"
}

check_disk_space() {
  local part="$1" bytes="$2" message="$3" have_bytes=0 free_kb need_kb
  [ -f "$part" ] && have_bytes="$(file_bytes "$part")"
  free_kb="$(df -k "$(dirname "$part")" | awk 'NR==2 {print $4}')"
  need_kb=$(( (bytes - have_bytes) / 1024 + 512000 ))
  [ "$free_kb" -ge "$need_kb" ] || die "Not enough free disk space. $message"
}

is_verified() {
  [ -f "$1" ] && [ "$(file_bytes "$1")" = "$2" ] && [ "$(sha256_of "$1")" = "$3" ]
}

fetch_verified() {
  local url="$1" sha="$2" bytes="$3" dest="$4" space_message="$5"
  local part="$dest.part"

  if [ -f "$dest" ]; then
    if is_verified "$dest" "$bytes" "$sha"; then
      ok "Up to date and verified"
      return 0
    fi
    warn "The model file is out of date or corrupted, downloading it again"
    rm -f "$dest"
  fi

  check_disk_space "$part" "$bytes" "$space_message"
  if [ ! -f "$part" ] || [ "$(file_bytes "$part")" -lt "$bytes" ]; then
    printf '  downloading, this takes a few minutes...\n'
    curl -fL -C - --retry 5 --retry-delay 3 --progress-bar -o "$part" "$url" \
      || die "The model download was interrupted. Run the same command again, it resumes where it stopped."
  fi

  printf '  verifying checksum...\n'
  if [ "$(sha256_of "$part")" != "$sha" ]; then
    rm -f "$part"
    die "The downloaded model failed its checksum and was deleted. Run the same command again."
  fi
  mv -f "$part" "$dest"
  ok "Saved to $dest"
}

reuse_upstream_models() {
  [ -d "$UPSTREAM_MODEL_DIR" ] || return 0
  local f dest reused=0
  for f in "$UPSTREAM_MODEL_DIR"/*.bin; do
    [ -f "$f" ] || continue
    dest="$MODEL_DIR/$(basename "$f")"
    [ -e "$dest" ] && continue
    if ln "$f" "$dest" 2>/dev/null || cp -c "$f" "$dest" 2>/dev/null; then
      reused=$((reused + 1))
    fi
  done
  [ "$reused" -eq 0 ] || ok "Reused $reused model file(s) of $UPSTREAM_APP_NAME, no extra disk space"
}

install_model() {
  step "Hebrew model (ivrit.ai whisper-large-v3-turbo, 1.6 GB)"
  mkdir -p "$MODEL_DIR"
  reuse_upstream_models
  fetch_verified "$MODEL_URL" "$MODEL_SHA256" "$MODEL_BYTES" "$MODEL_DIR/$MODEL_FILE" \
    "About 2 GB is needed for the Hebrew model."
}

read_pref()          { defaults read "$PREFS_DOMAIN" "$1" 2>/dev/null || true; }
read_upstream_pref() { defaults read "$UPSTREAM_PREFS_DOMAIN" "$1" 2>/dev/null || true; }

write_pref() {
  defaults write "$PREFS_DOMAIN" "$1" "$2" "$3" >/dev/null 2>&1 || die "Could not save the $APP_NAME setting '$1'."
}

copy_upstream_settings() {
  local model_path="$1" upstream_model mapped=""
  defaults export "$UPSTREAM_PREFS_DOMAIN" - | defaults import "$PREFS_DOMAIN" - \
    || die "Could not copy the $UPSTREAM_APP_NAME settings."
  upstream_model="$(read_upstream_pref selectedWhisperModelPath)"
  case "$upstream_model" in
    "$UPSTREAM_MODEL_DIR"/*) mapped="$MODEL_DIR/${upstream_model#"$UPSTREAM_MODEL_DIR"/}" ;;
  esac
  if [ -z "$mapped" ] || [ ! -f "$mapped" ]; then
    mapped="$model_path"
  fi
  write_pref selectedWhisperModelPath -string "$mapped"
  write_pref "$SETUP_MARKER_KEY" -int "$SETUP_REVISION"
  ok "Copied your $UPSTREAM_APP_NAME settings (shortcut, language, model)"
}

apply_settings() {
  step "Settings"
  local model_path="$MODEL_DIR/$MODEL_FILE" current_model

  if [ -n "$(read_pref "$SETUP_MARKER_KEY")" ] && [ "$RESET_SETTINGS" != "1" ]; then
    current_model="$(read_pref selectedWhisperModelPath)"
    if [ -z "$current_model" ] || [ ! -f "$current_model" ]; then
      quit_app_if_running || true
      write_pref selectedWhisperModelPath -string "$model_path"
      ok "Model selection repaired"
    fi
    ok "Kept your current settings (add --reset-settings to restore the recommended ones)"
    return 0
  fi

  quit_app_if_running || true
  if [ "$RESET_SETTINGS" != "1" ] && [ -n "$(read_upstream_pref "$SETUP_MARKER_KEY")" ]; then
    copy_upstream_settings "$model_path"
    return 0
  fi

  write_pref selectedEngine -string whisper
  write_pref selectedWhisperModelPath -string "$model_path"
  write_pref whisperLanguage -string auto
  write_pref holdToRecord -bool true
  write_pref modifierOnlyHotkey -string none
  write_pref KeyboardShortcuts_toggleRecord -string '{"carbonModifiers":2048,"carbonKeyCode":50}'
  write_pref KeyboardShortcuts_escape -string '{"carbonModifiers":0,"carbonKeyCode":53}'
  write_pref playSoundOnRecordStart -bool false
  write_pref showTimestamps -bool false
  write_pref hasCompletedOnboarding -bool true
  write_pref "$SETUP_MARKER_KEY" -int "$SETUP_REVISION"
  ok "Hebrew model selected, language auto, shortcut Option + \`"
}

english_enabled() { [ "$(read_pref "$ENGLISH_KEY")" = "1" ]; }

decide_english() {
  local memory_gb answer=""
  case "$ENGLISH_CHOICE" in
    on)  write_pref "$ENGLISH_KEY" -bool true; return 0 ;;
    off) write_pref "$ENGLISH_KEY" -bool false; return 0 ;;
  esac
  [ -z "$(read_pref "$ENGLISH_KEY")" ] || return 0
  memory_gb=$(( $(sysctl -n hw.memsize) / 1073741824 ))
  if [ "$memory_gb" -gt 8 ]; then
    write_pref "$ENGLISH_KEY" -bool true
    return 0
  fi
  if (exec < /dev/tty) 2>/dev/null; then
    printf '  This Mac has %s GB of memory. The English model is an 874 MB download and uses\n' "$memory_gb"
    printf '  about 1.2 GB more memory while the app runs. Without it, English dictation in\n'
    printf '  auto mode comes out in Hebrew letters, as in the original app.\n'
    printf '  Add the English model? [y/N] '
    { read -r answer < /dev/tty; } 2>/dev/null || answer=""
  fi
  case "$answer" in
    y|Y|yes|Yes|YES) write_pref "$ENGLISH_KEY" -bool true ;;
    *) write_pref "$ENGLISH_KEY" -bool false ;;
  esac
}

install_english_model() {
  local dest="$EN_MODEL_DIR/$EN_MODEL_FILE"
  step "English model (whisper large-v3-turbo q8, 874 MB)"
  decide_english

  if ! english_enabled; then
    if [ -e "$dest" ] || [ -e "$dest.part" ]; then
      quit_app_if_running || true
      rm -f "$dest" "$dest.part"
      ok "Removed (Hebrew only). Run with --with-english to add it again."
    else
      ok "Skipped (Hebrew only). Run with --with-english to add it."
    fi
    return 0
  fi

  mkdir -p "$EN_MODEL_DIR"
  fetch_verified "$EN_MODEL_URL" "$EN_MODEL_SHA256" "$EN_MODEL_BYTES" "$dest" \
    "About 1.4 GB is needed for the English model."
}

close_upstream_app() {
  UPSTREAM_PATH="$(find_app "$UPSTREAM_APP_NAME")" || { UPSTREAM_PATH=""; return 0; }
  if quit_app_if_running "$UPSTREAM_APP_NAME" "$UPSTREAM_BUNDLE_ID"; then
    step "Closed the original $UPSTREAM_APP_NAME"
    ok "It uses the same shortcut, so only one of the two should run"
  fi
}

launch_app() {
  step "Launching $APP_NAME"
  open "$APP_PATH" || die "Could not launch $APP_PATH. Open it from the Applications folder."
  ok "Opened"
}

print_next_steps() {
  cat <<EOF

${BOLD}Done. If this is the first install of $APP_NAME, grant two one-time
permissions in its window ("Required Permissions"):${RESET}
  1. Microphone Access: click "Grant Access" and allow.
  2. Accessibility Access: click "Grant Access", then switch $APP_NAME ON in the
     list that opens. This is what lets it paste the text where your cursor is.

${BOLD}How to use:${RESET}
  Put the cursor in any text field, press Option + \` (the key left of 1),
  speak, press it again. The text is pasted at the cursor.
  You can also hold the shortcut while speaking and release at the end.
  The first transcription after launch is slower while the models load.
EOF
  if english_enabled; then
    cat <<EOF
  Speak Hebrew or English: each dictation is pasted in the language you spoke.
EOF
  else
    cat <<EOF
  Dictating mostly in English for a while? Pick English from the Language
  menu of the menu bar icon.
EOF
  fi
  cat <<EOF

${BOLD}To update later:${RESET} choose "Update to $APP_NAME ..." in the menu bar icon when it shows
up, or run the same command again. Settings and permissions stay.
EOF
  if [ -n "$UPSTREAM_PATH" ]; then
    cat <<EOF

${BOLD}The original $UPSTREAM_APP_NAME is still installed${RESET} at $UPSTREAM_PATH.
  Keep it closed, or move it to the Trash. Its settings and models were reused
  and nothing in it was changed.
EOF
  fi
}

main() {
  parse_args "$@"
  trap reopen_after_failure EXIT
  printf '%sspeak-to-paste: Speak to Paste + ivrit.ai%s\n' "$BOLD" "$RESET"
  check_platform
  install_app
  install_model
  apply_settings
  install_english_model
  close_upstream_app
  launch_app
  print_next_steps
}

[ "${OSW_SETUP_NO_MAIN:-}" = "1" ] || main "$@"
