#!/usr/bin/env bash

set -euo pipefail

MODE=""
APP_NAME=""
URL_PATTERN=""
OPEN_URL=""
MESSAGE="Please continue from the previous task."
AFTER_SPEC=""
INTERVAL_SPEC="5m"
REPEAT_COUNT=1
SUBMIT=1
DRY_RUN=0
USE_CAFFEINATE=1
STATUS_DIR="$HOME/Library/Application Support/Claude Auto Continue"
STATUS_FILE="$STATUS_DIR/status.json"
HISTORY_FILE="$STATUS_DIR/history.log"

usage() {
  cat <<'EOF'
Usage:
  ai-auto-continue.sh --mode app|browser --app "App Name" --after 3h [options]

Required:
  --mode app|browser         How to resume the chat.
  --app "App Name"           App to activate, e.g. "Visual Studio Code" or "Claude".
  --after DURATION           Delay before first resume attempt. Examples: 3h, 90m, 2h30m.

Optional:
  --message TEXT             Message to send. Default: "Please continue from the previous task."
  --repeat N                 How many resume attempts to make. Default: 1.
  --interval DURATION        Delay between attempts when --repeat > 1. Default: 5m.
  --url-pattern TEXT         For browser mode, switch to the first tab whose URL contains this text.
  --open-url URL             For browser mode, open this URL before sending the message.
  --no-submit                Paste only, do not press Enter.
  --dry-run                  Print the plan without sending anything.
  --no-caffeinate            Do not keep the Mac awake while waiting.
  --help                     Show this help.

Examples:
  ./tools/ai-auto-continue.sh \
    --mode app \
    --app "Claude" \
    --after 3h \
    --message "请继续刚才被打断的任务，沿着原计划继续。"

  ./tools/ai-auto-continue.sh \
    --mode app \
    --app "Visual Studio Code" \
    --after 2h \
    --repeat 6 \
    --interval 5m \
    --message "请继续刚才的任务"
EOF
}

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

notify() {
  local title="$1"
  local body="$2"
  osascript - "$title" "$body" <<'APPLESCRIPT' >/dev/null 2>&1 || true
on run argv
  display notification (item 2 of argv) with title (item 1 of argv)
end run
APPLESCRIPT
}

escape_json() {
  python3 - "$1" <<'PY'
import json, sys
print(json.dumps(sys.argv[1]))
PY
}

write_status() {
  local state="$1"
  local detail="$2"
  local next_attempt_ts="${3:-}"
  local next_attempt_human="${4:-}"
  local now_iso
  local next_iso="null"
  local next_human_json="null"
  local detail_json
  local app_json
  local mode_json
  local message_json

  mkdir -p "$STATUS_DIR"
  now_iso="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  [[ -n "$next_attempt_ts" ]] && next_iso="\"$(date -r "$next_attempt_ts" '+%Y-%m-%dT%H:%M:%S%z')\""
  [[ -n "$next_attempt_human" ]] && next_human_json="$(escape_json "$next_attempt_human")"
  detail_json="$(escape_json "$detail")"
  app_json="$(escape_json "$APP_NAME")"
  mode_json="$(escape_json "$MODE")"
  message_json="$(escape_json "$MESSAGE")"

  cat >"$STATUS_FILE" <<EOF
{
  "state": "$(printf '%s' "$state")",
  "detail": $detail_json,
  "app_name": $app_json,
  "mode": $mode_json,
  "message": $message_json,
  "submit": $SUBMIT,
  "repeat_count": $REPEAT_COUNT,
  "interval_spec": "$(printf '%s' "$INTERVAL_SPEC")",
  "updated_at": "$now_iso",
  "pid": $$,
  "next_attempt_at": $next_iso,
  "next_attempt_human": $next_human_json
}
EOF
  printf '[%s] %s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$state" "$detail" >>"$HISTORY_FILE"
}

die() {
  echo "Error: $*" >&2
  exit 1
}

parse_duration() {
  local input="${1//[[:space:]]/}"
  local total=0

  [[ -n "$input" ]] || die "empty duration"

  while [[ -n "$input" ]]; do
    if [[ "$input" =~ ^([0-9]+)([smhd])(.*)$ ]]; then
      local value="${BASH_REMATCH[1]}"
      local unit="${BASH_REMATCH[2]}"
      input="${BASH_REMATCH[3]}"

      case "$unit" in
        s) total=$((total + value)) ;;
        m) total=$((total + value * 60)) ;;
        h) total=$((total + value * 3600)) ;;
        d) total=$((total + value * 86400)) ;;
        *) die "unsupported duration unit: $unit" ;;
      esac
    else
      die "invalid duration format: $1"
    fi
  done

  echo "$total"
}

human_duration() {
  local seconds="$1"
  local days=$((seconds / 86400))
  local hours=$(((seconds % 86400) / 3600))
  local minutes=$(((seconds % 3600) / 60))
  local secs=$((seconds % 60))
  local parts=()

  ((days > 0)) && parts+=("${days}d")
  ((hours > 0)) && parts+=("${hours}h")
  ((minutes > 0)) && parts+=("${minutes}m")
  ((secs > 0 || ${#parts[@]} == 0)) && parts+=("${secs}s")

  printf '%s' "${parts[*]}"
}

is_chromium_browser() {
  case "$1" in
    "Google Chrome"|"Chromium"|"Brave Browser"|"Microsoft Edge"|"Google Chrome Canary")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

focus_browser_target() {
  local app_name="$1"
  local url_pattern="$2"
  local open_url="$3"

  if [[ -n "$open_url" ]]; then
    open -a "$app_name" "$open_url"
    sleep 2
  fi

  if is_chromium_browser "$app_name"; then
    osascript - "$app_name" "$url_pattern" <<'APPLESCRIPT'
on run argv
  set appName to item 1 of argv
  set urlPattern to item 2 of argv

  tell application appName
    activate
    if urlPattern is not "" then
      repeat with w in windows
        set tabIndex to 1
        repeat with t in tabs of w
          try
            if (URL of t) contains urlPattern then
              set active tab index of w to tabIndex
              set index of w to 1
              return "matched"
            end if
          end try
          set tabIndex to tabIndex + 1
        end repeat
      end repeat
    end if
  end tell

  return "activated"
end run
APPLESCRIPT
    return 0
  fi

  if [[ "$app_name" == "Safari" ]]; then
    osascript - "$url_pattern" <<'APPLESCRIPT'
on run argv
  set urlPattern to item 1 of argv

  tell application "Safari"
    activate
    if urlPattern is not "" then
      repeat with w in windows
        set tabIndex to 1
        repeat with t in tabs of w
          try
            if (URL of t) contains urlPattern then
              set current tab of w to t
              set index of w to 1
              return "matched"
            end if
          end try
          set tabIndex to tabIndex + 1
        end repeat
      end repeat
    end if
  end tell

  return "activated"
end run
APPLESCRIPT
    return 0
  fi

  open -a "$app_name"
}

send_keystrokes() {
  local app_name="$1"
  local message="$2"
  local submit="$3"

  osascript - "$app_name" "$message" "$submit" <<'APPLESCRIPT'
on run argv
  set appName to item 1 of argv
  set messageText to item 2 of argv
  set shouldSubmit to item 3 of argv

  set the clipboard to messageText

  tell application appName to activate
  delay 1.2

  tell application "System Events"
    keystroke "v" using command down
    delay 0.2
    if shouldSubmit is "1" then
      key code 36
    end if
  end tell

  return "ok"
end run
APPLESCRIPT
}

resume_once() {
  if [[ "$MODE" == "browser" ]]; then
    focus_browser_target "$APP_NAME" "$URL_PATTERN" "$OPEN_URL"
    sleep 1
    send_keystrokes "$APP_NAME" "$MESSAGE" "$SUBMIT"
  else
    send_keystrokes "$APP_NAME" "$MESSAGE" "$SUBMIT"
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      MODE="${2:-}"
      shift 2
      ;;
    --app)
      APP_NAME="${2:-}"
      shift 2
      ;;
    --url-pattern)
      URL_PATTERN="${2:-}"
      shift 2
      ;;
    --open-url)
      OPEN_URL="${2:-}"
      shift 2
      ;;
    --message)
      MESSAGE="${2:-}"
      shift 2
      ;;
    --after)
      AFTER_SPEC="${2:-}"
      shift 2
      ;;
    --repeat)
      REPEAT_COUNT="${2:-}"
      shift 2
      ;;
    --interval)
      INTERVAL_SPEC="${2:-}"
      shift 2
      ;;
    --no-submit)
      SUBMIT=0
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --no-caffeinate)
      USE_CAFFEINATE=0
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

[[ "$MODE" == "app" || "$MODE" == "browser" ]] || die "--mode must be app or browser"
[[ -n "$APP_NAME" ]] || die "--app is required"
[[ -n "$AFTER_SPEC" ]] || die "--after is required"
[[ "$REPEAT_COUNT" =~ ^[1-9][0-9]*$ ]] || die "--repeat must be a positive integer"

AFTER_SECONDS="$(parse_duration "$AFTER_SPEC")"
INTERVAL_SECONDS="$(parse_duration "$INTERVAL_SPEC")"
FIRST_ATTEMPT_TS=$(( $(date +%s) + AFTER_SECONDS ))

if (( USE_CAFFEINATE == 1 )); then
  caffeinate -dimsu -w $$ >/dev/null 2>&1 &
  CAFFEINATE_PID=$!
  trap 'kill "$CAFFEINATE_PID" >/dev/null 2>&1 || true' EXIT
fi

log "Mode: $MODE"
log "App: $APP_NAME"
[[ -n "$URL_PATTERN" ]] && log "URL pattern: $URL_PATTERN"
[[ -n "$OPEN_URL" ]] && log "Open URL: $OPEN_URL"
log "First attempt in: $(human_duration "$AFTER_SECONDS")"
if (( REPEAT_COUNT > 1 )); then
  log "Retry count: $REPEAT_COUNT"
  log "Retry interval: $(human_duration "$INTERVAL_SECONDS")"
fi
if (( SUBMIT == 1 )); then
  log "Submit: yes"
else
  log "Submit: no"
fi
log "Message: $MESSAGE"
write_status "scheduled" "Waiting for the first resume attempt." "$FIRST_ATTEMPT_TS" "$(date -r "$FIRST_ATTEMPT_TS" '+%Y-%m-%d %H:%M:%S')"
notify "Claude Auto Continue" "Scheduled for $(date -r "$FIRST_ATTEMPT_TS" '+%H:%M:%S') on $APP_NAME."

if (( DRY_RUN == 1 )); then
  log "Dry run enabled; nothing will be sent."
  write_status "dry_run" "Dry run completed; nothing was sent."
  exit 0
fi

sleep "$AFTER_SECONDS"

attempt=1
while (( attempt <= REPEAT_COUNT )); do
  log "Running resume attempt $attempt/$REPEAT_COUNT"
  write_status "running" "Running resume attempt $attempt/$REPEAT_COUNT."
  notify "Claude Auto Continue" "Running attempt $attempt/$REPEAT_COUNT for $APP_NAME."

  if resume_once; then
    log "Resume attempt $attempt finished."
    write_status "attempt_finished" "Resume attempt $attempt/$REPEAT_COUNT finished."
    notify "Claude Auto Continue" "Attempt $attempt/$REPEAT_COUNT finished for $APP_NAME."
  else
    log "Resume attempt $attempt failed."
    write_status "attempt_failed" "Resume attempt $attempt/$REPEAT_COUNT failed."
    notify "Claude Auto Continue" "Attempt $attempt/$REPEAT_COUNT failed for $APP_NAME."
  fi

  if (( attempt < REPEAT_COUNT )); then
    NEXT_ATTEMPT_TS=$(( $(date +%s) + INTERVAL_SECONDS ))
    write_status "scheduled" "Waiting for retry $((attempt + 1))/$REPEAT_COUNT." "$NEXT_ATTEMPT_TS" "$(date -r "$NEXT_ATTEMPT_TS" '+%Y-%m-%d %H:%M:%S')"
    sleep "$INTERVAL_SECONDS"
  fi

  attempt=$((attempt + 1))
done

log "All scheduled resume attempts completed."
write_status "completed" "All scheduled resume attempts completed."
notify "Claude Auto Continue" "All scheduled attempts completed for $APP_NAME."
