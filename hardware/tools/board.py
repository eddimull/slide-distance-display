"""Which board the tools work on.

The tools run inside the KiCad container with hardware/ mounted at /work. By default they
work on rev 0.2 (/work/slidepod.*, circuit in tools/circuit.py). A board folder elsewhere
sets SLIDEPOD_BOARD (its path inside the container, e.g. /work/rev03/main) and
SLIDEPOD_NAME (the file stem, e.g. slidepod-main); tools/kicad.sh passes both through.
If the folder has its own circuit.py, `import circuit` finds that one first.
"""
import os
import sys

DIR = os.environ.get("SLIDEPOD_BOARD", "/work").rstrip("/")
NAME = os.environ.get("SLIDEPOD_NAME", "slidepod")


def f(ext):
    """Path of this board's file with the given extension, e.g. f('kicad_pcb')."""
    return f"{DIR}/{NAME}.{ext}"


if os.path.exists(os.path.join(DIR, "circuit.py")):
    # ahead of /work/tools (rev 0.2's circuit.py), even if DIR is already on the path
    if DIR in sys.path:
        sys.path.remove(DIR)
    sys.path.insert(0, DIR)
