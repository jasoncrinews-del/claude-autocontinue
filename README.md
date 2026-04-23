# Claude Auto Continue

A lightweight macOS utility that automatically waits out Claude rate-limit cooldowns and sends a follow-up message when your quota resets.

> **⚠️ Disclaimer**
>
> This tool does **not** bypass any provider rate limits. It is purely a UI-automation helper for your own Mac. You are responsible for complying with the terms of service of any AI platform you use. The authors assume no liability for how you choose to use this software.

## What it does

1. Reads the cooldown message visible in the Claude Desktop window.
2. Automatically parses the wait time (e.g. `2h`, `3h30m`, `resets at 1:00 PM`).
3. Keeps your Mac awake while it waits.
4. Brings Claude back to the front and sends your custom message when the time is up.
5. Optionally retries every N minutes in case the first attempt is still inside the cooldown window.

A tiny menu-bar app is also included so you can see the current state at a glance.

## Requirements

- **macOS** 11.0+ (Big Sur or later)
- **Xcode Command Line Tools** (provides `swiftc`)
  ```bash
  xcode-select --install
  ```
- **Python 3** (pre-installed on macOS 12.3+)
- **Claude Desktop** (or any other app you want to target)

## Quick start

### Option A — Double-click (no terminal needed)

1. Clone or download this repository.
2. Run `make build` once (or `swiftc` will run automatically on first use).
3. Keep Claude Desktop open with the cooldown message visible.
4. Double-click **`launch-claude-desktop.command`**.
5. The script will try to read the cooldown time automatically. If it fails, it will ask you to enter it manually.

### Option B — Terminal

```bash
git clone https://github.com/YOURNAME/claude-auto-continue.git
cd claude-auto-continue
make build

# Interactive mode
./ai-auto-continue.command

# Or directly specify parameters
./ai-auto-continue.sh \
  --mode app \
  --app "Claude" \
  --after 3h \
  --repeat 6 \
  --interval 5m \
  --message "Please continue from the previous task."
```

### Option C — Install to PATH

```bash
make install        # installs to ~/.local/bin by default
# or
INSTALL_DIR=/usr/local/bin make install
```

## Menu bar helper

```bash
make build
./launch-menu-bar.command
```

The menu bar icon shows:
- Current state (Waiting / Running / Sent / Done)
- Next retry time
- One-click access to logs and status file

## Useful options

| Flag | Description |
|------|-------------|
| `--after DURATION` | Delay before first attempt. Examples: `3h`, `90m`, `2h30m`. |
| `--repeat N` | Number of retry attempts. Default: `1`. |
| `--interval DURATION` | Delay between retries. Default: `5m`. |
| `--message TEXT` | Message to paste. Default: `"Please continue from the previous task."` |
| `--no-submit` | Paste only; do not press Enter. |
| `--dry-run` | Print the schedule without sending anything. |
| `--no-caffeinate` | Do not keep the Mac awake while waiting. |

## Permissions

The first time you run the tool, macOS will ask for accessibility privileges.

1. Open **System Settings → Privacy & Security → Accessibility**
2. Add and enable your terminal app (e.g. Terminal.app, iTerm2, or the `.command` launcher)
3. If a dialog pops up asking to control **Claude**, click **Allow**

You only need to do this once.

## How it works

The tool uses three detection strategies, falling back automatically:

1. **Accessibility API** (`System Events`) — reads text exposed by the Claude UI.
2. **Window OCR** (`Vision` framework) — takes a screenshot of the Claude window and performs on-device text recognition.
3. **Manual input** — if both automatic methods fail, the script prompts you for the cooldown time.

All image processing happens **locally on your Mac**. No data is uploaded anywhere.

## Privacy & security

- Screenshots are saved temporarily to `/tmp` and deleted immediately after OCR.
- Debug images (only when auto-detect fails) are stored in `~/Library/Logs/claude-auto-continue-debug/`.
- The tool uses your macOS pasteboard to insert the message, which will overwrite whatever is currently on the clipboard.
- No network requests are made by this tool.

## Troubleshooting

### "macOS blocked UI access"
Grant **Accessibility** permission to your terminal app in System Settings, then try again.

### Auto-detect always fails
- Make sure the cooldown message is **fully visible** in the Claude window.
- Try maximizing the window so the text is large enough for OCR.
- Check the debug files in `~/Library/Logs/claude-auto-continue-debug/`.

### Message is pasted in the wrong place
Claude Desktop must be the active frontmost window when the timer fires. Do not hide or minimize it.

### Menu bar shows "CAC: Idle" even though a job is running
The menu bar reads `~/Library/Application Support/Claude Auto Continue/status.json`. If you launched the job from a different user account or after moving the binary, the path may differ. Restart the menu bar helper.

## Uninstall

```bash
make uninstall          # removes from ~/.local/bin
```

Or simply delete the folder if you never ran `make install`.

## License

MIT — see [LICENSE](LICENSE).
