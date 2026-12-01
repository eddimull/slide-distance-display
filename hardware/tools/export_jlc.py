"""Write JLCPCB assembly files from slidepod.kicad_pcb and the kicad-cli position file.

  fab/slidepod-bom.csv   Comment, Designator, Footprint, LCSC Part #
  fab/slidepod-cpl.csv   Designator, Mid X, Mid Y, Layer, Rotation

Parts with the same LCSC part number are merged onto one BOM line (avoids
"multiple lines matched to the same part" warning in JLCPCB's BOM upload).
Parts that are DNP or excluded from the BOM (test points) are left out.

Rotation and position offsets calibrated from the first physical order (2026-11-07), top side only.
rev 0.2 adds bottom-side parts: their rotations are unverified, check every one in the JLC preview.
JLCPCB rotations are CCW-positive; offsets are added to the kicad-cli CPL value.
Position offsets are in mm in CPL coordinates (kicad-cli negates Y vs. KiCad board).
Re-verify both tables in the placement preview on each new order.
"""
import csv
import math
import sys
from collections import OrderedDict

import pcbnew

sys.path.insert(0, "/work/tools")
import board  # noqa: E402
import circuit  # noqa: E402

# Rotation offsets (degrees, CCW-positive) added to the kicad-cli CPL rotation.
# "90° clockwise in preview" = -90° CCW = +270° mod 360.
# Keyed on LCSC number. Verified against the first physical order's placement preview.
LCSC_ROT_OFFSET = {
    "C47546":  90,   # BAT54S SOT-23: CPL 90 → 180
    "C15127":  90,   # AO3401A SOT-23: CPL 90 → 180
    "C424093": 270,  # MCP73831 SOT-23-5: CPL 0 → 270 (90° CW)
    "C82942":  270,  # ME6211 SOT-23-5: CPL 0 → 270 (90° CW)
    "C841192": 270,  # RT9080 SOT-23-5: assumed like the ME6211, not yet seen in a preview
    "C561513": 180,  # XKB TS-1186E side tact: CPL 0 → 180 (stem to the board edge, JLC preview)
    "C7519":   270,  # USBLC6-2SC6 SOT-23-6: CPL 0 → 270 (90° CW)
    "C116490": 180,  # MCP6001 SOT-23-5: CPL 0 → 180
    "C190004": 180,  # VL53L1CX LGA-12: CPL 0 → 180
    "C3178291": 180, # VL53L4CD (rev 0.3 fin): same as the L1CX, checked in JLC's preview
}

# Extra rotation for parts placed on the BOTTOM side, keyed on LCSC number, on top of
# LCSC_ROT_OFFSET. Measured in JLC's placement preview for rev 0.3 (2026-11-30): with only
# the top-side offsets these models came out turned 180 deg on the bottom (pin 1 on the
# corner opposite the footprint's pin-1 mark). U6 (C7519) and J3 (C5741854) were right.
# Rev 0.2's bottom parts were never checked this way: re-check its preview if it's reordered.
BOTTOM_ROT_FIX = {
    "C424093": 180,  # MCP73831 SOT-23-5
    "C82942":  180,  # ME6211 SOT-23-5
    "C841192": 180,  # RT9080 SOT-23-5: assumed like the ME6211
    "C967633": 180,  # LSM6DS3TR-C LGA-14
    "C15127":  90,   # AO3401A SOT-23 (CPL 270: pin 1 on the silk triangle, bottom-left)
    "C8598":   180,  # B5819W SOD-123
}

# X/Y position offsets (mm) in CPL coordinates (kicad-cli negates Y vs. KiCad board),
# for when the JLCPCB part model origin differs from the KiCad footprint origin.
# Keyed on LCSC number (designators repeat across boards: the fin's U1 is the ToF sensor):
# ((dx, dy), rot) where rot is the CPL rotation (from kicad-cli, before LCSC_ROT_OFFSET) the
# offset was measured at. The offset is a property of the part, so it is turned with the
# part: rev 0.2 turned J1 by 180 deg vs rev 0.1, which flips its offset.
# Top-side parts only (calibrated on the top). Re-verify in the placement preview on each order.
CPL_XY_OFFSET = {
    "C2913206": ((0.0, -2.5), 0),     # ESP32-S3-MINI-1: model origin shifted toward antenna end
    "C165948": ((1.1, 0.0), -90),     # USB-C TYPE-C-31-M-12: signal pins sat 1.1 mm short of
}                                     #   pads (toward the mouth), measured with the mouth -X


def xy_offset(lcsc, rot):
    """CPL offset for a part placed at CPL rotation rot (CCW-positive, CPL axes are Y-up)."""
    if lcsc not in CPL_XY_OFFSET:
        return 0.0, 0.0
    (dx, dy), rot0 = CPL_XY_OFFSET[lcsc]
    a = math.radians(rot - rot0)
    c, s = round(math.cos(a), 9), round(math.sin(a), 9)
    return dx * c - dy * s, dx * s + dy * c


parts = {p.ref: p for p in circuit.PARTS}
b = pcbnew.LoadBoard(board.f("kicad_pcb"))

# Group by LCSC part number so each physical part gets exactly one BOM line.
lcsc_groups = OrderedDict()  # lcsc_key -> {value, footprint, refs}
placed = set()
no_lcsc = []
for fp in sorted(b.GetFootprints(), key=lambda f: f.GetReference()):
    ref = fp.GetReference()
    if fp.IsDNP() or fp.IsExcludedFromBOM():
        continue
    p = parts[ref]
    fpname = fp.GetFPID().GetLibItemName().wx_str()
    if not p.lcsc:
        no_lcsc.append(ref)
        key = f"_NO_LCSC_{ref}"
    else:
        key = p.lcsc
    if key not in lcsc_groups:
        lcsc_groups[key] = {"value": p.value, "footprint": fpname, "refs": []}
    lcsc_groups[key]["refs"].append(ref)
    placed.add(ref)

with open(f"{board.DIR}/fab/{board.NAME}-bom.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["Comment", "Designator", "Footprint", "LCSC Part #"])
    for key, g in lcsc_groups.items():
        lcsc = "" if key.startswith("_NO_LCSC_") else key
        w.writerow([g["value"], ",".join(g["refs"]), g["footprint"], lcsc])

with open(f"{board.DIR}/fab/{board.NAME}-pos.csv") as f, open(f"{board.DIR}/fab/{board.NAME}-cpl.csv", "w", newline="") as g:
    w = csv.writer(g)
    w.writerow(["Designator", "Mid X", "Mid Y", "Layer", "Rotation"])
    for row in csv.DictReader(f):
        ref = row["Ref"]
        if ref not in placed:
            continue
        lcsc = parts[ref].lcsc
        rot = float(row["Rot"]) + LCSC_ROT_OFFSET.get(lcsc, 0)
        if row["Side"] != "top":
            rot += BOTTOM_ROT_FIX.get(lcsc, 0)
        rot %= 360
        if lcsc in CPL_XY_OFFSET and row["Side"] != "top":
            raise SystemExit(f"{ref}: CPL_XY_OFFSET is calibrated for the top side only")
        dx, dy = xy_offset(lcsc, float(row["Rot"]))
        x = float(row["PosX"]) + dx
        y = float(row["PosY"]) + dy
        w.writerow([ref, f"{x:.6f}mm", f"{y:.6f}mm",
                    "Top" if row["Side"] == "top" else "Bottom", f"{rot:.6f}"])

n_lines = len(lcsc_groups)
print(f"BOM: {n_lines} lines, {len(placed)} placements; no LCSC # yet: {', '.join(no_lcsc) or 'none'}")
