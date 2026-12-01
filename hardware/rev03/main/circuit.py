"""SlidePod rev 0.3 main board circuit: the single source for its schematic, netlist, PCB and BOM.

rev 0.3 (long L-shape, see hardware/mount/slidepod-l-shape.html) splits the board in two. This
main board (36 x 20 mm) keeps everything but the ToF sensor, which moves to a flex fin
(rev03/fin) that plugs into J3. Changes from rev 0.2 (tools/circuit.py):
  - U2 (VL53L1X) and its capacitors C11-C12 are gone; J3, an 8-way 0.5 mm FPC connector,
    carries the ToF bus to the fin. The pull-ups R15-R18 stay here, and C10 (100 nF)
    decouples the fin's supply at J3.
  - J2 (JST-SH battery connector) is replaced by two solder pads, BT1 and BT2, for the
    leads of the 18 x 18 mm block's protection board.
  - New GPIO map (SLIDEPOD_REV 3, see MCU below): ToF, IMU and LEDs move to the module's
    pins nearest their parts.
  - No power switch (SW3 in the first rev 0.3 layout): the battery is always connected, and SW1, a push
    button on IO14, wakes the chip from deep sleep and does whatever the firmware gives it.
    U4 is a 2 uA RT9080 instead of the ME6211 (~40 uA), so sleeping costs little.

Each part: ref, lib_id, value, footprint, pin->net map, block, extra fields.
Pins absent from the map get a no-connect flag.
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


# JLC Basic passives (checked on jlcpcb.com/partdetail, 2026-11). Keep values to this list
# where possible: each value outside it is an Extended part with a setup fee.
LCSC_R0402 = {"33": "C25105", "1k": "C11702", "3.3k": "C25890", "4.7k": "C25900", "5.1k": "C25905",
              "10k": "C25744", "47k": "C25792", "100k": "C25741", "1M": "C26083"}
LCSC_C = {("10n", C0402): "C15195", ("100n", C0402): "C1525", ("1u", C0402): "C52923",
          ("4.7u", C0603): "C19666", ("10u", C0603): "C19702"}


def R(ref, val, a, b, block, **k):
    k.setdefault("lcsc", LCSC_R0402.get(val, ""))
    P(ref, "Device:R", val, R0402, {"1": a, "2": b}, block, **k)


def C(ref, val, a, b, block, fp=C0402, **k):
    k.setdefault("lcsc", LCSC_C.get((val, fp), ""))
    P(ref, "Device:C", val, fp, {"1": a, "2": b}, block, **k)


# ---------------------------------------------------------------- USB / charger / power
P("J1", "Connector:USB_C_Receptacle_USB2.0_16P", "USB-C",
  "Connector_USB:USB_C_Receptacle_HRO_TYPE-C-31-M-12",
  {**{p: "GND" for p in ("A1", "A12", "B1", "B12", "SH")},
   **{p: "VBUS" for p in ("A4", "A9", "B4", "B9")},
   "A5": "CC1", "B5": "CC2", "A6": "USB_DP", "B6": "USB_DP", "A7": "USB_DM", "B7": "USB_DM"},
  "power", lcsc="C165948")
R("R1", "5.1k", "CC1", "GND", "power")
R("R2", "5.1k", "CC2", "GND", "power")
P("U6", "Power_Protection:USBLC6-2SC6", "USBLC6-2SC6", "Package_TO_SOT_SMD:SOT-23-6",
  {"1": "USB_DM", "6": "USB_DM", "3": "USB_DP", "4": "USB_DP", "5": "VBUS", "2": "GND"},
  "power", lcsc="C7519")

P("U3", "Battery_Management:MCP73831-2-OT", "MCP73831-2", "Package_TO_SOT_SMD:SOT-23-5",
  {"4": "VBUS", "2": "GND", "3": "VBAT", "5": "PROG", "1": "CHG_STAT"}, "power", lcsc="C424093")
C("C1", "4.7u", "VBUS", "GND", "power", fp=C0603)
C("C2", "4.7u", "VBAT", "GND", "power", fp=C0603)
R("R3", "3.3k", "PROG", "GND", "power", note="I_chg = 1000/R = ~300 mA")
R("R4", "1k", "VBUS", "CHG_LED_A", "power")
P("D3", "Device:LED", "CHG red", "LED_SMD:LED_0603_1608Metric",
  {"2": "CHG_LED_A", "1": "CHG_STAT"}, "power", lcsc="C2286")

# rev 0.3: the battery's protection-board leads solder to two pads on the back edge (no
# connector: the 2 mm gap between board and battery has no room for a plug). Protected cell only.
BAT_PAD = "Connector_Wire:SolderWirePad_1x01_SMD_1.5x3mm"
P("BT1", "Connector:TestPoint", "BAT+", BAT_PAD, {"1": "VBAT"}, "power",
  note="battery + lead (from the cell's protection board)")
P("BT2", "Connector:TestPoint", "BAT-", BAT_PAD, {"1": "GND"}, "power",
  note="battery - lead (from the cell's protection board)")

# Power path: VBUS via Schottky, battery via P-FET (off while VBUS present)
P("D2", "Device:D_Schottky", "B5819W", "Diode_SMD:D_SOD-123", {"1": "VSYS", "2": "VBUS"}, "power",
  lcsc="C8598")
P("Q1", "Transistor_FET:AO3401A", "AO3401A", "Package_TO_SOT_SMD:SOT-23",
  {"1": "VBUS", "2": "VSYS", "3": "VBAT"}, "power", lcsc="C15127")
R("R5", "100k", "VBUS", "GND", "power", note="Q1 gate pull-down")
# No power switch: the cell's protection board guards against over-discharge, and the
# firmware sleeps (about 20 uA in all) between uses.

# RT9080: same SOT-23-5 pinout as the ME6211 (1 VIN, 2 GND, 3 EN, 4 NC, 5 VOUT), 600 mA,
# 2 uA quiescent. EN tied to VIN.
P("U4", "Regulator_Linear:ME6211C33M5", "RT9080-33GJ5", "Package_TO_SOT_SMD:SOT-23-5",
  {"1": "VSYS", "3": "VSYS", "2": "GND", "5": "+3V3"}, "power", lcsc="C841192",
  note="Richtek RT9080-33GJ5, Extended (ME6211 symbol: same pinout)")
C("C3", "10u", "VSYS", "GND", "power", fp=C0603)
C("C4", "10u", "+3V3", "GND", "power", fp=C0603)

R("R6", "1M", "VBAT", "VBAT_SENSE", "power")
R("R7", "1M", "VBAT_SENSE", "GND", "power")
C("C5", "100n", "VBAT_SENSE", "GND", "power")
R("R8", "100k", "VBUS", "VBUS_SENSE", "power")
R("R9", "100k", "VBUS_SENSE", "GND", "power", note="5 V -> 2.5 V")

# ---------------------------------------------------------------- MCU
# rev 0.3 GPIO map (firmware: SLIDEPOD_REV 3). The module lies with its antenna on the front
# edge, so its pin rows face the board's top edge (pins 31-45), back edge (pins 16-30) and
# bottom edge (pins 3-15). J3 and the IMU sit on the back near the bottom-front corner, so the
# ToF and IMU buses use the bottom row; the LEDs, behind the module, use the back column.
# rev 0.2's map (ToF/LED/IMU on the top row) made both buses cross the whole board.
# GPIO = module pin: IO1=5 TOF_SCL, IO3=7 TOF_SDA, IO4=8 TOF_INT, IO5=9 TOF_XSHUT,
# IO6=10 IMU_SCL, IO7=11 IMU_SDA, IO8=12 IMU_INT, IO21=25 LED_R, IO18=22 LED_G, IO17=21 LED_B,
# IO14=18 BTN (active low).
# All of IO0-IO21 are RTC GPIOs, so the button (IO14) and the IMU interrupt (IO8) can wake the
# chip from deep sleep.
# IO3 is a strapping pin (JTAG source select), read only if an eFuse asks for it; its SDA
# pull-up holds it high, the default. Unchanged: IO2 VBAT_SENSE, IO10 VBUS_SENSE, IO0 BOOT, USB.
esp = {"3": "+3V3", "45": "EN", "4": "BOOT",
       "6": "VBAT_SENSE", "14": "VBUS_SENSE",
       "25": "LED_R", "22": "LED_G", "21": "LED_B",
       "5": "TOF_SCL", "7": "TOF_SDA", "8": "TOF_INT", "9": "TOF_XSHUT",
       "10": "IMU_SCL", "11": "IMU_SDA", "12": "IMU_INT", "18": "BTN",
       "23": "USB_DM", "24": "USB_DP", "39": "U0TXD", "40": "U0RXD"}
for g in [1, 2] + list(range(42, 44)) + list(range(46, 66)):
    esp[str(g)] = "GND"
P("U1", "RF_Module:ESP32-S3-MINI-1", "ESP32-S3-MINI-1-N8", "RF_Module:ESP32-S2-MINI-1",
  esp, "mcu", lcsc="C2913206")
C("C6", "10u", "+3V3", "GND", "mcu", fp=C0603)
C("C7", "100n", "+3V3", "GND", "mcu")
C("C8", "100n", "+3V3", "GND", "mcu")
R("R10", "10k", "+3V3", "EN", "mcu")
C("C9", "1u", "EN", "GND", "mcu")
R("R11", "10k", "+3V3", "BOOT", "mcu")
# The user button: a side-push switch on the open face at the board's top edge (the bell
# side in the flat mount), pressed through a printed pin in the mount's side wall. The 100k
# pull-up holds BTN high in deep sleep (the RTC pull-up works too); pressing it costs 33 uA.
P("SW1", "Switch:SW_Push", "TS-1186E-B-A", "SlidePod:SW_Side_XKB_TS-1186E",
  {"1": "BTN", "2": "GND"}, "mcu", lcsc="C561513",
  note="XKB side-push SMD tact, 3.9 x 2.9 mm, 160 gf, Extended")
R("R21", "100k", "+3V3", "BTN", "mcu")
# rev 0.2: no RESET/BOOT buttons. Flashing uses native USB; for recovery, short the EN or
# BOOT test pad to the GND pad next to it (TP8/TP9/TP4 on the back).

# Status indicator: three discrete 0603 LEDs, anodes to 3V3, cathodes sunk by GPIOs (active-low).
# A combined RGB package was dropped: no JLC common-anode part had a pinout we could verify.
LED0603 = "LED_SMD:LED_0603_1608Metric"
P("LED1", "Device:LED", "red", LED0603, {"2": "+3V3", "1": "LED_RK"}, "mcu", lcsc="C2286")
P("LED2", "Device:LED", "green", LED0603, {"2": "+3V3", "1": "LED_GK"}, "mcu", lcsc="C12624",
  note="KENTO KT-0603G, Extended (no Basic green 0603 at JLC)")
P("LED3", "Device:LED", "blue", LED0603, {"2": "+3V3", "1": "LED_BK"}, "mcu", lcsc="C2288",
  note="KENTO KT-0603B, Extended (no Basic blue 0603 at JLC)")
R("R12", "1k", "LED_RK", "LED_R", "mcu", note="red Vf~2.0 V: ~1.3 mA")
R("R13", "33", "LED_GK", "LED_G", "mcu")
R("R14", "33", "LED_BK", "LED_B", "mcu")

# ---------------------------------------------------------------- ToF fin connector
# The VL53L4CD sits on the flex fin (rev03/fin). Its 8-way tail plugs into J3, a Hirose FH34SRJ
# (0.5 mm pitch, 1.0 mm tall, top and bottom contact), on the back of the board at the front
# edge, mouth forward. The pinout reads the same both ways for power and ground (GND SCL XSHUT
# 3V3 3V3 INT SDA GND): the FH34 takes the tail contacts-up or contacts-down, and a flipped
# tail reverses the pin order. Flipped, only SCL/SDA and XSHUT/INT swap, so the sensor stays
# silent instead of getting 3.3 V on a signal pin. The fin's tail uses the same pin numbers
# (rev03/fin/circuit.py). Assembly: plug the tail in and close the flip-lock before the board
# goes into the mount; the open lock stands taller than the 2 mm gap to the battery.
P("J3", "Connector_Generic_MountingPin:Conn_01x08_MountingPin", "FH34SRJ-8S", "SlidePod:Hirose_FH34SRJ-8S-0.5SH_1x08_P0.50mm",
  {"1": "GND", "2": "TOF_SCL", "3": "TOF_XSHUT", "4": "+3V3", "5": "+3V3", "6": "TOF_INT",
   "7": "TOF_SDA", "8": "GND", "MP": "GND"}, "tof", lcsc="C5741854",
  note="Hirose FH34SRJ-8S-0.5SH(99), Extended")
C("C10", "100n", "+3V3", "GND", "tof", note="at J3 pins 4-5, for the fin's supply")
R("R15", "4.7k", "+3V3", "TOF_SDA", "tof")
R("R16", "4.7k", "+3V3", "TOF_SCL", "tof")
R("R17", "10k", "+3V3", "TOF_XSHUT", "tof")
R("R18", "10k", "+3V3", "TOF_INT", "tof")

# ---------------------------------------------------------------- Accelerometer (on-board vibration pickup)
# LSM6DS3TR-C on its own I2C bus (IMU_SDA/IMU_SCL) at 0x6A (SA0 low). CS high selects
# I2C. Accelerometer ODR up to 6.66 kHz with a FIFO, enough for the slide-tube fundamentals.
# Aux SPI pins SDx/SCx tied to GND (datasheet: VDDIO or GND); OCS_Aux, SDO_Aux, INT2 open.
# INT1 -> IO34 (FIFO watermark / data-ready).
P("U7", "Sensor_Motion:LSM6DS3", "LSM6DS3TR-C", "Package_LGA:LGA-14_3x2.5mm_P0.5mm_LayoutBorder3x4y",
  {"1": "GND", "2": "GND", "3": "GND", "4": "IMU_INT", "5": "+3V3", "6": "GND", "7": "GND",
   "8": "+3V3", "12": "+3V3", "13": "IMU_SCL", "14": "IMU_SDA"}, "imu", lcsc="C967633",
  note="Extended part; JLC requires X-ray inspection for this LGA")
C("C17", "100n", "+3V3", "GND", "imu", note="at VDD (pin 8)")
C("C18", "100n", "+3V3", "GND", "imu", note="at VDDIO (pin 5)")
R("R19", "4.7k", "+3V3", "IMU_SDA", "imu")
R("R20", "4.7k", "+3V3", "IMU_SCL", "imu")

# ---------------------------------------------------------------- Test points
# rev 0.2: TP5 (PIEZO_ADC) went with the piezo front end; the others keep their numbers.
for i, net in {1: "+3V3", 2: "VSYS", 3: "VBAT", 4: "GND", 6: "U0TXD", 7: "U0RXD", 8: "EN", 9: "BOOT"}.items():
    P(f"TP{i}", "Connector:TestPoint", net, "TestPoint:TestPoint_Pad_D1.0mm", {"1": net}, "test")

# Nets that need a PWR_FLAG (driven only by passive pins)
PWR_FLAGS = ["GND", "VBUS", "VSYS"]

BLOCK_TITLES = {"power": "USB-C, charger, power path, 3.3 V", "mcu": "ESP32-S3-MINI-1, RGB LED",
                "tof": "ToF fin connector (VL53L4CD on the flex fin)", "imu": "LSM6DS3TR-C accelerometer (vibration pickup)",
                "test": "Test points"}
