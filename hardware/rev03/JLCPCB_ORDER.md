# JLCPCB order: SlidePod rev 0.3 (main board + ToF fin)

There are two separate orders: the main board is a rigid 4-layer PCB, and the fin is a flex
PCB, which JLC quotes on its own page. Regenerate the files after any board change with
`sh rev03/fab.sh` (from `hardware/`). Run each board's DRC first (`rev03/main/route.sh` ends with
one, `rev03/fin/build.sh` runs one).

| Board | Files (in `rev03/<board>/fab/`) | Size | Notes |
|---|---|---|---|
| Main | `slidepod-main-gerbers.zip`, `-bom.csv` (25 lines), `-cpl.csv` (47 placements) | 36 × 20 mm, 4 layers | parts on both sides |
| Fin | `slidepod-fin-gerbers.zip`, `-bom.csv` (3 lines), `-cpl.csv` (4 placements) | 16.2 × 8.5 mm flex, 2 layers | parts on the front only |

The rev 0.2 notes (`hardware/fab/JLCPCB_ORDER.md`) cover the upload steps, the customs
description and the placement preview in detail. Below are only the differences.

---

## Main board

**PCB options:** 4 layers, **1.0 mm thick** (the mount is sized for it), HASL with lead,
quantity 5. The vias are 0.45/0.2 mm, the standard process.

**Assembly:** Standard PCBA, **both sides**.
- **Top (7 parts):** U1 (ESP32-S3), J1 (USB-C), SW1 (side-push button), LED1–LED3, D3.
- **Bottom (40 parts):** everything else, including U7 (IMU) and J3 (fin connector).

**Parts new in rev 0.3: check stock and placement**

| LCSC | Part | Ref | Side | Check |
|---|---|---|---|---|
| C561513 | XKB TS-1186E-B-A side-push tact switch, 160 gf | SW1 | Top | Extended part, ~5.8k in stock when picked. Stem must point to the board's top edge (y = 0). JLC's model needs +180 (now in `export_jlc.py`; seen in the 2026-12-01 preview). |
| C841192 | Richtek RT9080-33GJ5 LDO (2 µA) | U4 | Bottom | Extended, ~7.9k in stock. Replaces the ME6211; its rotation offsets are copied from the ME6211's, so check pin 1 in the preview. |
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

## First order (2026-11-30): what the preview showed

Cancelled by JLC support before it was made (W2026120109476136, 2026-12-01): the board was respun with a push button for the
power switch, a 2 µA regulator and J3 on the centre line, and the fin was redrawn with its
tail level with the sensor, for the flat-board mount (`hardware/mount/slidepod_mount_rev03f.py`).
The preview notes below still apply. Settings that worked, and fixes now in `export_jlc.py`:

- **Main board bottom side:** with only the top-side rotation offsets, U3, U4, U7 and D2 came
  out turned 180 deg and Q1 90 deg (pin 1 off the footprint's silk pin-1 mark). `BOTTOM_ROT_FIX`
  in `export_jlc.py` corrects them; after it, every polarised part sat on its pin-1 mark. U6
  and J3 were right. Rev 0.2's bottom parts were never checked this way.
- **Red LEDs (D3, LED1, C2286):** JLC flags the line ("multiple types of parts") and leaves it
  unticked. Tick it by hand after every BOM/CPL upload.
- **Fin sensor (C3178291):** +180 deg, like the VL53L1CX (`LCSC_ROT_OFFSET`).
- **Fin panel:** JLC assembles flex only on a panel with one side exactly 79/119/240 mm, the
  other >= 70 mm and 5 mm+ rails. Used 2 x 3 fins, column spacing 6.4, row spacing 8.3, rails
  15 mm: 70 x 79 mm (old 16.8 x 10.8 fin). For the new 16.2 x 8.5 mm fin, same orientation:
  column spacing 7.6, row spacing 11.75, rails 15 mm -> still 70 x 79 (2 x 16.2 + 7.6 + 30 = 70;
  3 x 8.5 + 2 x 11.75 + 30 = 79). Minimum 5 panels (30 fins); PCBA quantity 2 panels (12 fins). Placement
  file "single piece, please repeat".
- **Fin gold fingers:** thickness 0.3 mm; PI stiffener 0.225 mm (JLC's calculator: theoretical
  0.2295, it suggests 0.25; 0.225 gives ~0.296 mm, centred in the FH34's 0.27-0.33). FR4 0.6 mm
  (deselect the default 0.2). EDA "Other", so stiffeners are reviewed by hand: the PCB remark
  gives their sides and layers.
- **Customs:** Research/Education/DIY/Entertainment, DIY hobby circuit board.

## Second order (2026-12-01)

Carted with the same settings as the first: main 10 PCBs + 10 PCBA (both sides, $14 + $227.97),
fin 10 panels + 2 PCBA panels ($59.02 + $128.50). JLC's default "0.3mm/(0.4/0.45mm)" via option
was kept (the first order passed review with it); choosing 0.2 mm adds ~$36 plus a forced
4-wire Kelvin test and TG155. The preview showed SW1 with its stem pointing inward, fixed
there and in `export_jlc.py`; U4 (RT9080) sat on its pin-1 mark with the ME6211 offsets.

## Assembly

1. Solder the battery's protection-board leads to BT1 (+) and BT2 (−) on the main board's back
   edge. Check the polarity against the cell before soldering.
2. Fold the fin's tail 90° along the fold line (it's on `F.Fab`). Fold it away from the
   sensor, once only, with a radius of about 0.5 mm: no hard crease.
3. Open J3's flip-lock (at the back of the connector). Slide the tail in, contacts facing
   either way, until it stops (about 3 mm), then close the lock. The tail must go in before
   the board goes into the mount: J3 is in the 2 mm gap behind the board.
4. Battery into the tray, then the board and fin together: the fin drops into its slot in the
   front wall while the tail passes through the notch in the front ledge. (Flat mount: drop
   the button pin, `slidepod_mount_rev03f_button.stl`, into its channel in the bell-side wall,
   flange inward, so its inner end faces the switch's stem; the cover then goes on from below
   with four M2 × 8 self-tapping screws and closes the channel.)
5. Flash with `-DSLIDEPOD_REV=3`.
