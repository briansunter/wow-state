"""Entry point for `python3 -m wow_state`."""

from __future__ import annotations

import sys

from .reader import main

if __name__ == "__main__":
    sys.exit(main())
