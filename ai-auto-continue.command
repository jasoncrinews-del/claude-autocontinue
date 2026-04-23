#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
RUNNER="$ROOT_DIR/ai-auto-continue.sh"
DETECTOR="$ROOT_DIR/ai-cooldown-detect.py"
WINDOW_OCR_SWIFT="$ROOT_DIR/window_ocr.swift"
WINDOW_OCR_BIN="$ROOT_DIR/window-ocr"
LOG_DIR="$HOME/Library/Logs"
DEBUG_DIR="$HOME/Library/Logs/claude-auto-continue-debug"
mkdir -p "$LOG_DIR"
mkdir -p "$DEBUG_DIR"

if [[ ! -x "$RUNNER" ]]; then
  chmod +x "$RUNNER"
fi

if [[ ! -x "$DETECTOR" ]]; then
  chmod +x "$DETECTOR"
fi

ensure_window_ocr() {
  if [[ -x "$WINDOW_OCR_BIN" ]]; then
    return 0
  fi

  if [[ ! -f "$WINDOW_OCR_SWIFT" ]]; then
    return 1
  fi

  /usr/bin/swiftc "$WINDOW_OCR_SWIFT" -o "$WINDOW_OCR_BIN" >/dev/null 2>&1
}

extract_accessibility_text() {
  local app_name="$1"
  osascript - "$app_name" <<'APPLESCRIPT'
on appendIfPresent(linesOut, candidateText)
  if candidateText is missing value then
    return linesOut
  end if

  try
    set candidateString to candidateText as text
    if candidateString is not "" then
      set end of linesOut to candidateString
    end if
  end try

  return linesOut
end appendIfPresent

on run argv
  set appName to item 1 of argv
  set linesOut to {}

  tell application appName to activate
  delay 1.2

  tell application "System Events"
    if not (exists process appName) then error "App is not running: " & appName

    tell process appName
      set frontmost to true
      delay 0.8

      if not (exists window 1) then error "No visible window in " & appName

      try
        set linesOut to my appendIfPresent(linesOut, name of window 1)
      end try

      try
        set uiList to entire contents of window 1
      on error
        set uiList to UI elements of window 1
      end try

      repeat with uiElem in uiList
        try
          set linesOut to my appendIfPresent(linesOut, title of uiElem)
        end try
        try
          set linesOut to my appendIfPresent(linesOut, description of uiElem)
        end try
        try
          set linesOut to my appendIfPresent(linesOut, value of uiElem)
        end try
        try
          set linesOut to my appendIfPresent(linesOut, name of uiElem)
        end try
        try
          set linesOut to my appendIfPresent(linesOut, help of uiElem)
        end try
      end repeat
    end tell
  end tell

  set AppleScript's text item delimiters to linefeed
  return linesOut as text
end run
APPLESCRIPT
}

detect_after_from_ocr() {
  local app_name="$1"
  local debug_dir="$2"
  local tmp_image
  local window_info
  local window_id
  local ocr_text

  ensure_window_ocr || return 1

  open -a "$app_name" >/dev/null 2>&1 || true
  sleep 1

  window_info="$("$WINDOW_OCR_BIN" --find-window "$app_name" 2>/dev/null || true)"
  save_debug_file "$debug_dir/window-info.txt" "$window_info"
  window_id="$(parse_kv "$window_info" "WINDOW_ID")"

  tmp_image="$(mktemp "/tmp/${app_name// /_}-window-XXXXXX.png")"
  if [[ -n "$window_id" ]]; then
    if ! screencapture -x -l "$window_id" "$tmp_image" >/dev/null 2>&1; then
      rm -f "$tmp_image"
      return 1
    fi
  else
    if ! screencapture -x "$tmp_image" >/dev/null 2>&1; then
      rm -f "$tmp_image"
      return 1
    fi
  fi

  cp "$tmp_image" "$debug_dir/window-capture.png" >/dev/null 2>&1 || true
  ocr_text="$("$WINDOW_OCR_BIN" --ocr-file "$tmp_image" 2>/dev/null || true)"
  rm -f "$tmp_image"
  save_debug_file "$debug_dir/ocr-text.txt" "$ocr_text"

  [[ -n "$ocr_text" ]] || return 1
  printf '%s\n' "$ocr_text" | "$DETECTOR" || return 1
}

detect_after_from_app() {
  local app_name="$1"
  local debug_dir="$2"
  local detected
  local accessibility_text
  local accessibility_detected
  local ocr_detected

  accessibility_text="$(extract_accessibility_text "$app_name" || true)"
  save_debug_file "$debug_dir/accessibility-text.txt" "$accessibility_text"
  accessibility_detected="$(printf '%s\n' "$accessibility_text" | "$DETECTOR" || true)"
  save_debug_file "$debug_dir/accessibility-detected.txt" "$accessibility_detected"

  ocr_detected="$(detect_after_from_ocr "$app_name" "$debug_dir" || true)"
  save_debug_file "$debug_dir/ocr-detected.txt" "$ocr_detected"

  detected="$(choose_better_detect_result "$accessibility_detected" "$ocr_detected")"
  if is_detect_success "$detected"; then
    printf '%s\n' "$detected"
    return 0
  fi

  if [[ -n "$detected" ]]; then
    printf '%s\n' "$detected" >&2
  fi
  return 1
}

parse_kv() {
  local data="$1"
  local key="$2"
  printf '%s\n' "$data" | sed -n "s/^${key}=//p" | head -n 1
}

save_debug_file() {
  local file_path="$1"
  local content="${2:-}"
  printf '%s\n' "$content" >"$file_path"
}

is_detect_success() {
  local detected="$1"
  [[ "$detected" == DURATION_SPEC=* ]] || [[ "$detected" == *$'\n'DURATION_SPEC=* ]]
}

choose_better_detect_result() {
  local first="$1"
  local second="$2"
  local first_method
  local second_method

  if is_detect_success "$first" && ! is_detect_success "$second"; then
    printf '%s\n' "$first"
    return 0
  fi

  if is_detect_success "$second" && ! is_detect_success "$first"; then
    printf '%s\n' "$second"
    return 0
  fi

  if ! is_detect_success "$first" && ! is_detect_success "$second"; then
    if [[ -n "$second" ]]; then
      printf '%s\n' "$second"
    else
      printf '%s\n' "$first"
    fi
    return 0
  fi

  first_method="$(parse_kv "$first" "METHOD")"
  second_method="$(parse_kv "$second" "METHOD")"

  if [[ "$first_method" == "absolute" && "$second_method" != "absolute" ]]; then
    printf '%s\n' "$first"
    return 0
  fi

  if [[ "$second_method" == "absolute" && "$first_method" != "absolute" ]]; then
    printf '%s\n' "$second"
    return 0
  fi

  printf '%s\n' "$first"
}

resolve_after_spec() {
  local raw_input="$1"
  local resolved
  resolved="$(printf '%s\n' "$raw_input" | "$DETECTOR" || true)"
  parse_kv "$resolved" "DURATION_SPEC"
}

display_target_time() {
  local after_spec="$1"
  python3 - "$after_spec" <<'PY'
from __future__ import annotations

import re
import sys
from datetime import datetime, timedelta

spec = sys.argv[1].strip().lower()
parts = re.findall(r'(\d+)([smhd])', spec)
seconds = 0
for value, unit in parts:
    value = int(value)
    if unit == 's':
        seconds += value
    elif unit == 'm':
        seconds += value * 60
    elif unit == 'h':
        seconds += value * 3600
    elif unit == 'd':
        seconds += value * 86400

target = datetime.now() + timedelta(seconds=seconds)
print(target.strftime('%Y-%m-%d %H:%M:%S'))
PY
}

PRESET_CHOICE="${1:-}"

if [[ -t 1 ]]; then
  clear
fi
echo "Claude Auto Continue"
echo
echo "1. Claude Desktop"
echo "2. Custom"
echo
if [[ -n "$PRESET_CHOICE" ]]; then
  choice="$PRESET_CHOICE"
  echo "Choose target [1-2]: $choice"
else
  read -r -p "Choose target [1-2]: " choice
fi

MODE="app"
APP_NAME=""
MESSAGE=""
URL_PATTERN=""
OPEN_URL=""
TARGET_NAME=""

case "$choice" in
  1)
    APP_NAME="Claude"
    MESSAGE="请继续刚才被打断的任务，沿着原计划继续，不要从头解释。"
    TARGET_NAME="claude-desktop"
    ;;
  2)
    read -r -p "Mode (app/browser) [app]: " custom_mode
    MODE="${custom_mode:-app}"
    read -r -p "App name: " APP_NAME
    read -r -p "Message to send: " MESSAGE
    read -r -p "Name for log file [custom]: " TARGET_NAME
    TARGET_NAME="${TARGET_NAME:-custom}"
    if [[ "$MODE" == "browser" ]]; then
      read -r -p "URL pattern (optional): " URL_PATTERN
      read -r -p "Open URL (optional): " OPEN_URL
    fi
    ;;
  *)
    echo "Invalid choice."
    exit 1
    ;;
esac

REPEAT_COUNT="6"
INTERVAL_SPEC="5m"
submit_answer="Y"
AFTER_SPEC=""
USER_TIME_INPUT=""

if [[ "$choice" != "2" ]]; then
  echo
  echo "Trying to detect cooldown from the current $APP_NAME window..."
  DEBUG_RUN_DIR="$DEBUG_DIR/${TARGET_NAME}-$(date '+%Y%m%d-%H%M%S')"
  mkdir -p "$DEBUG_RUN_DIR"
  DETECT_RESULT="$(detect_after_from_app "$APP_NAME" "$DEBUG_RUN_DIR" || true)"
  AFTER_SPEC="$(parse_kv "$DETECT_RESULT" "DURATION_SPEC")"
  DETECT_METHOD="$(parse_kv "$DETECT_RESULT" "METHOD")"
  DETECT_MATCH="$(parse_kv "$DETECT_RESULT" "MATCH")"

  if [[ -n "$AFTER_SPEC" ]]; then
    echo "Detected wait time: $AFTER_SPEC"
    echo "First retry at: $(display_target_time "$AFTER_SPEC")"
    if [[ -n "$DETECT_MATCH" ]]; then
      echo "Matched text: $DETECT_MATCH"
    fi
    if [[ -n "$DETECT_METHOD" ]]; then
      echo "Detection method: $DETECT_METHOD"
    fi
  else
    echo "Auto-detect failed. Make sure the limit message is visible in the current window."
    echo "Debug files saved to: $DEBUG_RUN_DIR"
    if printf '%s\n' "$DETECT_RESULT" | grep -q '不允许辅助访问'; then
      echo
      echo "macOS blocked UI access."
      echo "Open System Settings -> Privacy & Security -> Accessibility"
      echo "Allow your terminal app there, then try again."
      echo
      echo "You can also allow Automation if macOS asks for controlling Claude."
    fi
    read -r -p "Target reset time or delay? (example: 1pm, 13:00, 3h): " USER_TIME_INPUT
    AFTER_SPEC="$(resolve_after_spec "$USER_TIME_INPUT")"
    if [[ -z "$AFTER_SPEC" ]]; then
      echo "Could not understand that time. Please use formats like 1pm, 13:00, 13:00pm, 3h, 2h30m."
      read -r -p "Target reset time or delay: " USER_TIME_INPUT
      AFTER_SPEC="$(resolve_after_spec "$USER_TIME_INPUT")"
    fi
    if [[ -z "$AFTER_SPEC" ]]; then
      echo "Still could not parse the time."
      exit 1
    fi
    echo "First retry at: $(display_target_time "$AFTER_SPEC")"
  fi
else
  read -r -p "Target reset time or delay? (example: 1pm, 13:00, 3h): " USER_TIME_INPUT
  AFTER_SPEC="$(resolve_after_spec "$USER_TIME_INPUT")"
  if [[ -z "$AFTER_SPEC" ]]; then
    echo "Could not understand that time."
    exit 1
  fi
  echo "First retry at: $(display_target_time "$AFTER_SPEC")"
  read -r -p "How many attempts? [6]: " REPEAT_COUNT
  read -r -p "Interval between attempts? [5m]: " INTERVAL_SPEC
  read -r -p "Press Enter automatically? [Y/n]: " submit_answer
fi

REPEAT_COUNT="${REPEAT_COUNT:-6}"
INTERVAL_SPEC="${INTERVAL_SPEC:-5m}"
SUBMIT_FLAG=""
if [[ "${submit_answer:-Y}" =~ ^[Nn]$ ]]; then
  SUBMIT_FLAG="--no-submit"
fi

TIMESTAMP="$(date '+%Y%m%d-%H%M%S')"
LOG_FILE="$LOG_DIR/claude-auto-continue-${TARGET_NAME}-${TIMESTAMP}.log"

CMD=(
  "$RUNNER"
  --mode "$MODE"
  --app "$APP_NAME"
  --after "$AFTER_SPEC"
  --repeat "$REPEAT_COUNT"
  --interval "$INTERVAL_SPEC"
  --message "$MESSAGE"
)

if [[ -n "$SUBMIT_FLAG" ]]; then
  CMD+=("$SUBMIT_FLAG")
fi

if [[ -n "$URL_PATTERN" ]]; then
  CMD+=(--url-pattern "$URL_PATTERN")
fi

if [[ -n "$OPEN_URL" ]]; then
  CMD+=(--open-url "$OPEN_URL")
fi

nohup "${CMD[@]}" >"$LOG_FILE" 2>&1 </dev/null &
PID=$!

echo
echo "Started."
echo "PID: $PID"
echo "Log: $LOG_FILE"
echo
echo "You can close this window now."
sleep 3
