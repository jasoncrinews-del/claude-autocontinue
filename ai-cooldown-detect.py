#!/usr/bin/env python3

from __future__ import annotations

import re
import sys
from datetime import datetime, timedelta


KEYWORDS = (
    "try again",
    "retry",
    "limit",
    "cooldown",
    "available again",
    "usage limit",
    "rate limit",
    "reset",
    "resets",
    "wait",
    "until",
    "后再试",
    "后重试",
    "稍后",
    "限制",
    "额度",
    "恢复",
    "解除",
    "可继续",
    "重置",
)


def normalize(text: str) -> str:
    text = text.replace("\r", "\n")
    text = re.sub(r"[ \t]+", " ", text)
    text = re.sub(r"\n+", "\n", text)
    return text.strip()


def has_keyword(text: str) -> bool:
    lowered = text.lower()
    return any(keyword in lowered for keyword in KEYWORDS)


def build_duration_spec(total_seconds: int) -> str:
    total_seconds = max(total_seconds, 60)
    minutes = (total_seconds + 59) // 60
    hours, minutes = divmod(minutes, 60)
    if hours and minutes:
      return f"{hours}h{minutes}m"
    if hours:
      return f"{hours}h"
    return f"{minutes}m"


def parse_relative_duration(text: str) -> tuple[int, str] | None:
    candidates: list[tuple[int, str]] = []

    combo_patterns = [
        re.compile(
            r"(?P<h>\d{1,3})\s*(?:hours?|hrs?|hr|h|小时)\s*(?P<m>\d{1,3})\s*(?:minutes?|mins?|min|m|分钟)"
        ),
        re.compile(
            r"(?P<h>\d{1,3})\s*(?:hours?|hrs?|hr|h|小时)"
        ),
        re.compile(
            r"(?P<m>\d{1,4})\s*(?:minutes?|mins?|min|m|分钟)"
        ),
    ]

    for pattern in combo_patterns:
        for match in pattern.finditer(text):
            hours = int(match.groupdict().get("h") or 0)
            minutes = int(match.groupdict().get("m") or 0)
            total_seconds = hours * 3600 + minutes * 60
            if total_seconds > 0:
                candidates.append((total_seconds, match.group(0)))

    compact_pattern = re.compile(r"\b(?:(?P<h>\d{1,3})h)?\s*(?:(?P<m>\d{1,3})m)\b", re.IGNORECASE)
    for match in compact_pattern.finditer(text):
        hours = int(match.groupdict().get("h") or 0)
        minutes = int(match.groupdict().get("m") or 0)
        total_seconds = hours * 3600 + minutes * 60
        if total_seconds > 0:
            candidates.append((total_seconds, match.group(0)))

    about_pattern = re.compile(
        r"(?:in|after|wait|about)?\s*(?:(?P<h>\d{1,3})\s*h(?:ours?)?)?\s*(?:(?P<m>\d{1,3})\s*m(?:in(?:ute)?s?)?)",
        re.IGNORECASE,
    )
    for match in about_pattern.finditer(text):
        hours = int(match.groupdict().get("h") or 0)
        minutes = int(match.groupdict().get("m") or 0)
        total_seconds = hours * 3600 + minutes * 60
        if total_seconds > 0:
            candidates.append((total_seconds, match.group(0)))

    if not candidates:
        return None

    filtered = sorted(candidates, key=lambda item: (item[0], len(item[1])), reverse=True)
    for total_seconds, snippet in filtered:
        if 60 <= total_seconds <= 7 * 24 * 3600:
            return total_seconds, snippet

    return None


def parse_absolute_time(text: str, now: datetime) -> tuple[int, str] | None:
    patterns = [
        re.compile(r"(?:today|今天)?\s*(?:at|after|until|resets?(?:\s+at)?|恢复于|重置于)?\s*(?P<h>\d{1,2}):(?P<m>\d{2})\s*(?P<ampm>am|pm)?", re.IGNORECASE),
        re.compile(r"(?:today|今天)?\s*(?:at|after|until|resets?(?:\s+at)?|恢复于|重置于)?\s*(?P<h>\d{1,2})\s*(?P<ampm>am|pm)\b", re.IGNORECASE),
        re.compile(r"(?:today|今天)?\s*(?P<h>\d{1,2})\s*(?:点|时)(?P<m>\d{1,2})?\s*分?", re.IGNORECASE),
    ]

    for pattern in patterns:
        for match in pattern.finditer(text):
            hour = int(match.group("h"))
            minute = int(match.groupdict().get("m") or 0)
            ampm = match.groupdict().get("ampm")
            if ampm:
                lowered = ampm.lower()
                if lowered == "pm" and hour != 12:
                    hour += 12
                if lowered == "am" and hour == 12:
                    hour = 0
            if not (0 <= hour <= 23 and 0 <= minute <= 59):
                continue

            candidate = now.replace(hour=hour, minute=minute, second=0, microsecond=0)
            if candidate <= now:
                candidate += timedelta(days=1)

            total_seconds = int((candidate - now).total_seconds())
            if 60 <= total_seconds <= 24 * 3600:
                return total_seconds, match.group(0)

    return None


def main() -> int:
    raw_text = sys.stdin.read()
    text = normalize(raw_text)
    if not text:
        print("ERROR=empty_text")
        return 1

    target_text = text if has_keyword(text) else text.lower()

    should_prefer_absolute = any(
        marker in target_text.lower()
        for marker in ("reset", "resets", "available again", "until", "pm", "am", "today", "今天")
    )

    if should_prefer_absolute:
        result = parse_absolute_time(target_text, datetime.now())
        method = "absolute"
        if result is None:
            result = parse_relative_duration(target_text)
            method = "relative"
    else:
        result = parse_relative_duration(target_text)
        method = "relative"
        if result is None:
            result = parse_absolute_time(target_text, datetime.now())
            method = "absolute"

    if result is None:
        print("ERROR=no_cooldown_found")
        return 2

    total_seconds, snippet = result
    total_seconds += 60
    print(f"DURATION_SPEC={build_duration_spec(total_seconds)}")
    print(f"SECONDS={total_seconds}")
    print(f"METHOD={method}")
    print(f"MATCH={snippet.strip()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
