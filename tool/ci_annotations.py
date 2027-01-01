#!/usr/bin/env python3
"""Expose analyzer errors via GitHub checks as well as downloadable log artifacts.

Usage:
    ci_annotations.py analyze.log            # one annotation per error (max 10/step)
    ci_annotations.py --digest analyze.log   # ONE annotation with every finding

GitHub only keeps about ten annotations per step, so a run with more problems
hides the rest. The digest mode folds the whole report into a single
annotation, which is the only way to read all of it from the run itself.
"""
import re
import sys
from pathlib import Path

# A finding line from `flutter analyze` looks like:
#   error • message • path/to/file.dart:12:3 • rule_name
FINDING = re.compile(r'^(error|warning|info)\s*•\s*(.*?)\s*•\s*(.+?):(\d+):(\d+)\s*•\s*(.*)$')


def escape(value: str) -> str:
    return value.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')


def findings(text: str) -> list[str]:
    out = []
    for line in text.splitlines():
        match = FINDING.match(line.strip())
        if not match:
            continue
        severity, message, path, row, _, rule = match.groups()
        out.append(f'{severity} {path}:{row} {rule} — {message}')
    return out


# Rules whose findings are upstream churn rather than this app's bugs; they
# are counted, not listed, so the report stays inside the annotation limit.
NOISE = {'deprecated_member_use'}

# GitHub keeps roughly ten annotations per step and truncates a message near
# 4 KB, so the report ships as a handful of numbered parts.
CHUNK = 3600
MAX_PARTS = 7


def digest(text: str) -> None:
    items = findings(text)
    if not items:
        print('::notice::Analyzer report: no findings.')
        return
    counts: dict[str, int] = {}
    interesting: list[str] = []
    muted: dict[str, int] = {}
    for item in items:
        severity = item.split(' ', 1)[0]
        counts[severity] = counts.get(severity, 0) + 1
        rule = item.split(' ', 3)[2] if len(item.split(' ')) > 2 else ''
        if rule in NOISE:
            muted[rule] = muted.get(rule, 0) + 1
        else:
            interesting.append(item)
    summary = ', '.join(f'{n} {k}' for k, n in sorted(counts.items()))
    if muted:
        summary += ' (' + ', '.join(f'{n} {k} not listed' for k, n in sorted(muted.items())) + ')'

    parts: list[str] = []
    current: list[str] = []
    size = 0
    for item in interesting:
        if size + len(item) + 1 > CHUNK:
            parts.append('\n'.join(current))
            current, size = [], 0
        current.append(item)
        size += len(item) + 1
    if current:
        parts.append('\n'.join(current))
    if not parts:
        parts = ['nothing beyond the muted rules']

    shown = parts[:MAX_PARTS]
    for index, part in enumerate(shown, start=1):
        label = f'Analyzer report ({summary})'
        if len(parts) > 1:
            label += f' — part {index}/{len(parts)}'
        # A warning, not an error: the gate itself already fails on errors, and
        # a green run must not look broken.
        print(f'::warning::{label} — {escape(part)}')
    if len(parts) > MAX_PARTS:
        hidden = sum(len(p.splitlines()) for p in parts[MAX_PARTS:])
        print(f'::warning::Analyzer report: {hidden} more findings did not fit; '
              'download the analyze-log artifact for the rest.')


def main() -> None:
    args = sys.argv[1:]
    as_digest = '--digest' in args
    args = [a for a in args if a != '--digest']
    if not args:
        print('::warning::ci_annotations.py: no log file given')
        return
    path = Path(args[0])
    if not path.exists():
        print(f'::notice::Analyzer report: {path} was not produced.')
        return
    text = path.read_text(encoding='utf-8', errors='replace')
    if as_digest:
        digest(text)
        return
    if 'Could not format because' in text:
        print(f'::error::{escape(text[-12000:])}')
    lines = text.splitlines()
    for i, line in enumerate(lines):
        parts = [p.strip() for p in line.split('•')]
        if len(parts) >= 4 and parts[0] == 'error':
            location = re.fullmatch(r'(.+):(\d+):(\d+)', parts[-2])
            if location:
                path_part, row, column = location.groups()
                path_part = escape(path_part).replace(',', '%2C').replace(':', '%3A')
                print(f'::error file={path_part},line={row},col={column}::{escape(parts[1])}')
                continue
        if re.search(r'\bError:|\[E\]|Some tests failed', line):
            detail = '\n'.join(lines[max(0, i-16):i+8]) if '[E]' in line else line
            print(f'::error::{escape(detail[-10000:])}')


if __name__ == '__main__':
    main()
