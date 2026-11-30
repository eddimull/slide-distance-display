# JLCPCB order: SlidePod rev 0.3 (main board + ToF fin)

There are two separate orders: the main board is a rigid 4-layer PCB, and the fin is a flex
PCB, which JLC quotes on its own page. Regenerate the files after any board change with
`sh rev03/fab.sh` (from `hardware/`). Run each board's DRC first (`rev03/main/route.sh` ends with
one, `rev03/fin/build.sh` runs one).

| Board | Files (in `rev03/<board>/fab/`) | Size | Notes |
|---|---|---|---|
| Main | `slidepod-main-gerbers.zip`, `-bom.csv` (25 lines), `-cpl.csv` (46 placements) | 36 × 20 mm, 4 layers | parts on both sides |
| Fin | `slidepod-fin-gerbers.zip`, `-bom.csv` (3 lines), `-cpl.csv` (4 placements) | 16.8 × 10.8 mm flex, 2 layers | parts on the front only |

The rev 0.2 notes (`hardware/fab/JLCPCB_ORDER.md`) cover the upload steps, the customs
description and the placement preview in detail. Below are only the differences.

---

## Main board

**PCB options:** 4 layers, **1.0 mm thick** (the mount is sized for it), HASL with lead,
quantity 5. The vias are 0.45/0.2 mm, the standard process.

**Assembly:** Standard PCBA, **both sides**.
- **Top (7 parts):** U1 (ESP32-S3), J1 (USB-C), SW3, LED1–LED3, D3.
- **Bottom (39 parts):** everything else, including U7 (IMU) and J3 (fin connector).

**Parts new in rev 0.3: check stock and placement**

| LCSC | Part | Ref | Side | Check |
|---|---|---|---|---|
| C221659 | C&K JS102011JCQN vertical slide switch | SW3 | Top | Extended part, ~1k in stock when picked. Check that the lever stands up from the board. |
| C5741854 | Hirose FH34SRJ-8S-0.5SH(99) | J3 | Bottom | Its mouth must face the board's **front** edge (the antenna end), and its flip-lock the module side. |

**Placement corrections:** U1 (−2.5 mm toward the antenna) and J1 (1.1 mm toward the mouth)
are corrected in `export_jlc.py`, now keyed by LCSC number, and turned with the part.
- U1 is rotated 90° here, so its correction lands in X.
- The bottom-side rotation offsets (U3, U4, U6, Q1) were measured on the top side. They still
  need checking in the preview, as on rev 0.2.
- Also check U7's pin 1 (bottom side on this board) and D2's cathode bar.

**Not in the BOM:**
- BT1/BT2: solder pads for the battery leads.
- TP1–TP9: test points.
- TH1–TH3: tooling holes.

**Known DRC warnings (not blockers):**
- The module's silkscreen is clipped at the front edge, because the antenna sits flush with it.
- The three tooling holes have no schematic symbol.

## Fin (flex PCB)

Order it under **Flex PCB**, with these options:

| Option | Value |
|---|---|
| Layers | 2 |
| Thickness | 0.11 mm (the standard 2-layer flex) |
| Copper | 1/3 or 1/2 oz |
| Surface finish | ENIG (the tail's contacts need gold) |
| Coverlay | yellow (default) |
| **Stiffener** | **FR4, 0.6 mm**, on the **back** (B side) over the outline on `User.1`: the sensor area and the tab, up to the fold |
| **Stiffener** | **Polyimide**, on the **front** (F side, opposite the contacts) over the outline on `User.2`, 4 mm at the tail end. Choose the thickness for **0.30 mm total** at the contacts (JLC's gold-finger option; about 0.2 mm for a 0.11 mm flex). |
| Quantity | 5 (or 10: it's cheap, and a spare fin is useful) |

- The stiffener outlines and labels are in the Gerbers as `slidepod-fin-User_1.gbr` (FR4) and
  `-User_2.gbr` (PI). Say so in the order remark: "FR4 stiffener 0.6 mm on bottom per User_1
  layer; PI stiffener on top per User_2 layer, total thickness 0.30 mm at gold fingers".
- **The contacts are on the back (B side).** That's deliberate: after the 90° fold, that order
  matches J3.
- **Assembly:** U1 (VL53L4CD, C3178291, Extended), C1–C3, all on the front. If JLC's flex
  assembly isn't offered for this order, order the bare flex and hand-solder the four parts:
  the sensor is LGA, so use hot air or a hotplate.
- **U1 rotation:** the CPL has 0°. The VL53L1CX on rev 0.1/0.2 needed +180 in the JLC preview,
  and the L4CD's model is likely the same. Check its pin-1 mark before confirming.

## Assembly

1. Solder the battery's protection-board leads to BT1 (+) and BT2 (−) on the main board's back
   edge. Check the polarity against the cell before soldering.
2. Fold the fin's tail 90° along the fold line (it's on `F.Fab`). Fold it away from the
   sensor, once only, with a radius of about 0.5 mm: no hard crease.
3. Open J3's flip-lock (at the back of the connector). Slide the tail in, contacts facing
   either way, until it stops (about 3 mm), then close the lock. The tail must go in before
   the board goes into the mount: J3 is in the 2 mm gap behind the board.
4. Battery into the tray, then the board and fin together: the fin drops into its slot in the
   front wall while the tail passes through the notch in the front ledge.
5. Flash with `-DSLIDEPOD_REV=3`.
