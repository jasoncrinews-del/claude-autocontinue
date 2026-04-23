#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE_FILE="$ROOT_DIR/ai-auto-continue-menu.swift"
BIN_FILE="$ROOT_DIR/ai-auto-continue-menu"
LOG_FILE="$HOME/Library/Logs/claude-auto-continue-menu.log"

if [[ ! -x "$BIN_FILE" || "$SOURCE_FILE" -nt "$BIN_FILE" ]]; then
  /usr/bin/swiftc "$SOURCE_FILE" -o "$BIN_FILE"
fi

nohup "$BIN_FILE" >"$LOG_FILE" 2>&1 </dev/null &
