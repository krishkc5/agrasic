"""DRAFT outline of the AFE block (agriasic_afe_top) for abutment against the digital block.

Floorplan of 2026-12-06: a 2500 x 2000 um die with 48 pads, 12 per side; the 1000 x 1650 um digital
block at (175, 175), and this AFE abutted to its east. The AFE's 25 west-edge pins sit exactly where
the digital block's afe_* pins are (digital_afe_east_pins.csv, from that block's abstract on Betty),
on the same layer and with the same shape, so the two pin shapes butt into one wire. Each pad-facing
pin sits on its pad's lower core-side terminal, so each pad wire is straight. AFE port names and
which sub-block owns each one come from rtl/analog/.

The chip-level flow on Betty (asic-top, branch chip/pad-ring-flow) runs with this outline. The
pad-facing pins' layer and size, and the power pins, are PLACEHOLDERS. See README.md.

python make_afe_outline.py  ->  agriasic_afe_top_outline.lef, afe_interface.csv, README.md,
                                afe_outline.{svg,png,pdf}
"""
import csv
import os
import re
import subprocess
import tempfile
from html import escape

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", ".."))

DRAFT_DATE = "2026-12-06"
# ---- floorplan (the chip flow on Betty, 2026-12-06) -------------------------------------------
DIE_W, DIE_H = 2500.0, 2000.0       # 5.000 mm2: the die budget (docs/agriasic_digital_design_reference.md, section 5)
MARGIN = 25.0                       # die edge to pad cells: provisional seal-ring allowance, kept free of routing
PAD_W, PAD_D = 60.0, 85.0           # pad cells (tph018nv3_sl): width along the edge, depth into the die
CHANNEL = 65.0                      # pad cells to blocks: pad wiring, and the analog ESD clamp on the east side
INSET = MARGIN + PAD_D + CHANNEL    # die edge to blocks, on every side
PADS_PER_SIDE = 12
PITCH_NS, PITCH_EW = 170.0, 125.0   # pads centred on each edge: the 2500 um edges, the 2000 um edges
PAD_TERM = 10.0                     # an analog pad's two core-side terminals sit this far either side of its centre
# East pads, north -> south (QFN48 bond map, 2026-12-06), and the AFE pin each signal pad feeds
EAST_PADS = ["VIN_T", "VREFH", "VREFL", "E1", "E2", "E3", "E4", "VDDA", "VSSA", "VCM", "IBIAS", "VDD"]
PAD_NET = {"VIN_T": "vin_t_i", "VREFH": "vrefh_i", "VREFL": "vrefl_i", "E1": "e1_drive_o", "E2": "e2_sense_i",
           "E3": "e3_sense_i", "E4": "e4_iin_i", "VCM": "vcm_i", "IBIAS": "ibias_i"}
# ---- the digital block ---------------------------------------------------------------------------
DIG_W, DIG_H = 1000.0, 1650.0       # 1000 x 1650 um floorplan on Betty: 0 DRC, LVS correct, 160 MHz met
DIG_CSV = os.path.join(HERE, "digital_afe_east_pins.csv")   # its abstract's afe_* pins (east edge)
SHAPE_D, SHAPE_W = 0.725, 0.28      # digital pin shape: depth from the edge, width along it
# ---- the AFE: what the die leaves --------------------------------------------------------------
AFE_W = DIE_W - 2 * INSET - DIG_W
AFE_H = DIE_H - 2 * INSET
assert AFE_H == DIG_H and DIG_W + AFE_W + 2 * INSET == DIE_W
# ---- placeholders, to be replaced by the analog team's numbers --------------------------------
ANA_PIN_W, ANA_PIN_D = 2.0, 2.0     # pad-facing pins: width along the edge, depth (placeholder)
PWR_PIN = 10.0                      # supply pins: square on METAL6 at the east edge (placeholder)
# ---- what is on Betty (read 2026-12-04 to 2026-12-06, read-only) --------------------------------
ADC_CELL = "analog_integration/layout_dec01/r1922_sh_adc_rtl_macro"
ADC_W, ADC_H = 1785.0, 1407.4       # r1922 (2026-12-04), GDS bounding box with fill, um
# r1922's top-level pin labels, all on its west edge at x = 10 um, 55 um pitch: name -> y in its own frame
ADC_LABELS = {
    "afe_mux_sel_i[1]": 20.0, "afe_mux_sel_i[0]": 75.0, "afe_sample_i": 130.0, "afe_adc_enable_i": 185.0,
    "afe_adc_dac_i[7]": 240.0, "afe_adc_dac_i[6]": 295.0, "afe_adc_dac_i[5]": 350.0, "afe_adc_dac_i[4]": 405.0,
    "afe_adc_dac_i[3]": 460.0, "afe_adc_dac_i[2]": 515.0, "afe_adc_dac_i[1]": 570.0, "afe_adc_dac_i[0]": 625.0,
    "afe_adc_comp_o": 680.0, "afe_conv_start_i": 735.0, "ibias_i": 790.0, "vdda_i": 845.0, "vcm_i": 900.0,
    "vin_t_i": 955.0, "vrefh_i": 1010.0, "vrefl_i": 1065.0, "vssa_i": 1120.0, "vddm_i": 1175.0, "vssm_i": 1230.0,
    "vin_i_i": 1285.0, "vin_v_i": 1340.0, "ibias_buf_o": 1395.0,
}
ADC_LABEL_X = 10.0
SENSE_CELL = "analog_sense/full_AFE"
SENSE_W, SENSE_H = 40.0, 173.7      # current_sense + voltage_sense (2026-12-04), um


# ---- AFE ports from the RTL --------------------------------------------------------------------
def module_ports(path, module):
    src = open(path, encoding="utf-8").read()
    m = re.search(r"module\s+" + module + r"\b.*?\)\s*\(\s*(.*?)\)\s*;", src, re.S)
    assert m, (path, module)
    ports = {}
    for decl in m.group(1).split("\n"):
        decl = decl.split("//")[0].strip().rstrip(",")
        d = re.match(r"(input|output|inout)\s+(wire|reg|real)?\s*(\[[^\]]+\])?\s*(.*)", decl)
        if not d:
            continue
        rng = d.group(3)
        width = 1
        if rng:
            hi, lo = rng.strip("[]").split(":")
            width = int(eval(hi.replace("ADC_WIDTH", "8"), {})) - int(lo) + 1   # our own RTL; ADC_WIDTH=8
        for n in d.group(4).split(","):
            n = re.sub(r"=.*", "", n).strip()
            if n:
                ports[n] = (d.group(1), width)
    return ports


AFE_RTL = os.path.join(REPO, "rtl", "analog", "agriasic_afe_top.sv")
AFE_PORTS = module_ports(AFE_RTL, "agriasic_afe_top")
MODEL_PORTS = module_ports(AFE_RTL, "agriasic_afe_integrated_model")
ADC_PORTS = module_ports(os.path.join(REPO, "rtl", "analog", "sh_adc_behavioral.sv"), "sh_adc_behavioral")


def afe_name(digital_pin):
    """afe_x_o[3] on the digital side is afe_x_i[3] on the AFE, and the other way round."""
    m = re.match(r"(.*)_(i|o)(\[\d+\])?$", digital_pin)
    return m.group(1) + ("_o" if m.group(2) == "i" else "_i") + (m.group(3) or "")


def base(n):
    return re.sub(r"\[\d+\]$", "", n)


OWNERS = {"adc": "mixed-signal ADC (analog_integration)", "sense": "sensing (analog_sense)"}
SUB = {"adc": "ADC", "sense": "sensing", "both": "both"}


def owner(afe_pin):
    return "adc" if base(afe_pin) in ADC_PORTS else "sense"


# ---- the interface pins: the digital block's east-edge afe_* pins, mirrored -------------------
def read_digital_pins(path):
    rows = []
    with open(path, newline="", encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            x0, y0, x1, y1 = (float(r[k]) for k in ("x_min_um", "y_min_um", "x_max_um", "y_max_um"))
            assert r["layer"] == "METAL3" and abs(x1 - DIG_W) < 1e-9, r
            assert abs(x1 - x0 - SHAPE_D) < 1e-9 and abs(y1 - y0 - SHAPE_W) < 1e-9, r
            rows.append((r["digital_pin"], r["digital_direction"], r["layer"], y0, y1))
    return sorted(rows, key=lambda p: p[3])


DIG_PINS = read_digital_pins(DIG_CSV)
IFACE = []   # digital pin, afe pin, AFE direction, owner, layer, y_lo, y_hi, y_center
for n, d, lay, y0, y1 in DIG_PINS:
    a = afe_name(n)
    assert base(a) in AFE_PORTS, f"{a} is not a port of agriasic_afe_top"
    adir = AFE_PORTS[base(a)][0].upper()
    assert {"INPUT": "OUTPUT", "OUTPUT": "INPUT"}[d] == adir, (n, d, a, adir)
    IFACE.append((n, a, adir, owner(a), lay, y0, y1, round((y0 + y1) / 2, 3)))
assert len(IFACE) == 25
assert sum(len(range(w)) for b, (k, w) in AFE_PORTS.items() if b.startswith("afe_")) == 25
N_ADC = sum(r[3] == "adc" for r in IFACE)
assert N_ADC == 14, N_ADC
for r in IFACE:                     # every ADC-owned pin is labelled in the r1922 macro
    if r[3] == "adc":
        assert r[1] in ADC_LABELS, r[1]


# ---- pads and the pad-facing pins --------------------------------------------------------------
def pad_centres(n, pitch, length):
    """Die coordinate of each pad centre along one edge, the row centred on the edge."""
    return [length / 2 + (k - (n - 1) / 2) * pitch for k in range(n)]


EAST_Y = dict(zip(EAST_PADS, reversed(pad_centres(PADS_PER_SIDE, PITCH_EW, DIE_H))))   # north first
PAD_PINS = []   # afe pin, AFE direction, owner, pad label
for label in EAST_PADS:
    if label in PAD_NET:
        a = PAD_NET[label]
        assert a in AFE_PORTS, a
        own = "adc" if a in ADC_PORTS or a in ("vrefh_i", "vrefl_i") else "sense"
        if a in ("vcm_i", "ibias_i"):
            own = "both"
        PAD_PINS.append((a, AFE_PORTS[a][0].upper(), own, label))
# LEF pin name (= the .lib pg_pin / RTL port), USE, rail, pad, which terminal (-1 lower, +1 upper)
POWER_PINS = [("vdda_i", "POWER", "VDDA", "VDDA", -1), ("vssa_i", "GROUND", "VSSA", "VSSA", -1),
              ("vddm_i", "POWER", "VDDM", "VDDA", +1), ("vssm_i", "GROUND", "VSSM", "VSSA", +1)]
assert {"vddm_i", "vssm_i"} <= set(MODEL_PORTS) and "vddm_i" not in AFE_PORTS

# Each signal pin sits on its pad's lower core-side terminal; vdda_i / vssa_i on the VDDA / VSSA pads'
# lower terminals, vddm_i / vssm_i on their upper ones. AFE y = die y - INSET.
PAD_Y = {a: round(EAST_Y[label] - INSET - PAD_TERM, 3) for a, _, _, label in PAD_PINS}
for name, use, rail, pad, side in POWER_PINS:
    PAD_Y[name] = round(EAST_Y[pad] - INSET + side * PAD_TERM, 3)
assert all(PWR_PIN < y < AFE_H - PWR_PIN for y in PAD_Y.values())


def lib_pins(path):
    """Pin, bus and pg_pin names of agriasic_afe_top in its placeholder .lib."""
    txt = open(path, encoding="utf-8").read()
    return set(re.findall(r"^\s*(?:pin|bus|pg_pin)\s*\(\s*(\w+)\s*\)", txt, re.M))


LIB = os.path.join(REPO, "lib", "agriasic_afe_top.lib")
LIB_PINS = lib_pins(LIB)


# ---- LEF ----------------------------------------------------------------------------------------
def f(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def mm2(w, h, nd=3):
    """Area of w x h um in mm2, rounded half up (1150 x 1650 is 1.8975, not 1.897)."""
    return f"{round(w * h / 1e6 + 1e-12, nd):.{nd}f}"


def write_lef(path):
    L = ["# DRAFT outline of the AFE block, " + DRAFT_DATE + ". Generated by make_afe_outline.py.",
         f"# West edge: the 25 interface pins at the digital block's afe_* pin positions ({f(DIG_W)} x {f(DIG_H)} um",
         "# block), METAL3, 0.28 x 0.725 um, so each butts against its digital pin when the blocks abut (AFE",
         "# origin at the digital block's lower-right corner, same y). SIZE: what the "
         f"{f(DIE_W)} x {f(DIE_H)} um die",
         f"# leaves after the digital block and {f(INSET)} um on each side ({f(MARGIN)} um margin, {f(PAD_D)} um pads, "
         f"{f(CHANNEL)} um channel).",
         f"# East edge: each signal pin on its pad's lower core-side terminal (pad centre - {f(PAD_TERM)} um, "
         f"{f(PITCH_EW)} um pitch),",
         f"# so each pad wire is straight; power pins at their pads -/+ {f(PAD_TERM)} um. Layer and size are "
         "placeholders.",
         "VERSION 5.8 ;", "BUSBITCHARS \"[]\" ;", "DIVIDERCHAR \"/\" ;",
         "UNITS", "  DATABASE MICRONS 2000 ;", "END UNITS", "",
         "MACRO agriasic_afe_top", "  CLASS BLOCK ;", "  ORIGIN 0 0 ;",
         f"  SIZE {f(AFE_W)} BY {f(AFE_H)} ;", "  SYMMETRY X Y ;"]

    def pin(name, d, use, layer, rect):
        L.extend([f"  PIN {name}", f"    DIRECTION {d} ;", f"    USE {use} ;", "    PORT",
                  f"      LAYER {layer} ;", "        RECT " + " ".join(f(v) for v in rect) + " ;",
                  "    END", f"  END {name}"])

    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        pin(a, adir, "SIGNAL", lay, (0.0, y0, SHAPE_D, y1))
    for a, adir, own, label in PAD_PINS:
        y = PAD_Y[a]
        pin(a, adir, "ANALOG", "METAL4", (AFE_W - ANA_PIN_D, y - ANA_PIN_W / 2, AFE_W, y + ANA_PIN_W / 2))
    for name, use, rail, pad, side in POWER_PINS:
        y = PAD_Y[name]
        pin(name, "INOUT", use, "METAL6", (AFE_W - PWR_PIN, y - PWR_PIN / 2, AFE_W, y + PWR_PIN / 2))
    L.append("  OBS")      # the whole block, less a 1 um strip beside the pins on each pin layer
    x_lo = {"METAL3": SHAPE_D + 1.0}
    x_hi = {"METAL4": AFE_W - ANA_PIN_D - 1.0, "METAL6": AFE_W - PWR_PIN - 1.0}
    for lay in ("METAL1", "METAL2", "METAL3", "METAL4", "METAL5", "METAL6"):
        L.extend([f"    LAYER {lay} ;", f"      RECT {f(x_lo.get(lay, 0.0))} 0 {f(x_hi.get(lay, AFE_W))} {f(AFE_H)} ;"])
    L.extend(["  END", "END agriasic_afe_top", "", "END LIBRARY", ""])
    open(path, "w", encoding="utf-8", newline="\n").write("\n".join(L))


def check_lef(path):
    """Read the LEF back and compare its west pins with the digital pins, shape for shape."""
    txt = open(path, encoding="utf-8").read()
    got = {}
    for m in re.finditer(r"PIN (\S+)\n.*?LAYER (\S+) ;\n\s+RECT ([\d. ]+) ;", txt, re.S):
        got[m.group(1)] = (m.group(2), tuple(float(v) for v in m.group(3).split()))
    extra = {n for n in got if base(n) not in LIB_PINS}
    assert extra == {"vddm_i", "vssm_i"}, extra          # in the LEF, not yet in the .lib or the RTL wrapper
    lib_bits = {n for n in got if base(n) in LIB_PINS}
    assert {base(n) for n in lib_bits} == LIB_PINS, LIB_PINS - {base(n) for n in lib_bits}
    n = 0
    for dn, d, lay_d, y0_d, y1_d in DIG_PINS:
        lay, (x0, y0, x1, y1) = got[afe_name(dn)]
        assert lay == lay_d and abs(x0) < 1e-9 and abs(x1 - SHAPE_D) < 1e-9, dn
        assert abs(y0 - y0_d) < 1e-9 and abs(y1 - y1_d) < 1e-9, dn
        n += 1
    return n


# ---- CSV ---------------------------------------------------------------------------------------
def write_csv(path):
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["digital_pin", "afe_pin", "afe_direction", "afe_owner", "layer", "y_lo_um", "y_hi_um",
                    "y_center_um", "adc_macro_r1922_label_x_um", "adc_macro_r1922_label_y_um"])
        for dn, a, adir, own, lay, y0, y1, cy in IFACE:
            lab = ADC_LABELS.get(a)
            w.writerow([dn, a, adir.lower(), OWNERS[own], lay, f"{y0:.3f}", f"{y1:.3f}", f"{cy:.3f}"]
                       + ([f"{ADC_LABEL_X:.3f}", f"{lab:.3f}"] if lab is not None else ["", ""]))


# ---- drawing -----------------------------------------------------------------------------------
INK, MUTED = "#1B2A20", "#55645A"
COL = {"adc": "#8A5A33", "sense": "#2F5E8A", "both": "#6B4F8A", "pwr": "#C0392B"}
FONT = "Calibri, Carlito, Arial, sans-serif"
MONO = "Consolas, 'Courier New', monospace"


def T(x, y, s, size=14, fill=INK, anchor="start", weight="normal", mono=False, italic=False):
    fam = MONO if mono else FONT
    st = ' font-style="italic"' if italic else ""
    return (f'<text x="{x:.1f}" y="{y:.1f}" font-family="{fam}" font-size="{size}" fill="{fill}" '
            f'text-anchor="{anchor}" font-weight="{weight}"{st}>{escape(s)}</text>')


def R(x, y, w, h, fill, stroke="none", sw=1.0, dash=None, extra=""):
    d = f' stroke-dasharray="{dash}"' if dash else ""
    return (f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" fill="{fill}" stroke="{stroke}" '
            f'stroke-width="{sw}"{d}{extra}/>')


def build_svg():
    S = 0.30                                   # overview: px per um
    X0, Y0 = 50.0, 160.0                       # die's top-left corner on the page

    def px(x):
        return X0 + x * S

    def py(y):
        return Y0 + (DIE_H - y) * S

    ax = INSET + DIG_W                          # AFE west edge, die x
    ZX, ZW = px(DIE_W) + 330, 680               # zoom panel
    ZS = 9.0                                    # zoom: px per um
    ylo, yhi = IFACE[0][5] - 3.0, IFACE[-1][6] + 3.0
    zh = (yhi - ylo) * ZS
    S2 = 0.2                                    # size comparison: px per um
    CX, CY = ZX + ZW + 60, 175                  # its top-left
    W = CX + ADC_W * S2 + 60
    H = max(py(0) + 70, 190 + zh + 70, CY + 40 + AFE_H * S2 + 80) + 60
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" viewBox="0 0 {W:.0f} {H:.0f}">'
         '<rect width="100%" height="100%" fill="#FFFFFF"/>']
    o.append(T(40, 50, "AFE block outline (DRAFT): abutment with the digital block", 30, weight="bold"))
    o.append(T(40, 84, f"agriasic_afe_top, {f(AFE_W)} × {f(AFE_H)} µm, in the {f(DIE_W)} × {f(DIE_H)} µm die "
                       f"with 48 pads. West-edge pins mirror the digital block's afe_* pins; east-edge pins sit on "
                       "their pads; their layer, size and the power pins are placeholders.", 17, MUTED))
    o.append(T(40, 110, f"{DRAFT_DATE}. Sources: the {f(DIG_W)} × {f(DIG_H)} µm digital block's abstract; the "
                        "QFN48 bond map; rtl/analog; r1922 ADC and analog_sense layouts on Betty.",
               15, MUTED, italic=True))

    # die, margin and pads
    o.append(R(px(0), py(DIE_H), DIE_W * S, DIE_H * S, "#F3F4F6", "#5B6470", 1.5))
    o.append(R(px(MARGIN), py(DIE_H - MARGIN), (DIE_W - 2 * MARGIN) * S, (DIE_H - 2 * MARGIN) * S, "none",
               "#9AA3AD", 1.0, "4 3"))
    pad = "#C9CDD3"
    for x in pad_centres(PADS_PER_SIDE, PITCH_NS, DIE_W):
        for y0 in (MARGIN, DIE_H - MARGIN - PAD_D):
            o.append(R(px(x - PAD_W / 2), py(y0 + PAD_D), PAD_W * S, PAD_D * S, pad, "#8E959E", 0.6))
    for y in pad_centres(PADS_PER_SIDE, PITCH_EW, DIE_H):
        for x0 in (MARGIN, DIE_W - MARGIN - PAD_D):
            o.append(R(px(x0), py(y + PAD_W / 2), PAD_D * S, PAD_W * S, pad, "#8E959E", 0.6))
    o.append(T(px(0), py(0) + 26, f"Die {f(DIE_W)} × {f(DIE_H)} µm = {DIE_W * DIE_H / 1e6:.3f} mm², 12 pads per "
                                  f"side ({f(PITCH_NS)} µm pitch north and south, {f(PITCH_EW)} µm east and west).",
               15, "#3A424C", weight="bold"))
    o.append(T(px(0), py(0) + 48, f"From each edge in: {f(MARGIN)} µm margin (dashed; provisional seal-ring "
                                  f"allowance), {f(PAD_D)} µm pad cells, {f(CHANNEL)} µm channel, then the blocks.",
               15, "#3A424C"))

    # blocks
    o.append(R(px(INSET), py(INSET + DIG_H), DIG_W * S, DIG_H * S, "#F6F8F2", "#24492F", 2.5))
    o.append(T(px(INSET + DIG_W / 2), py(INSET + DIG_H / 2) - 8, "digital block", 22, "#24492F", "middle", "bold"))
    o.append(T(px(INSET + DIG_W / 2), py(INSET + DIG_H / 2) + 16, f"{f(DIG_W)} × {f(DIG_H)} µm", 14, MUTED,
               "middle"))
    o.append(R(px(ax), py(INSET + AFE_H), AFE_W * S, AFE_H * S, "#F7F3EE", "#8A5A33", 2.5))
    o.append(T(px(ax + AFE_W * 0.45), py(INSET + AFE_H * 0.3) - 12, "agriasic_afe_top", 22, "#8A5A33", "middle",
               "bold"))
    o.append(T(px(ax + AFE_W * 0.45), py(INSET + AFE_H * 0.3) + 12,
               f"{f(AFE_W)} × {f(AFE_H)} µm = {mm2(AFE_W, AFE_H)} mm²", 14, MUTED, "middle"))
    o.append(T(px(ax) + 6, py(INSET) - 10, "abutment edge", 14, "#24492F", weight="bold"))
    # sensing block as measured, beside the E1-E4 pins (suggested spot)
    ey = INSET + sum(PAD_Y[a] for a in ("e1_drive_o", "e2_sense_i", "e3_sense_i", "e4_iin_i")) / 4
    sx = ax + AFE_W - 25 - SENSE_W
    o.append(R(px(sx), py(ey + SENSE_H / 2), SENSE_W * S, SENSE_H * S, "#E4ECF4", COL["sense"], 1.5, "4 2"))
    o.append(T(px(sx) - 6, py(ey) - 2, "sensing today", 12, COL["sense"], "end", "bold"))
    o.append(T(px(sx) - 6, py(ey) + 13, f"{f(SENSE_W)} × {f(SENSE_H)} µm", 12, COL["sense"], "end"))
    # interface band on the shared edge
    y_top, y_bot = py(INSET + IFACE[-1][6]), py(INSET + IFACE[0][5])
    o.append(R(px(ax) - 8, y_top - 2, 16, y_bot - y_top + 4, "#8A5A33", extra=' fill-opacity="0.35"'))
    o.append(T(px(ax) + 14, (y_top + y_bot) / 2 + 5, "25 interface pins (enlarged at right)", 13, "#8A5A33",
               italic=True))
    # pad-facing and power pins on the east edge, wired to their pads
    xe, xp, xl = px(ax + AFE_W), px(DIE_W - MARGIN - PAD_D), px(DIE_W) + 10
    for a, adir, own, label in PAD_PINS:
        y = py(INSET + PAD_Y[a])
        o.append(R(xe - 7, y - 2, 7, 4, COL[own]))
        o.append(f'<line x1="{xe:.1f}" y1="{y:.1f}" x2="{xp:.1f}" y2="{y:.1f}" stroke="{COL[own]}" stroke-width="1.2"/>')
        o.append(T(xl, y + 5, f"{a} → {label}", 13, COL[own]))
    for name, use, rail, pad_label, side in POWER_PINS:
        y = py(INSET + PAD_Y[name])
        o.append(R(xe - 7, y - 3, 7, 6, COL["pwr"]))
        o.append(f'<line x1="{xe:.1f}" y1="{y:.1f}" x2="{xp:.1f}" y2="{y:.1f}" stroke="{COL["pwr"]}" stroke-width="1.2"/>')
    for pad_label, lo, hi in (("VDDA", "vdda_i", "vddm_i"), ("VSSA", "vssa_i", "vssm_i")):
        y = py(EAST_Y[pad_label])
        o.append(T(xl, y + 5, f"{lo} / {hi} → {pad_label}", 13, COL["pwr"], weight="bold"))
    o.append(T(xl, py(EAST_Y["VDD"]) + 5, "(digital VDD)", 13, MUTED, italic=True))

    # zoom panel: the shared edge at x = ZX + 400
    bx = ZX + ZW / 2
    o.append(R(ZX, 190, ZW, zh, "#FBFBF8", "#BBBBBB"))
    o.append(f'<line x1="{bx}" y1="180" x2="{bx}" y2="{200 + zh:.1f}" stroke="#24492F" stroke-width="2"/>')
    o.append(T(bx - 10, 175, "digital block  ←", 15, "#24492F", "end", "bold"))
    o.append(T(bx + 10, 175, "→  AFE block", 15, "#8A5A33", "start", "bold"))
    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        y = 190 + (yhi - cy) * ZS
        c = COL[own]
        o.append(R(bx - SHAPE_D * ZS, y - SHAPE_W / 2 * ZS, SHAPE_D * ZS, SHAPE_W * ZS, "#24492F"))
        o.append(R(bx, y - SHAPE_W / 2 * ZS, SHAPE_D * ZS, SHAPE_W * ZS, c))
        arrow = "→" if adir == "INPUT" else "←"
        o.append(T(bx - 20, y + 4.5, f"{dn}", 13, INK, "end"))
        o.append(T(bx + 20, y + 4.5, f"{arrow} {a}", 13, c, weight="bold"))
        o.append(T(ZX + ZW - 10, y + 4.5, f"y {cy:.2f}", 12, MUTED, "end", mono=True))
    o.append(T(ZX, 190 + zh + 30, f"Shared edge, y {IFACE[0][7]:.2f}–{IFACE[-1][7]:.2f} µm: METAL3, 0.28 × "
                                  "0.725 µm on each side, pitch 2.24 µm.", 14, MUTED))
    o.append(T(ZX, 190 + zh + 52, f"{N_ADC} pins go to the mixed-signal ADC, {25 - N_ADC} to the sensing block; "
                                  "today they are interleaved.", 14, MUTED))

    # size comparison: today's ADC macro against the AFE outline, same lower-left corner
    o.append(T(CX, CY, "Today's ADC macro against the AFE outline", 17, INK, weight="bold"))
    o.append(T(CX, CY + 20, "to scale, same lower-left corner", 14, MUTED, italic=True))
    bx0, by0 = CX, CY + 40 + AFE_H * S2          # shared lower-left corner on the page
    o.append(R(bx0, by0 - AFE_H * S2, AFE_W * S2, AFE_H * S2, "#F7F3EE", "#8A5A33", 2.0))
    o.append(R(bx0, by0 - ADC_H * S2, ADC_W * S2, ADC_H * S2, "none", "#8A5A33", 1.6, "8 6"))
    o.append(T(bx0 + 8, by0 - AFE_H * S2 + 20, "AFE outline", 14, "#8A5A33", weight="bold"))
    o.append(T(bx0 + 8, by0 - AFE_H * S2 + 38, f"{f(AFE_W)} × {f(AFE_H)} µm", 13, "#8A5A33"))
    o.append(T(bx0 + AFE_W * S2 + (ADC_W - AFE_W) * S2 / 2, by0 + 18, f"{f(ADC_W - AFE_W)} µm too wide", 13,
               COL["pwr"], "middle", "bold"))
    o.append(T(bx0, by0 + 42, f"Dashed: ADC r1922, {f(ADC_W)} × {f(ADC_H)} µm = {mm2(ADC_W, ADC_H, 2)} mm²", 14,
               "#8A5A33", italic=True))
    o.append(T(bx0, by0 + 62, "The AFE also holds the sensing block", 14, MUTED))
    o.append(T(bx0, by0 + 80, "and the parts it still lacks.", 14, MUTED))

    # legend
    lx, ly = 40, H - 30
    for i, (k, lab) in enumerate([("adc", OWNERS["adc"]), ("sense", OWNERS["sense"]), ("both", "both sub-blocks"),
                                  ("pwr", "supply (placeholder layer and size)")]):
        o.append(R(lx + i * 380, ly - 12, 16, 16, COL[k]))
        o.append(T(lx + i * 380 + 24, ly + 2, lab, 15))
    o.append("</svg>")
    return "".join(o), W, H


# ---- README ------------------------------------------------------------------------------------
def floorplan_section():
    afe_mm2, dig_mm2 = AFE_W * AFE_H / 1e6, DIG_W * DIG_H / 1e6
    return ["## Floorplan\n",
            f"The {DIE_W * DIE_H / 1e6:g} mm² budget is the whole die (`docs/agriasic_digital_design_reference.md`, "
            "section 5).\n",
            "| | Size (µm) | Area (mm²) |\n|---|---|---:|",
            f"| **Die** | {f(DIE_W)} × {f(DIE_H)} | **{DIE_W * DIE_H / 1e6:.3f}** |",
            f"| Digital block, lower-left corner at ({f(INSET)}, {f(INSET)}) | {f(DIG_W)} × {f(DIG_H)} | {dig_mm2:.3f} |",
            f"| AFE outline, lower-left corner at ({f(INSET + DIG_W)}, {f(INSET)}) | {f(AFE_W)} × {f(AFE_H)} | "
            f"{mm2(AFE_W, AFE_H)} |",
            f"| Sensing layout today | {f(SENSE_W)} × {f(SENSE_H)} | {SENSE_W * SENSE_H / 1e6:.3f} |",
            f"| ADC macro today (r1922) | {f(ADC_W)} × {f(ADC_H)} | {ADC_W * ADC_H / 1e6:.3f} |",
            "",
            f"From each die edge in: a {f(MARGIN)} µm margin (a provisional seal-ring allowance), the "
            f"{f(PAD_W)} × {f(PAD_D)} µm pad cells, a {f(CHANNEL)} µm channel for the wiring from pads to blocks, "
            f"then the blocks, {f(INSET)} µm in on every side. The two blocks abut with no gap. The chip flow keeps "
            "all routing out of the margin, and METAL5 off the pad cells, where the bond pads go. On the east side "
            "the channel also holds the analog ESD clamp, which takes its whole depth, so a wider seal ring comes "
            "out of the blocks: each extra µm takes 2 µm off the AFE's width and the blocks' height.\n",
            f"Pads: {PADS_PER_SIDE} per side, centred on each edge, at {f(PITCH_NS)} µm pitch on the "
            f"{f(DIE_W)} µm edges and {f(PITCH_EW)} µm on the {f(DIE_H)} µm edges. In the QFN48 bond study that "
            "gives a worst projected bond angle of 34.6° on the long edges and 43.8° on the short ones, with no "
            "crossings (QP to confirm).\n",
            "The digital block was narrowed from 1394.96 µm (run q) to 1000 µm for this floorplan. Its Calibre "
            "DRC is clean apart from the deck's reminder rule, LVS is correct and antenna is clean. The chip flow "
            "with this outline has 0 DRC and 0 antenna violations in Innovus and meets 160 MHz in Tempus.\n"]


def write_readme(path, n_checked):
    adc_pins = [r for r in IFACE if r[3] == "adc"]
    sense_pins = [r for r in IFACE if r[3] == "sense"]
    L = ["# AFE block outline (DRAFT) for abutment with the digital block\n",
         f"Draft of {DRAFT_DATE}. `agriasic_afe_top_outline.lef` is a placeholder abstract of the AFE block: its "
         "outline, the pins on its edges and an obstruction over the whole area. It is the target the analog "
         "layout is drawn to, and the chip-level floorplan uses it until the abstract generated from the real "
         "layout replaces it; the two are compared at the end.\n",
         f"This draft follows the {f(DIE_W)} × {f(DIE_H)} µm floorplan with 48 pads and the {f(DIG_W)} × "
         f"{f(DIG_H)} µm digital block. It replaces the draft of 2026-12-03 (1258.32 × 1392.72 µm, for the "
         "2953.28 × 1692.72 µm die).\n",
         "Generated by `make_afe_outline.py` from `digital_afe_east_pins.csv` (the digital block's `afe_*` pins, "
         "written by its abstract step on Betty), the pad positions below and the AFE RTL (`rtl/analog/`). "
         "Files: `agriasic_afe_top_outline.lef`, `afe_interface.csv` (one row per interface pin), "
         "`afe_outline.pdf` / `.png` / `.svg`.\n",
         "## What is fixed and what is a placeholder\n",
         "| Item | Status |\n|---|---|",
         f"| West edge: {len(IFACE)} interface pins | **Matches the digital block.** METAL3, 0.28 × 0.725 µm, at the "
         f"y of each digital `afe_*` pin ({IFACE[0][7]:.2f}–{IFACE[-1][7]:.2f} µm, pitch 2.24 µm). The AFE's "
         "origin sits on the digital block's lower-right corner with the same y, so each pair of shapes butts "
         f"into one wire. Read back from the LEF and compared with the digital pins: {n_checked} of 25 match. |",
         f"| Size | **{f(AFE_W)} × {f(AFE_H)} µm = {mm2(AFE_W, AFE_H)} mm²**: what the die leaves after the "
         f"digital block and {f(INSET)} µm on each side (see Floorplan). The ADC and the sensing block share it. |",
         f"| East edge: pad-facing pins | **Each on its pad's lower core-side terminal**, {f(PAD_TERM)} µm below "
         f"the pad's centre ({f(PITCH_EW)} µm pitch), so each pad-to-pin wire is straight; METAL4, "
         f"{f(ANA_PIN_W)} × {f(ANA_PIN_D)} µm. The layer and size are placeholders. |",
         f"| Power pins | `vdda_i` and `vssa_i` on the VDDA and VSSA pads' lower terminals; `vddm_i` and `vssm_i` "
         f"on their upper terminals, {f(PAD_TERM)} µm above each pad's centre (no pads of their own). METAL6 "
         f"{f(PWR_PIN)} µm squares on the east edge. The names are the `.lib` power pins, so Innovus' "
         "globalNetConnect finds them. |",
         "| Obstruction | METAL1–METAL6 over the whole block, except a 1 µm strip beside the pins on their layer: "
         "no chip-level routing over the AFE. |",
         "| Pin names | Every pin of `lib/agriasic_afe_top.lib` is in the LEF (checked). `vddm_i` and `vssm_i` are "
         "extra: they are in neither the `.lib` nor `agriasic_afe_top`'s ports yet (item 6 below). |",
         ""]
    L += floorplan_section()
    L += ["## What is on Betty (read 2026-12-04 to 2026-12-06)\n",
          f"**Mixed-signal ADC**, `{ADC_CELL}` (krishkc, 2026-12-04): S/H, SAR and comparator. From its GDS: "
          f"**{f(ADC_W)} × {f(ADC_H)} µm = {ADC_W * ADC_H / 1e6:.2f} mm²**, fill included. All 26 of its pins are "
          f"labels on its west edge, {f(ADC_LABEL_X)} µm in, at 55 µm pitch:\n",
          f"- the {len(adc_pins)} digital interface pins it owns, from y 20 to 735 µm in its own frame: "
          "`afe_mux_sel_i[1:0]`, `afe_sample_i`, `afe_adc_enable_i`, `afe_adc_dac_i[7:0]` (bit 7 first), "
          "`afe_adc_comp_o`, `afe_conv_start_i`;",
          "- then, up to y 1395 µm, `ibias_i`, `vdda_i`, `vcm_i`, `vin_t_i`, `vrefh_i`, `vrefl_i`, `vssa_i`, "
          "`vddm_i`, `vssm_i`, `vin_i_i`, `vin_v_i` (from the sensing block) and `ibias_buf_o`.\n",
          f"**Sensing**, `{SENSE_CELL}` (vidhu, 2026-12-04): the current-sense and voltage-sense circuits, "
          f"{f(SENSE_W)} × {f(SENSE_H)} µm = {SENSE_W * SENSE_H / 1e6:.3f} mm². Its pins are inside the cell, not "
          "on its edge. Not in it yet: the excitation DAC and electrode driver behind `afe_sine_code_i` and "
          "`e1_drive_o`, and the generator for its bias voltages (vb1–vb3). It owns the other "
          f"{len(sense_pins)} interface pins, `afe_sine_code_i[7:0]` (excitation) and `afe_tia_rf_i[2:0]` (TIA "
          "gain), and the electrode pads E1–E4.\n",
          "The ownership split is the RTL's: `sh_adc_behavioral` has the ADC's ports, and the integrated model "
          "drives the rest.\n",
          "## Interface pins\n",
          "From the bottom of the shared edge. Direction is the AFE's.\n",
          "| y (µm) | Digital pin | AFE pin | Dir | Sub-block |\n|---:|---|---|---|---|"]
    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        L.append(f"| {cy:.2f} | `{dn}` | `{a}` | {adir.lower()} | {'ADC' if own == 'adc' else 'sensing'} |")
    L += ["",
          "## Pad-facing pins\n",
          f"y is in the AFE's frame (die y − {f(INSET)} µm), from the top of the east edge.\n",
          "| AFE pin | Pin y (µm) | Pad | Pad centre y (µm) | Sub-block |\n|---|---:|---|---:|---|"]
    rows = [(PAD_Y[a], f"| `{a}` | {PAD_Y[a]:.2f} | {label} | {EAST_Y[label] - INSET:.2f} | {SUB[own]} |")
            for a, adir, own, label in PAD_PINS]
    rows += [(PAD_Y[n], f"| `{n}` ({rail}) | {PAD_Y[n]:.2f} | {pad} ({'upper' if side > 0 else 'lower'} terminal) | "
                        f"{EAST_Y[pad] - INSET:.2f} | {'ADC' if rail.endswith('M') else 'both'} |")
             for n, use, rail, pad, side in POWER_PINS]
    L += [r for _, r in sorted(rows, key=lambda t: -t[0])]
    L += [f"| (none: digital supply) | | VDD | {EAST_Y['VDD'] - INSET:.2f} | |",
          "",
          "## To agree with Krishna and Vidhu\n",
          f"1. **ADC size and shape.** The AFE is {f(AFE_W)} µm wide and {f(AFE_H)} µm tall, "
          f"{mm2(AFE_W, AFE_H, 2)} mm² in all, and the sensing block and its missing parts (item 10) share it. "
          f"r1922 is {f(ADC_W)} µm wide, {f(ADC_W - AFE_W)} µm too wide, and {ADC_W * ADC_H / 1e6:.2f} mm². It can "
          f"be taller, up to {f(AFE_H)} µm, but has to get narrower and smaller.",
          "2. **Where the sensing block sits.** It is small, so it does not need a strip of its own. A suggested "
          f"spot is the AFE's east edge beside the E1–E4 pins (y {PAD_Y['e4_iin_i']:.1f}–{PAD_Y['e1_drive_o']:.1f} "
          "µm), which keeps the electrode and TIA-input wires short; its 11 control pins (sine code and TIA gain, "
          "slow digital) then run inside the AFE from the shared edge.",
          "3. **Pin order on the shared edge.** The digital edge interleaves the two sub-blocks: TIA gain "
          "(sensing), then the ADC's comparator, DAC code, sample, enable and mux select, then the sine code "
          "(sensing), then conversion start (ADC). r1922 orders its 14 pins differently (mux select at the "
          "bottom, DAC code bit 7 first). Once the arrangement is known, each sub-block's pins should be one group "
          "facing it, in the order its layout wants. The digital side then places those pins at fixed "
          "coordinates from one table that also writes this outline, and reruns P&R.",
          "4. **Pins at the boundary.** The digital pins are METAL3 shapes on the block edge. r1922's pins are "
          f"labels {f(ADC_LABEL_X)} µm inside its edge, so each needs a METAL3 shape reaching the AFE's west edge "
          "at the agreed y (or both sides change layer).",
          "5. **Pad-side pins on the ADC.** r1922 has `vin_t_i`, `vrefh_i`, `vrefl_i`, `vcm_i`, `ibias_i` and its "
          "supplies on its west side with the digital pins. In this floorplan the west side abuts the digital "
          "block, so they move to the east side, facing their pads (Pad-facing pins).",
          "6. **VDDM / VSSM.** The ADC has its own supply pair. In this outline it lands on the VDDA and VSSA "
          "pads' second terminals, so the two supplies join at the pads; their own pads would mean a change to "
          "the pad ring. If they stay separate rails, `agriasic_afe_top` and its `.lib` get the two power pins "
          "too.",
          "7. **Area in the `.lib`.** `lib/agriasic_afe_top.lib` still has `area : 0.0`; set it from the agreed "
          f"outline ({AFE_W * AFE_H:.0f} µm²) so the chip-level area reports are right.",
          "8. **Keep-out at the shared edge.** With zero gap, both layouts keep their shapes at least half the "
          "minimum spacing from the edge on every layer (wells and implants included), and the analog side "
          "decides whether it needs a guard ring there.",
          "9. **`vcm_i` and `ibias_i`** go to both sub-blocks; `ibias_buf_o` comes out of the ADC. Decide where "
          "they are shared inside the AFE.",
          "10. **Missing blocks.** The excitation DAC and electrode driver (`afe_sine_code_i` → `e1_drive_o`) "
          "and the sensing block's bias generator are not drawn yet. Agree who draws them and how much of the "
          "AFE they need.",
          ""]
    open(path, "w", encoding="utf-8").write("\n".join(L) + "\n")


def chrome(args):
    exe = r"C:\Program Files\Google\Chrome\Application\chrome.exe"
    prof = os.path.join(tempfile.gettempdir(), "afe_outline_chrome_profile")
    subprocess.run([exe, "--headless=new", "--disable-gpu", "--hide-scrollbars", f"--user-data-dir={prof}",
                    "--no-first-run", "--allow-file-access-from-files"] + args,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=180)


if __name__ == "__main__":
    lef = os.path.join(HERE, "agriasic_afe_top_outline.lef")
    write_lef(lef)
    n = check_lef(lef)
    assert n == 25
    write_csv(os.path.join(HERE, "afe_interface.csv"))
    write_readme(os.path.join(HERE, "README.md"), n)
    svg, W, H = build_svg()
    svg_path = os.path.join(HERE, "afe_outline.svg")
    open(svg_path, "w", encoding="utf-8").write(svg)
    uri = "file:///" + svg_path.replace("\\", "/").replace(" ", "%20")
    page = os.path.join(tempfile.gettempdir(), "afe_outline_page.html")
    with open(page, "w", encoding="utf-8") as fh:
        fh.write(f'<!doctype html><html><head><style>@page{{size:{W / 96:.2f}in {H / 96:.2f}in;margin:0}}'
                 f'html,body{{margin:0;padding:0}}img{{display:block;width:{W:.0f}px;height:{H:.0f}px}}</style>'
                 f'</head><body><img src="{uri}"></body></html>')
    puri = "file:///" + page.replace("\\", "/")
    png, pdf = os.path.join(HERE, "afe_outline.png"), os.path.join(HERE, "afe_outline.pdf")
    for p in (png, pdf):
        if os.path.exists(p):
            os.remove(p)
    chrome([f"--window-size={W:.0f},{H:.0f}", f"--screenshot={png}", puri])
    chrome(["--no-pdf-header-footer", f"--print-to-pdf={pdf}", puri])
    print(f"interface pins checked against the digital block: {n} of 25; ADC {N_ADC}, sensing {25 - N_ADC}")
    for p in (lef, os.path.join(HERE, "afe_interface.csv"), os.path.join(HERE, "README.md"), png, pdf):
        print(p, os.path.exists(p) and os.path.getsize(p))
