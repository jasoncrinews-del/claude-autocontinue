#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"

echo "Claude Auto Continue — Installer"
echo "================================"
echo

# Check prerequisites
echo "Checking prerequisites..."

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 is required but not found."
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "ERROR: swiftc (Xcode Command Line Tools) is required but not found."
  echo "Install with: xcode-select --install"
  exit 1
fi

if ! command -v osascript >/dev/null 2>&1; then
  echo "ERROR: This tool only works on macOS."
  exit 1
fi

echo "OK: python3, swiftc, and macOS detected."
echo

# Build binaries
echo "Building Swift binaries..."
cd "$ROOT_DIR"
make build

# Install
echo "Installing scripts to $INSTALL_DIR ..."
mkdir -p "$INSTALL_DIR"

cp \
  "$ROOT_DIR/ai-auto-continue.sh" \
  "$ROOT_DIR/ai-auto-continue.command" \
  "$ROOT_DIR/ai-cooldown-detect.py" \
  "$ROOT_DIR/window-ocr" \
  "$ROOT_DIR/ai-auto-continue-menu" \
  "$ROOT_DIR/launch-claude-desktop.command" \
  "$ROOT_DIR/launch-menu-bar.command" \
  "$INSTALL_DIR/"

chmod +x "$INSTALL_DIR"/ai-auto-continue.sh
chmod +x "$INSTALL_DIR"/ai-auto-continue.command
chmod +x "$INSTALL_DIR"/ai-cooldown-detect.py
chmod +x "$INSTALL_DIR"/window-ocr
chmod +x "$INSTALL_DIR"/ai-auto-continue-menu
chmod +x "$INSTALL_DIR"/launch-claude-desktop.command
chmod +x "$INSTALL_DIR"/launch-menu-bar.command

echo
echo "Installation complete!"
echo
echo "Make sure $INSTALL_DIR is in your PATH:"
echo '  export PATH="$HOME/.local/bin:$PATH"'
echo
echo "Quick start:"
echo "  1. Keep Claude Desktop open with a cooldown message visible."
echo "  2. Double-click 'launch-claude-desktop.command' or run:"
echo "     $INSTALL_DIR/ai-auto-continue.command"
echo
echo "Menu bar helper:"
echo "  $INSTALL_DIR/launch-menu-bar.command"
echo
