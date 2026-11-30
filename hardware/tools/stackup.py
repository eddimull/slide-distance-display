"""Shared stackup switch for the routing tools.

IN2_PLANE = True : In2.Cu is a solid +3V3 plane; signals route on F.Cu and B.Cu, and every
                   +3V3 SMD pad gets a fan-out via (like GND to In1).
IN2_PLANE = False: In2.Cu is a third routing layer; +3V3 is routed as traces and In2 gets a
                   +3V3 fill after routing.

rev 0.2 uses the plane. A board folder can override it with a file `stackup.txt` holding
`IN2_PLANE = False` (rev03/main does: its antenna band and module leave too little room on
two signal layers).
"""
import os
import sys

sys.path.insert(0, "/work/tools")
import board  # noqa: E402

IN2_PLANE = True
_cfg = os.path.join(board.DIR, "stackup.txt")
if os.path.exists(_cfg):
    for line in open(_cfg):
        k, _, v = line.partition("=")
        if k.strip() == "IN2_PLANE":
            IN2_PLANE = v.strip() == "True"
