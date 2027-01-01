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


def digest(text: str) -> None:
    items = findings(text)
    if not items:
        print('::notice::Analyzer report: no findings.')
        return
    counts: dict[str, int] = {}
    for item in items:
        counts[item.split(' ', 1)[0]] = counts.get(item.split(' ', 1)[0], 0) + 1
    summary = ', '.join(f'{n} {k}' for k, n in sorted(counts.items()))
    body = '\n'.join(items)
    if len(body) > 55000:
        body = body[:55000] + '\n… (truncated)'
    # A real newline would end the workflow command; the body must stay on one
    # line with %0A escapes, otherwise GitHub keeps only the first line.
    print(f'::error::Analyzer report ({summary}) — {escape(body)}')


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
