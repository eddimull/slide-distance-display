"""SlidePod rev 0.3 ToF fin circuit: the single source for its schematic, netlist, PCB and BOM.

The fin is a small 2-layer flex board: the VL53L4CD and its decoupling on a stiffened pad
facing the crossbar, and an 8-way tail whose exposed contacts plug into J3 on the main
board (rev03/main/circuit.py). Pull-ups live on the main board.
"""

R0402 = "Resistor_SMD:R_0402_1005Metric"
C0402 = "Capacitor_SMD:C_0402_1005Metric"
C0603 = "Capacitor_SMD:C_0603_1608Metric"


class Part:
    def __init__(self, ref, lib_id, value, footprint, pins, block, lcsc="", dnp=False, note=""):
        self.ref, self.lib_id, self.value, self.footprint = ref, lib_id, value, footprint
        self.pins, self.block, self.lcsc, self.dnp, self.note = pins, block, lcsc, dnp, note


PARTS = []


def P(*a, **k):
    PARTS.append(Part(*a, **k))


# VL53L4CD: same 12-pad land pattern and pinout as the VL53L1X (pad centres match LCSC's
# footprints for both; the L4CD body is 4.4 x 2.4 mm, the L1X's 4.9 x 2.5). KiCad has no L4CD
# symbol, so the VL53L1CX symbol stands in. GPIO1 (pin 7) is the interrupt output.
P("U1", "Sensor_Distance:VL53L1CXV0FY1", "VL53L4CD", "Sensor_Distance:ST_VL53L1x",
  {"11": "+3V3", "1": "+3V3", "2": "GND", "3": "GND", "4": "GND", "6": "GND", "12": "GND",
   "9": "TOF_SDA", "10": "TOF_SCL", "5": "TOF_XSHUT", "7": "TOF_INT"}, "tof", lcsc="C3178291",
  note="ST VL53L4CDV0DH/1, Extended")
P("C1", "Device:C", "100n", C0402, {"1": "+3V3", "2": "GND"}, "tof", lcsc="C1525",
  note="at AVDDVCSEL (pin 1)")
P("C2", "Device:C", "4.7u", C0603, {"1": "+3V3", "2": "GND"}, "tof", lcsc="C19666")
P("C3", "Device:C", "100n", C0402, {"1": "+3V3", "2": "GND"}, "tof", lcsc="C1525",
  note="at AVDD (pin 11)")

# Tail contacts: exposed gold fingers at the end of the flex, 0.3 mm wide on 0.5 mm pitch,
# 0.3 mm total thickness with a PI stiffener (Hirose's FH34SRJ FPC spec). Same pin numbers
# as J3 on the main board.
P("J1", "Connector_Generic:Conn_01x08", "FPC tail", "SlidePod:FPC_Tail_FH34_1x08_P0.50mm",
  {"1": "GND", "2": "TOF_SCL", "3": "TOF_XSHUT", "4": "+3V3", "5": "+3V3", "6": "TOF_INT",
   "7": "TOF_SDA", "8": "GND"}, "tail", note="flex contacts, not a part")
PARTS[-1].no_bom = True   # test points, solder pads and these contacts stay out of the BOM

PWR_FLAGS = ["GND", "+3V3"]

BLOCK_TITLES = {"tof": "VL53L4CD time-of-flight sensor", "tail": "Flex tail to the main board's J3"}
