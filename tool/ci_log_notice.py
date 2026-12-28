#!/usr/bin/env python3
"""Print the tail of a log as one GitHub notice annotation.

Used by the emulator smoke test, where the step log and artifacts are not
always downloadable but annotations are.
"""
import sys
from pathlib import Path


def escape(value: str) -> str:
    return value.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')


def main() -> None:
    text = Path(sys.argv[1]).read_text(encoding='utf-8', errors='replace')
    print(f'::notice title=flutter test tail::{escape(text[-6000:])}')


if __name__ == '__main__':
    main()
