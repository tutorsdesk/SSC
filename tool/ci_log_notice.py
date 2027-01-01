#!/usr/bin/env python3
"""Print the tail of a log as one GitHub annotation.

Used by the emulator smoke test, where the step log and artifacts are not
always downloadable but annotations are.

    ci_log_notice.py <log file> [title] [--error]

The title defaults to "flutter test tail"; with --error the tail is posted as
a failure annotation instead of a notice, so the reason for a failed step is
readable on the check itself.
"""
import sys
from pathlib import Path

TAIL = 6000


def escape(value: str) -> str:
    return value.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    as_error = '--error' in sys.argv[1:]
    path = Path(args[0])
    title = args[1] if len(args) > 1 else 'flutter test tail'
    text = path.read_text(encoding='utf-8', errors='replace') if path.exists() else ''
    if not text.strip():
        text = f'{path.name} is empty or missing'
    level = 'error' if as_error else 'notice'
    print(f'::{level} title={title}::{escape(text[-TAIL:])}')


if __name__ == '__main__':
    main()
