"""DRAFT outline of the AFE block (agriasic_afe_top) for abutment against the digital block.

The AFE's west edge abuts the digital block's east edge. Its 25 interface pins are placed
exactly where the digital block's afe_* pins are (Betty digital-flow run q, from the abstract
LEF; ../digital_block/make_pin_map.py checks that list against the LEF's hash), on the same
layer and with the same shape, so the two pin shapes butt into one wire. The pad-facing pins
follow the east side of the draft pad ring (../pad_ring/make_pad_ring.py). AFE port names and
which sub-block owns each one come from rtl/analog/.

Size: the AFE gets what the 5 mm2 die budget leaves once the digital block (run q) and the pad
ring are counted, so that digital + AFE + pad ring fit 5 mm2. The pad-facing pins and the power
pins are PLACEHOLDERS. See README.md.

python make_afe_outline.py  ->  agriasic_afe_top_outline.lef, afe_interface.csv, README.md,
                                afe_outline.{svg,png,pdf}
"""
import csv
import math
import os
import re
import subprocess
import sys
import tempfile
from html import escape

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(HERE, "..", "digital_block"))
sys.path.insert(0, os.path.join(HERE, "..", "pad_ring"))
import make_pin_map as dig          # noqa: E402  digital pins from run q's LEF, hash-checked
import make_pad_ring as ring        # noqa: E402  pad order on the east side

DRAFT_DATE = "2026-12-03"
# ---- size: what the die budget leaves for the AFE ---------------------------------------------
DIE_BUDGET_MM2 = 5.0                # docs/agriasic_digital_design_reference.md, section 5
RING_D = 130.0                      # pad ring depth: PCORNER is 130 x 130 um, pad cells 60 x 85 um (tph018nv3_sl)
CORE_GAP = 20.0                     # PLACEHOLDER: ring to blocks, for the chip-level power ring and pad routing
GRID = 0.56                         # the digital block's width and height are multiples of 0.56 um
SENSE_MM2 = 0.05                    # sensing block: estimate (its layouts are done, not in the shared library yet)
AFE_H = dig.H_UM                    # same height as the digital block: the two blocks make one rectangle
INSET = RING_D + CORE_GAP           # die edge to blocks, on every side


def afe_width(gap, digital_w=dig.W_UM, budget_mm2=DIE_BUDGET_MM2):
    """Widest AFE (on GRID) for which digital + AFE + ring + gap fits the budget."""
    inset = RING_D + gap
    w = budget_mm2 * 1e6 / (AFE_H + 2 * inset) - 2 * inset - digital_w
    return round(math.floor(w / GRID + 1e-9) * GRID, 3)


AFE_W = afe_width(CORE_GAP)
DIE_W, DIE_H = dig.W_UM + AFE_W + 2 * INSET, AFE_H + 2 * INSET
assert DIE_W * DIE_H <= DIE_BUDGET_MM2 * 1e6
ADC_BUDGET_MM2 = AFE_W * AFE_H / 1e6 - SENSE_MM2
# ---- placeholders, to be replaced by the analog team's numbers --------------------------------
ANA_PIN_W, ANA_PIN_D = 2.0, 2.0     # pad-facing pins: width along the edge, depth (placeholder)
PWR_PIN = 10.0                      # supply pins: square on METAL6 at the east edge (placeholder)
# ---- what is on Betty (read 2026-12-03, read-only) --------------------------------------------
ADC_CELL = "analog_integration/adc_experiments/r1630_sh_adc_rtl_macro"
ADC_BBOX = (-209.5, 3.0, 1956.711, 2215.64)       # GDS stream of r1630, hierarchy included, um
ADC_TARGET_MM2 = 2.0
# top-level pin labels in r1630's GDS: name -> (GDS layer/type, x, y) in the macro's own frame
ADC_LABELS = {
    "vcm_i": ("METAL4 pin", -143.2, 482.745), "ibias_buf_o": ("METAL4 pin", -154.0, 550.345),
    "vin_v_i": ("METAL4 pin", -152.8, 581.945), "vin_i_i": ("METAL4 pin", -151.6, 586.745),
    "vssa_i": ("METAL6 pin", -47.0, 1278.093), "vssm_i": ("METAL6 pin", -93.0, 1320.093),
    "vddm_i": ("METAL6 pin", -73.0, 1334.093), "vdda_i": ("METAL6 pin", -15.0, 1360.092),
    "vrefh_i": ("METAL4 pin", -145.6, 1372.79), "vrefl_i": ("METAL4 pin", -146.8, 1373.99),
    "afe_adc_enable_i": ("METAL4 pin", -127.6, 1483.99), "afe_mux_sel_i[1]": ("METAL4 pin", -124.0, 1495.99),
    "afe_adc_dac_i[1]": ("METAL4 pin", -136.0, 1501.99), "afe_mux_sel_i[0]": ("METAL4 pin", -125.2, 1504.39),
    "afe_adc_dac_i[3]": ("METAL4 pin", -133.6, 1507.99), "afe_adc_dac_i[0]": ("METAL4 pin", -137.2, 1513.99),
    "afe_adc_comp_o": ("METAL4 pin", -138.4, 1523.59), "afe_adc_dac_i[5]": ("METAL4 pin", -131.2, 1529.59),
    "afe_adc_dac_i[7]": ("METAL4 pin", -128.8, 1535.59), "afe_adc_dac_i[4]": ("METAL4 pin", -132.4, 1539.19),
    "afe_adc_dac_i[6]": ("METAL4 pin", -130.0, 2120.84), "afe_conv_start_i": ("METAL4 pin", -139.6, 2128.04),
    "afe_adc_dac_i[2]": ("METAL4 pin", -134.8, 2143.64), "afe_sample_i": ("METAL4 pin", -126.4, 2150.84),
    "vin_t_i": ("METAL4 pin", -144.4, 2164.04), "ibias_i": ("METAL4 pin", -140.8, 2203.24),
}
SENSE_LIB = "analog_sense"          # Vidhu's library: folded_cascode_ota and programmable_resistor have layouts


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
IFACE = []   # digital pin, afe pin, AFE direction, owner, layer, y_lo, y_hi, y_center
for p in sorted((p for p in dig.PINS if p[0].startswith("afe_")), key=lambda p: p[5]):
    n, d, e, lay, cx, cy, x0, y0, x1, y1 = p
    assert e == "E" and lay == "METAL3"
    a = afe_name(n)
    assert base(a) in AFE_PORTS, f"{a} is not a port of agriasic_afe_top"
    adir = AFE_PORTS[base(a)][0].upper()
    assert {"INPUT": "OUTPUT", "OUTPUT": "INPUT"}[d] == adir, (n, d, a, adir)
    IFACE.append((n, a, adir, owner(a), lay, y0, y1, cy))
assert len(IFACE) == 25
assert sum(len(range(w)) for b, (k, w) in AFE_PORTS.items() if b.startswith("afe_")) == 25
N_ADC = sum(r[3] == "adc" for r in IFACE)
assert N_ADC == 14, N_ADC
for r in IFACE:                     # every ADC-owned pin is labelled in the r1630 macro
    if r[3] == "adc":
        assert r[1] in ADC_LABELS, r[1]

# ---- pad-facing pins, in the order of the pads on the ring's east side (north -> south) --------
PAD_PINS = []   # afe pin, AFE direction, owner, pad label
for label, kind, net, cell, d, why in ring.EAST:
    if kind == "ana" and d in ("in", "out"):
        a = net[len("afe_"):]                       # afe_vin_t_i -> vin_t_i
        assert a in AFE_PORTS, a
        own = "adc" if a in ADC_PORTS or a in ("vrefh_i", "vrefl_i") else "sense"
        if a in ("vcm_i", "ibias_i"):
            own = "both"
        PAD_PINS.append((a, AFE_PORTS[a][0].upper(), own, label))
# LEF pin name (= the .lib pg_pin / RTL port), USE, rail, where it comes from
POWER_PINS = [("vdda_i", "POWER", "VDDA", "pad VDDA"), ("vssa_i", "GROUND", "VSSA", "pad VSSA"),
              ("vddm_i", "POWER", "VDDM", "no pad yet"), ("vssm_i", "GROUND", "VSSM", "no pad yet")]
assert {"vddm_i", "vssm_i"} <= set(MODEL_PORTS) and "vddm_i" not in AFE_PORTS


def lib_pins(path):
    """Pin, bus and pg_pin names of agriasic_afe_top in its placeholder .lib."""
    txt = open(path, encoding="utf-8").read()
    return set(re.findall(r"^\s*(?:pin|bus|pg_pin)\s*\(\s*(\w+)\s*\)", txt, re.M))


LIB = os.path.join(REPO, "lib", "agriasic_afe_top.lib")
LIB_PINS = lib_pins(LIB)


# Each pad-facing pin sits at the y of its pad's centre (../pad_ring/, fixed pitch), so the
# chip-level wire from pad to pin is straight. Supplies: vdda_i and vssa_i face the VDDA and
# VSSA pads; vddm_i and vssm_i have no pads yet and sit 20 um outside them, so one short
# vertical wire at chip level can join each to VDDA / VSSA until that is decided.
assert abs(DIE_W - ring.DIE_W) < 1e-6 and abs(DIE_H - ring.DIE_H) < 1e-6, (DIE_W, DIE_H)
assert abs(INSET - ring.BLOCK_INSET) < 1e-6 and abs(dig.W_UM - ring.DIG_W) < 1e-6
PAD_Y = {a: round(ring.pad_center("East", label)[1] - INSET, 3) for a, _, _, label in PAD_PINS}
PAD_Y["vdda_i"] = round(ring.pad_center("East", "VDDA")[1] - INSET, 3)
PAD_Y["vssa_i"] = round(ring.pad_center("East", "VSSA")[1] - INSET, 3)
PAD_Y["vddm_i"] = round(PAD_Y["vdda_i"] + PWR_PIN + 10.0, 3)
PAD_Y["vssm_i"] = round(PAD_Y["vssa_i"] - PWR_PIN - 10.0, 3)
assert all(PWR_PIN < y < AFE_H - PWR_PIN for y in PAD_Y.values())


# ---- LEF ----------------------------------------------------------------------------------------
def f(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


def write_lef(path):
    L = ["# DRAFT outline of the AFE block, " + DRAFT_DATE + ". Generated by make_afe_outline.py.",
         "# West edge: the 25 interface pins at the digital block's afe_* pin positions (run q), METAL3,",
         "# 0.28 x 0.725 um, so each butts against its digital pin when the blocks abut (AFE origin at the",
         "# digital block's lower-right corner, same y). SIZE: the digital block's height, and the width that",
         f"# keeps digital + AFE + pad ring ({f(RING_D)} um) + {f(CORE_GAP)} um gap within {DIE_BUDGET_MM2:g} mm2 "
         f"(die {f(DIE_W)} x {f(DIE_H)} um).",
         "# East edge: each pad-facing pin at its pad's y (../pad_ring/); layer, size and power pins are placeholders.",
         "VERSION 5.8 ;", "BUSBITCHARS \"[]\" ;", "DIVIDERCHAR \"/\" ;",
         "UNITS", "  DATABASE MICRONS 2000 ;", "END UNITS", "",
         "MACRO agriasic_afe_top", "  CLASS BLOCK ;", "  ORIGIN 0 0 ;",
         f"  SIZE {f(AFE_W)} BY {f(AFE_H)} ;", "  SYMMETRY X Y ;"]

    def pin(name, d, use, layer, rect):
        L.extend([f"  PIN {name}", f"    DIRECTION {d} ;", f"    USE {use} ;", "    PORT",
                  f"      LAYER {layer} ;", "        RECT " + " ".join(f(v) for v in rect) + " ;",
                  "    END", f"  END {name}"])

    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        pin(a, adir, "SIGNAL", lay, (0.0, y0, dig.SHAPE_D, y1))
    for a, adir, own, label in PAD_PINS:
        y = PAD_Y[a]
        pin(a, adir, "ANALOG", "METAL4", (AFE_W - ANA_PIN_D, y - ANA_PIN_W / 2, AFE_W, y + ANA_PIN_W / 2))
    for name, use, port, note in POWER_PINS:
        y = PAD_Y[name]
        pin(name, "INOUT", use, "METAL6", (AFE_W - PWR_PIN, y - PWR_PIN / 2, AFE_W, y + PWR_PIN / 2))
    L.append("  OBS")      # the whole block, less a 1 um strip beside the pins on each pin layer
    x_lo = {"METAL3": dig.SHAPE_D + 1.0}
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
    n = 0
    extra = {n for n in got if base(n) not in LIB_PINS}
    assert extra == {"vddm_i", "vssm_i"}, extra          # in the LEF, not yet in the .lib or the RTL wrapper
    lib_bits = {n for n in got if base(n) in LIB_PINS}
    assert {base(n) for n in lib_bits} == LIB_PINS, LIB_PINS - {base(n) for n in lib_bits}
    for p in dig.PINS:
        if p[0].startswith("afe_"):
            lay, (x0, y0, x1, y1) = got[afe_name(p[0])]
            assert lay == p[3] and abs(x0) < 1e-9 and abs(x1 - (p[8] - p[6])) < 1e-9, p[0]
            assert abs(y0 - p[7]) < 1e-9 and abs(y1 - p[9]) < 1e-9, p[0]
            n += 1
    return n


# ---- CSV ---------------------------------------------------------------------------------------
def write_csv(path):
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["digital_pin", "afe_pin", "afe_direction", "afe_owner", "layer", "y_lo_um", "y_hi_um",
                    "y_center_um", "adc_macro_r1630_label", "adc_macro_r1630_x_um", "adc_macro_r1630_y_um"])
        for dn, a, adir, own, lay, y0, y1, cy in IFACE:
            lab = ADC_LABELS.get(a)
            w.writerow([dn, a, adir.lower(), OWNERS[own], lay, f"{y0:.3f}", f"{y1:.3f}", f"{cy:.3f}"]
                       + ([lab[0], f"{lab[1]:.3f}", f"{lab[2]:.3f}"] if lab else ["", "", ""]))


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


def build_svg():
    S = 0.34                                   # overview: px per um
    OX = 50.0 + INSET * S
    OY = 190.0 + max(INSET * S, (ADC_BBOX[3] - ADC_BBOX[1] - dig.H_UM) * S)   # room above for the ADC to scale
    dw, dh, aw, ah = dig.W_UM * S, dig.H_UM * S, AFE_W * S, AFE_H * S
    ax = OX + dw                                # AFE west edge
    adc_w, adc_h = (ADC_BBOX[2] - ADC_BBOX[0]) * S, (ADC_BBOX[3] - ADC_BBOX[1]) * S
    ZX = ax + max(aw, adc_w) + 230              # zoom panel
    ZS = 9.0                                    # zoom: px per um
    ylo, yhi = IFACE[0][5] - 3.0, IFACE[-1][6] + 3.0
    zh = (yhi - ylo) * ZS
    W = ZX + 860
    H = max(OY + dh + INSET * S + 120, 190 + zh + 140)
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" viewBox="0 0 {W:.0f} {H:.0f}">'
         '<rect width="100%" height="100%" fill="#FFFFFF"/>']
    o.append(T(40, 50, "AFE block outline (DRAFT): abutment with the digital block", 30, weight="bold"))
    o.append(T(40, 84, f"agriasic_afe_top, {f(AFE_W)} × {f(AFE_H)} µm: sized so digital + AFE + pad ring fit the "
                       f"{DIE_BUDGET_MM2:g} mm² die. West-edge pins mirror the digital block's afe_* pins from run q; "
                       "east-edge and power pins are placeholders.", 17, MUTED))
    o.append(T(40, 110, f"{DRAFT_DATE}. Sources: digital run q abstract LEF; {ADC_CELL} (GDS); rtl/analog; "
                        "../pad_ring/ east side.", 15, MUTED, italic=True))

    def py(y, base_h):
        return OY + base_h - y * S

    # overview: die and pad ring, digital block, AFE outline, today's ADC macro (dashed)
    ins, rd = INSET * S, RING_D * S
    X0, Y0, X1, Y1 = OX - ins, OY - ins, OX + (dig.W_UM + AFE_W + INSET) * S, OY + dh + ins
    o.append(f'<path d="M{X0:.1f},{Y0:.1f} H{X1:.1f} V{Y1:.1f} H{X0:.1f} Z M{X0 + rd:.1f},{Y0 + rd:.1f} '
             f'V{Y1 - rd:.1f} H{X1 - rd:.1f} V{Y0 + rd:.1f} Z" fill="#E6E8EB" fill-rule="evenodd" stroke="#5B6470" '
             'stroke-width="1.5"/>')
    for cx, cy in ((X0, Y0), (X1 - rd, Y0), (X0, Y1 - rd), (X1 - rd, Y1 - rd)):
        o.append(f'<rect x="{cx:.1f}" y="{cy:.1f}" width="{rd:.1f}" height="{rd:.1f}" fill="#C9CDD3"/>')
    o.append(T(X0, Y1 + 24, f"Die {f(DIE_W)} × {f(DIE_H)} µm = {DIE_W * DIE_H / 1e6:.3f} mm² (budget "
                            f"{DIE_BUDGET_MM2:g} mm²): pad ring {f(RING_D)} µm deep (corner cells), then a "
                            f"{f(CORE_GAP)} µm gap to the blocks.", 15, "#3A424C", weight="bold"))
    o.append(f'<rect x="{OX}" y="{OY}" width="{dw:.1f}" height="{dh:.1f}" fill="#F6F8F2" stroke="#24492F" stroke-width="2.5"/>')
    o.append(T(OX + dw / 2, OY + dh / 2 - 8, "digital block", 22, "#24492F", "middle", "bold"))
    o.append(T(OX + dw / 2, OY + dh / 2 + 16, f"{dig.W_UM:.2f} × {dig.H_UM:.2f} µm (run q)", 14, MUTED, "middle"))
    o.append(f'<rect x="{ax:.1f}" y="{OY}" width="{aw:.1f}" height="{ah:.1f}" fill="#F7F3EE" stroke="#8A5A33" '
             'stroke-width="2.5"/>')
    o.append(T(ax + aw / 2, OY + ah * 0.7 - 30, "agriasic_afe_top", 22, "#8A5A33", "middle", "bold"))
    o.append(T(ax + aw / 2, OY + ah * 0.7 - 6, f"{f(AFE_W)} × {f(AFE_H)} µm = {AFE_W * AFE_H / 1e6:.3f} mm²", 14,
               MUTED, "middle"))
    o.append(T(ax + aw / 2, OY + ah * 0.7 + 14, f"ADC ≤ {ADC_BUDGET_MM2:.2f} mm², sensing ≈ {SENSE_MM2:g} mm²", 14,
               MUTED, "middle"))
    # sensing block: estimate, drawn square at the east edge beside its electrode pads (suggested spot)
    ss = math.sqrt(SENSE_MM2 * 1e6) * S
    ey = sum(PAD_Y[a] for a in ("e1_drive_o", "e2_sense_i", "e3_sense_i", "e4_iin_i")) / 4
    sx, sy = ax + aw - 4 - ss, py(ey, ah) - ss / 2
    o.append(f'<rect x="{sx:.1f}" y="{sy:.1f}" width="{ss:.1f}" height="{ss:.1f}" fill="#E4ECF4" stroke="{COL["sense"]}" '
             'stroke-width="1.5" stroke-dasharray="5 3"/>')
    o.append(T(sx + ss / 2, sy + ss / 2 - 2, "sensing", 12, COL["sense"], "middle", "bold"))
    o.append(T(sx + ss / 2, sy + ss / 2 + 13, f"≈{SENSE_MM2:g} mm²", 12, COL["sense"], "middle"))
    o.append(f'<rect x="{ax:.1f}" y="{OY + dh - adc_h:.1f}" width="{adc_w:.1f}" height="{adc_h:.1f}" fill="none" '
             'stroke="#8A5A33" stroke-width="1.6" stroke-dasharray="8 6"/>')
    o.append(T(ax + adc_w - 8, OY + dh - adc_h + 22, f"ADC macro today (r1630), to scale: {ADC_BBOX[2] - ADC_BBOX[0]:.0f} × "
                                                      f"{ADC_BBOX[3] - ADC_BBOX[1]:.0f} µm = "
                                                      f"{(ADC_BBOX[2] - ADC_BBOX[0]) * (ADC_BBOX[3] - ADC_BBOX[1]) / 1e6:.2f} mm²",
               14, "#8A5A33", "end", italic=True))
    o.append(T(ax + 6, OY + dh - 10, "abutment edge", 14, "#24492F", weight="bold"))
    # interface band
    y_top, y_bot = py(IFACE[-1][6], dh), py(IFACE[0][5], dh)
    o.append(f'<rect x="{ax - 8:.1f}" y="{y_top - 2:.1f}" width="16" height="{y_bot - y_top + 4:.1f}" fill="#8A5A33" '
             'fill-opacity="0.35"/>')
    # pad-facing and power pins on the east edge
    for a, adir, own, label in PAD_PINS:
        y = py(PAD_Y[a], ah)
        o.append(f'<rect x="{ax + aw - 7:.1f}" y="{y - 2:.1f}" width="7" height="4" fill="{COL[own]}"/>')
        o.append(f'<line x1="{ax + aw:.1f}" y1="{y:.1f}" x2="{X1 + 4:.1f}" y2="{y:.1f}" stroke="{COL[own]}" '
                 'stroke-width="0.8" stroke-dasharray="2 2"/>')
        o.append(T(X1 + 8, y + 5, f"{a}  → pad {label}", 13, COL[own]))
    for name, use, port, note in POWER_PINS:
        y = py(PAD_Y[name], ah)
        o.append(f'<rect x="{ax + aw - 7:.1f}" y="{y - 3:.1f}" width="7" height="6" fill="{COL["pwr"]}"/>')
        o.append(f'<line x1="{ax + aw:.1f}" y1="{y:.1f}" x2="{X1 + 4:.1f}" y2="{y:.1f}" stroke="{COL["pwr"]}" '
                 'stroke-width="0.8" stroke-dasharray="2 2"/>')
        o.append(T(X1 + 8, y + 5, f"{name} ({port}): {note}", 13, COL["pwr"], weight="bold" if "no pad" in note else "normal"))
    o.append(T(ax + 14, (y_top + y_bot) / 2 + 5, "25 interface pins (enlarged at right)", 13, "#8A5A33", italic=True))

    # zoom panel: the shared edge at x = ZX + 400
    bx = ZX + 400
    o.append(f'<rect x="{ZX}" y="190" width="800" height="{zh:.1f}" fill="#FBFBF8" stroke="#BBBBBB"/>')
    o.append(f'<line x1="{bx}" y1="180" x2="{bx}" y2="{200 + zh:.1f}" stroke="#24492F" stroke-width="2"/>')
    o.append(T(bx - 10, 175, "digital block  ←", 15, "#24492F", "end", "bold"))
    o.append(T(bx + 10, 175, "→  AFE block", 15, "#8A5A33", "start", "bold"))
    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        y = 190 + (yhi - cy) * ZS
        c = COL[own]
        o.append(f'<rect x="{bx - dig.SHAPE_D * ZS:.1f}" y="{y - 0.14 * ZS:.1f}" width="{dig.SHAPE_D * ZS:.1f}" '
                 f'height="{0.28 * ZS:.1f}" fill="#24492F"/>')
        o.append(f'<rect x="{bx:.1f}" y="{y - 0.14 * ZS:.1f}" width="{dig.SHAPE_D * ZS:.1f}" height="{0.28 * ZS:.1f}" fill="{c}"/>')
        arrow = "→" if adir == "INPUT" else "←"
        o.append(T(bx - 20, y + 4.5, f"{dn}", 13, INK, "end"))
        o.append(T(bx + 20, y + 4.5, f"{arrow} {a}", 13, c, weight="bold"))
        o.append(T(ZX + 790, y + 4.5, f"y {cy:.2f}", 12, MUTED, "end", mono=True))
    o.append(T(ZX, 190 + zh + 30, f"Shared edge, y {IFACE[0][7]:.2f}–{IFACE[-1][7]:.2f} µm: METAL3, 0.28 × "
                                  "0.725 µm on each side, pitch 2.24 µm (drawn 9 px/µm).", 14, MUTED))
    o.append(T(ZX, 190 + zh + 52, f"{N_ADC} pins go to the mixed-signal ADC, {25 - N_ADC} to the sensing block; "
                                  "today they are interleaved.", 14, MUTED))
    # legend
    lx, ly = 40, H - 40
    for i, (k, lab) in enumerate([("adc", OWNERS["adc"]), ("sense", OWNERS["sense"]), ("both", "both sub-blocks"),
                                  ("pwr", "supply (placeholder position)")]):
        o.append(f'<rect x="{lx + i * 360}" y="{ly - 12}" width="16" height="16" fill="{COL[k]}"/>')
        o.append(T(lx + i * 360 + 24, ly + 2, lab, 15))
    o.append("</svg>")
    return "".join(o), W, H


# ---- README ------------------------------------------------------------------------------------
DIG_CELL_MM2 = 1.216071             # run q: standard-cell area, physical cells excluded (summary.rpt)


def die_budget_section():
    dig_mm2, afe_mm2 = dig.W_UM * AFE_H / 1e6, AFE_W * AFE_H / 1e6
    L = ["## Die budget\n",
         f"The {DIE_BUDGET_MM2:g} mm² budget is the whole die (`docs/agriasic_digital_design_reference.md`, section "
         "5). The digital block stays at run q's size, the two blocks share its height, and the AFE gets the "
         "width that is left.\n",
         "| | Size (µm) | Area (mm²) |\n|---|---|---:|",
         f"| Digital block (run q) | {dig.W_UM:.2f} × {AFE_H:.2f} | {dig_mm2:.3f} |",
         f"| AFE outline | {f(AFE_W)} × {AFE_H:.2f} | {afe_mm2:.3f} |",
         f"| of which sensing (estimate) | | {SENSE_MM2:.3f} |",
         f"| of which ADC, at most | | {ADC_BUDGET_MM2:.3f} |",
         f"| Both blocks | {dig.W_UM + AFE_W:.2f} × {AFE_H:.2f} | {dig_mm2 + afe_mm2:.3f} |",
         f"| **Die**: blocks + {f(INSET)} µm on each side | {DIE_W:.2f} × {DIE_H:.2f} | **{DIE_W * DIE_H / 1e6:.3f}** |",
         "",
         f"The {f(INSET)} µm: the pad ring's corner cells (`PCORNER`) are {f(RING_D)} × {f(RING_D)} µm, so the blocks "
         f"start at least {f(RING_D)} µm in (the pad cells themselves are 60 × 85 µm, and the pads fit every side "
         f"with room to spare). The other {f(CORE_GAP)} µm is a placeholder gap for the chip-level power ring and "
         "the routing from pads to block pins. The AFE width is rounded down to the digital block's 0.56 µm grid. "
         "A seal ring is not counted.\n",
         "How the ADC's share moves with that gap (a seal ring counts the same way):\n",
         "| Gap, ring to blocks | AFE width (µm) | AFE (mm²) | ADC at most (mm²) |\n|---:|---:|---:|---:|"]
    for g in (0.0, 10.0, 20.0, 30.0, 50.0):
        w = afe_width(g)
        mark = " (this outline)" if g == CORE_GAP else ""
        L.append(f"| {f(g)} µm{mark} | {w:.2f} | {w * AFE_H / 1e6:.3f} | {w * AFE_H / 1e6 - SENSE_MM2:.3f} |")
    d75 = DIG_CELL_MM2 / 0.75
    w75 = afe_width(CORE_GAP, digital_w=d75 * 1e6 / AFE_H)
    L += ["",
          "The other lever is the digital block. A narrower block at the same height keeps every pin's y, and "
          f"gives its width to the AFE one for one. Run q's cells take {DIG_CELL_MM2:.3f} mm² of its "
          f"{dig_mm2:.3f} mm² ({DIG_CELL_MM2 / dig_mm2:.0%}). At 75% the block would be about {d75:.2f} mm², and "
          f"the ADC could have up to about {w75 * AFE_H / 1e6 - SENSE_MM2:.2f} mm², if that denser block still "
          "routes and meets timing (a P&R run would tell).\n"]
    return L


def write_readme(path, n_checked):
    adc_w, adc_h = ADC_BBOX[2] - ADC_BBOX[0], ADC_BBOX[3] - ADC_BBOX[1]
    adc_pins = [r for r in IFACE if r[3] == "adc"]
    sense_pins = [r for r in IFACE if r[3] == "sense"]
    L = ["# AFE block outline (DRAFT) for abutment with the digital block\n",
         f"Draft of {DRAFT_DATE}. `agriasic_afe_top_outline.lef` is a placeholder abstract of the AFE block: its "
         "outline, the pins on its edges and an obstruction over the whole area. It is meant for the chip-level "
         "floorplan now and as the target the analog layout is drawn to; the abstract generated from the real "
         "layout is compared against it at the end.\n",
         "Generated by `make_afe_outline.py` from the digital block's pins (Betty run q, `../digital_block/`, "
         "hash-checked against the abstract LEF), the east side of the draft pad ring (`../pad_ring/`) and the "
         "AFE RTL (`rtl/analog/`). Files: `agriasic_afe_top_outline.lef`, `afe_interface.csv` (one row per "
         "interface pin), `afe_outline.pdf` / `.png`.\n",
         "## What is fixed and what is a placeholder\n",
         "| Item | Status |\n|---|---|",
         f"| West edge: {len(IFACE)} interface pins | **Matches the digital block.** METAL3, 0.28 × 0.725 µm, at the "
         f"y of each digital `afe_*` pin ({IFACE[0][7]:.2f}–{IFACE[-1][7]:.2f} µm, pitch 2.24 µm). The AFE's "
         "origin sits on the digital block's lower-right corner with the same y, so each pair of shapes butts "
         f"into one wire. Read back from the LEF and compared with the digital pins: {n_checked} of 25 match. |",
         f"| Size | **{f(AFE_W)} × {f(AFE_H)} µm = {AFE_W * AFE_H / 1e6:.3f} mm²**: the digital block's height, and "
         f"the widest AFE that keeps digital + AFE + pad ring within {DIE_BUDGET_MM2:g} mm² (see Die budget). "
         f"With the sensing block at ≈{SENSE_MM2:g} mm², that leaves the ADC ≤ {ADC_BUDGET_MM2:.2f} mm². |",
         "| East edge: pad-facing pins | **Each at the y of its pad's centre** (the pad ring's east side, 110 µm "
         f"pitch), so each pad-to-pin wire is straight; METAL4, {f(ANA_PIN_W)} × {f(ANA_PIN_D)} µm. The layer "
         "and size are placeholders. |",
         "| Power pins | `vdda_i` and `vssa_i` face the VDDA and VSSA pads; `vddm_i` and `vssm_i` sit 20 µm "
         "outside them (no pads yet; joined to VDDA / VSSA at chip level for now). METAL6 squares on the east edge. "
         "The names are the `.lib` power pins, so Innovus' globalNetConnect finds them. |",
         "| Obstruction | METAL1–METAL6 over the whole block, except a 1 µm strip beside the pins on their layer: "
         "no chip-level routing over the AFE. |",
         "| Pin names | Every pin of `lib/agriasic_afe_top.lib` is in the LEF (checked). `vddm_i` and `vssm_i` are "
         "extra: they are in neither the `.lib` nor `agriasic_afe_top`'s ports yet (item 6 below). |",
         "",
         "## What is on Betty (read 2026-12-03)\n",
         f"**Mixed-signal ADC**, `{ADC_CELL}` (krishkc): S/H, SAR and comparator. Latest is r1631, a copy of "
         f"r1630; its compact run reports LVS correct and 10 DRC results. From r1630's GDS stream: "
         f"**{adc_w:.1f} × {adc_h:.1f} µm = {adc_w * adc_h / 1e6:.2f} mm²**, being shrunk toward "
         f"{ADC_TARGET_MM2:.0f} mm². Its pins are labels on the west side:\n",
         f"- the {len(adc_pins)} digital interface pins it owns, on the METAL4 pin layer, 55–85 µm inside the "
         "boundary, in two clusters (y 1484–1539 and 2121–2151 µm in its frame) and with the bus bits out of order;",
         "- `vin_t_i`, `vrefh_i`, `vrefl_i`, `vcm_i` and `ibias_i`, which come from pads, on the same west side;",
         "- `vin_v_i` and `vin_i_i` (from the sensing block) and `ibias_buf_o`;",
         "- four supplies on METAL6: `vdda_i`, `vssa_i` **and `vddm_i`, `vssm_i`**.\n",
         f"**Sensing**, `{SENSE_LIB}` (vidhu): the voltage-sense and current-sense layouts are reported done, but "
         "the shared library still has layouts only for `folded_cascode_ota` and `programmable_resistor`, so "
         f"their size is not measured. Taken here as ≈{SENSE_MM2:g} mm². It owns the "
         f"other {len(sense_pins)} interface pins: `afe_sine_code_i[7:0]` (excitation) and `afe_tia_rf_i[2:0]` "
         "(TIA gain), and the electrode pads E1–E4.\n",
         "The ownership split is the RTL's: `sh_adc_behavioral` has the ADC's ports, and the integrated model "
         "drives the rest.\n"]
    L += die_budget_section()
    L += ["## Interface pins\n",
         "## Interface pins\n",
         "From the bottom of the shared edge. Direction is the AFE's.\n",
         "| y (µm) | Digital pin | AFE pin | Dir | Sub-block |\n|---:|---|---|---|---|"]
    for dn, a, adir, own, lay, y0, y1, cy in IFACE:
        L.append(f"| {cy:.2f} | `{dn}` | `{a}` | {adir.lower()} | {'ADC' if own == 'adc' else 'sensing'} |")
    L += ["",
          "## Pad-facing pins\n",
          "| AFE pin | y (µm) | Pad | Sub-block |\n|---|---:|---|---|"]
    for a, adir, own, label in PAD_PINS:
        L.append(f"| `{a}` | {PAD_Y[a]:.2f} | {label} | {SUB[own]} |")
    for name, use, port, note in POWER_PINS:
        L.append(f"| `{name}` ({port}) | {PAD_Y[name]:.2f} | {note} | {'ADC' if port.endswith('M') else 'both'} |")
    L += ["",
          "## To agree with Krishna and Vidhu\n",
          f"1. **ADC size and shape.** To fit the {DIE_BUDGET_MM2:g} mm² die, the ADC gets at most "
          f"{ADC_BUDGET_MM2:.2f} mm² rather than {ADC_TARGET_MM2:g} mm², unless the digital block gives up width (see "
          f"Die budget). It also has to fit inside {f(AFE_W)} × {AFE_H:.2f} µm: today's macro is "
          f"{ADC_BBOX[2] - ADC_BBOX[0]:.0f} µm wide and {ADC_BBOX[3] - ADC_BBOX[1]:.0f} µm tall.",
          "2. **Where the sensing block sits.** It is small, so it does not need a strip of its own. A suggested "
          "spot is the AFE's east edge beside the E1–E4 pads, which keeps the electrode and TIA-input wires short; "
          "its 11 control pins (sine code and TIA gain, slow digital) then run inside the AFE from the shared edge. "
          "Its measured size replaces the estimate once the layouts are in the shared library.",
          f"3. **Pin order on the shared edge.** Today's digital order interleaves the two sub-blocks: "
          "TIA gain (sensing), then the ADC's comparator, DAC code, sample, enable and mux select, then the sine "
          "code (sensing), then conversion start (ADC). Once the arrangement is known, each sub-block's pins "
          "should be one group facing it, in the order its layout wants. The digital side then places those pins "
          "at fixed coordinates from one table that also writes this outline, and reruns P&R.",
          "4. **Layer at the boundary.** The digital pins are METAL3; the ADC macro's pins are on METAL4, inside "
          "its boundary. For abutment each needs a METAL3 stub to the edge at the agreed y (or both sides move "
          "to METAL4).",
          "5. **Pad-side pins on the ADC.** `vin_t_i`, `vrefh_i`, `vrefl_i`, `vcm_i` and `ibias_i` are on the "
          "macro's west side with the digital pins. If the west side abuts the digital block, they have to move "
          "to the east side, facing their pads.",
          "6. **VDDM / VSSM.** The ADC has its own supply pair; the RTL wrapper notes the mixed rails are tied to "
          "VDDA/VSSA only in the functional model, not in the layout. The pad ring has no VDDM/VSSM pads: decide "
          "whether they get their own pads or join VDDA/VSSA (or VDD/VSS) at chip level. If they stay separate, "
          "`agriasic_afe_top` and its `.lib` get the two power pins too.",
          "7. **Area in the `.lib`.** `lib/agriasic_afe_top.lib` still has `area : 0.0`; set it from the agreed "
          "outline so the chip-level area reports are right.",
          "8. **Keep-out at the shared edge.** With zero gap, both layouts keep their shapes at least half the "
          "minimum spacing from the edge on every layer (wells and implants included), and the analog side "
          "decides whether it needs a guard ring there.",
          "9. **`vcm_i` and `ibias_i`** go to both sub-blocks; `ibias_buf_o` comes out of the ADC. Decide where "
          "they are shared inside the AFE.",
          ""]
    open(path, "w", encoding="utf-8").write("\n".join(L) + "\n")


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
    dig.chrome([f"--window-size={W:.0f},{H:.0f}", f"--screenshot={png}", puri])
    dig.chrome(["--no-pdf-header-footer", f"--print-to-pdf={pdf}", puri])
    print(f"interface pins checked against the digital block: {n} of 25; ADC {N_ADC}, sensing {25 - N_ADC}")
    for p in (lef, os.path.join(HERE, "afe_interface.csv"), os.path.join(HERE, "README.md"), png, pdf):
        print(p, os.path.exists(p) and os.path.getsize(p))
