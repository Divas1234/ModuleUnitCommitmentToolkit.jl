"""Pytest bootstrap for the Python GUI/tooling tests.

Ensures the repository root is importable so `import gui.build_html` /
`import gui.server` resolve regardless of the invocation directory, and treats
`gui`/`test` as namespace packages (they intentionally live without
`__init__.py`).
"""

import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
if ROOT not in sys.path:
    sys.path.insert(0, ROOT)
