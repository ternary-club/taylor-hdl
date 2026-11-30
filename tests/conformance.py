import os
import pathlib
import runpy
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TAYLOR_DIR = pathlib.Path(os.environ.get("TAYLOR_DIR", ROOT.parent / "taylor")).resolve()

os.environ["TAYLOR"] = os.environ.get("TAYLOR_HDL", str(ROOT / "build" / "taylor-hdl"))
os.environ.setdefault("TERRYC", str(ROOT.parent / "terryc" / "build" / "terryc"))
sys.argv = [str(TAYLOR_DIR / "tests" / "conformance.py")]
runpy.run_path(sys.argv[0], run_name="__main__")
