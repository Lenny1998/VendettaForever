"""Run the offline VendettaForever behavior tests (requires `pip install lupa`)."""

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / ".tools"))

from lupa.lua51 import LuaRuntime  # noqa: E402

os.chdir(ROOT)
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute('dofile("tests/run_tests.lua")')
