# Analog front end — two views of one macro

The AFE is **one hard macro**, `agriasic_afe_top`. Everything in this
directory is its *behavioural view*, used for simulation only. Synthesis
never reads a file from here.

```
rtl/analog/agriasic_afe_pkg.sv      electrical constants the chip-top bench drives
rtl/analog/agriasic_afe_top.sv      the analog team's behavioural model (2026-11-20)
rtl/analog/sh_adc_behavioral.sv     its shared S/H, mux and comparator
lib/agriasic_afe_top.lib            template Liberty       <- replace on handoff
```

## The model (2026-11-20 analog handoff)

`sh_adc_behavioral.sv` is the analog team's shared S/H, mux and comparator,
copied unedited (sha256 `27181a6686896340…`).

`agriasic_afe_top.sv` **started** as their full-chain functional model
(sha256 `6052425e3135…`) and has since been modified — see "What changed
after the handoff" below. It is a thin wrapper with this repository's 19-port
boundary around `agriasic_afe_integrated_model`, which models:

- **Excitation:** sine code to E1 through one pole, ±0.45 V open circuit
  about VCM. Since 2026-12-17 both come from `agriasic_afe_pkg`: the pole is
  the driver candidate's output resistance (about 1.05 kΩ) into the
  capacitance on E1 (10 pF of MIM, the pad, and a 5 pF board placeholder),
  16.3 ns. Until then it was a 2 ns placeholder (GAP-A5).
- **Voltage path:** E2−E3 times **1.56** (3.87 dB) with one pole (664 MHz,
  0.24 ns), output DC **1.04 V**, clipped 0.1 V inside the rails.
- **Current path:** E4 current (amperes) times the selected transimpedance,
  with **one** pole. Three settings: `001` = a1, **13.18 kΩ / 290.2 MHz**;
  `010` = a2, **30.20 kΩ / 32.5 MHz**; `100` = a3, **80.35 kΩ / 17.6 MHz**.
  Anything else falls back to `001` and reports an error, because
  `gain_decode` cannot emit another pattern.
- **Output DC** is per setting: 0.932 / 0.981 / 1.06 V, rising with gain. A
  static offset cancels in `Σ[D(0°) − D(180°)]`, so it costs headroom only,
  and because a current into E4 raises the output, it is the upper side of the
  fast path that binds.
- **Both paths are non-inverting.** The previous model's TIA inverted; this
  one follows the analog team's fitted two-stage path, so a current flowing
  into E4 raises the converter input.
- **S/H and converter:** both hold cells freeze on `afe_sample_i` rising and
  release together 18.25 ns after the current channel's `afe_conv_start_i`
  (or 50 ns after `afe_adc_enable_i` falls). The selected input is captured
  10 ns after `afe_conv_start_i`, and the comparator answers 6.25 ns after
  the capture or a trial-code change: 1 = input ≥ VREFL + code × LSB.
  Channel 2 reads `vin_t_i` directly.

## What changed after the handoff

The gains, poles and output DC levels are no longer the handoff's. Since
2026-12-12 they are the sensing block's **post-parasitic-extraction**
figures, and they are **not written in this file** — the wrapper passes both
sense paths down from `agriasic_afe_pkg`, which is the single source of truth.
Until 2026-11-30 the package and the model carried different numbers with
nothing comparing them, and they had diverged by more than 10× on
transimpedance; the voltage path stayed at the handoff's 4.81× until
2026-12-12, while the package said 4.1 dB.

**The handoff's claim that a newer fit "replaces numbers, not structure" did
not hold.** It cascaded two equal poles. Analog's measured phase at 10 MHz is
−19.65° on a1; two equal poles at that cutoff predict −25.8° and one pole
predicts −19.57°, so the second pole had to go. `tb_agriasic_asic_top.sv`
carried the same assumption in its de-embedding and changed with it — if the
two ever disagree again, the bench will hide the error rather than show it.

a3 left and came back. From 2026-11-30 `gain_decode` aliased codes 2 and 3
to `001` because a3 was going to be removed from the macro. It stayed in the
layout, and the post-extraction results characterise it (analog lowered its
gain and fixed its DC level so it works after extraction), so on 2026-12-12
code 2 went back to `100`. Code 3 still aliases to `001`: no combination of
switches has been characterised.

The post-extraction a1 response is **not single-pole**. It shelves from about
10 MHz down to roughly 80 dB before rolling off, so its 290.2 MHz −3 dB point
overstates its speed in the band that matters. The model's single pole is an
approximation there, until analog gives phase at the sweep points.

**What it does not model:** S/H acquisition bandwidth, droop or kickback
(it tracks ideally, so GAP-A2 cannot show up), the finite-rail hold
disturbance, noise, mismatch, supply effects, and the excitation's
dependence on the load (the one pole neglects the load current through the
driver's output resistance; see the package for how much that costs). It
checks its supplies, bias, VCM and references against nominal at time zero,
and stops on anything but the 1.4 V / 0.4 V reference pair (or 1.15 V /
0.65 V with `PHYSICAL_REFERENCES=1`).

The previous model carried live checks for the open GAP items (S/H released
before the converter captured, mux change mid-conversion, strobe while
holding, open TIA, bias out of range). This one does not.
`tb/tb_agriasic_asic_top.sv` re-checks the parts that matter at chip level
against the model's own sampler, plus an end-to-end impedance check; the
mux-stability property lives in `tb/smoke/tb_agriasic_digital_top.sv`.

## Selecting a view

| Build | Define | Sources | `agriasic_afe_top` resolves to |
|---|---|---|---|
| Simulation | `AGRIASIC_AFE_BEHAVIORAL` | include `rtl/analog/*.sv` | the model in this directory |
| Synthesis / STA | *(none)* | **omit** `rtl/analog/` | the `.lib` cell, as a blackbox |

The define does exactly one thing beyond selecting sources: it switches
`agriasic_asic_top`'s analog ports between `real` (behavioural) and `wire`
(synthesis). That is the only `ifdef` in the wrapper, and a `real` port is
not synthesisable, which is why it cannot be avoided.

Synthesis setup:

```tcl
read_lib lib/agriasic_afe_top.lib        ;# lc_shell, then write_lib -format db
# do NOT analyze rtl/analog/*.sv
set_dont_touch [get_cells u_afe]
```

**The digital synthesis target is still `agriasic_digital_rv32i_top`**, where
the AFE is not instantiated at all and `afe_adc_comp_i` is an ordinary input
constrained by `set_input_delay`. The library is only needed if you
synthesise or run STA on `agriasic_asic_top`.

## Checking the model

```bash
bash tb/rv32i_regression/lint_asic_top.sh    # chip top: digital + AFE (verify_all stage 23)
bash tb/rv32i_regression/lint_top.sh         # digital synthesis target, unchanged
```

The model needs `--timing`: the AFE boundary carries no clock, so the
continuous-time blocks advance on `#` delays.

## Two simulator traps, both already hit

1. A comment line whose first word after `//` is the simulator's name parses
   as a lint directive and fails the build. Reword such comments.
2. **A `real` expression that is a pure function of a narrow logic vector is
   folded into a lookup table over the whole input domain — and that table is
   emitted with an integer type**, so the build dies in hundreds of
   narrowing-conversion errors. This bit three times while building the
   model: a `case` selecting between real gain constants, the sine DAC's
   8-bit code-to-voltage map (256 entries), and the CDAC's trial-voltage map.

   Two shapes avoid it. The previous model used both deliberately, and the
   handoff model's stepped `initial forever` loop is the second:
   - selects between real constants are written as `if`/`else` chains, not a
     `case`;
   - code-to-voltage conversions are evaluated **inside a stepped `always`
     process**, not in `always_comb` or a continuous `assign`, so there is no
     combinational function over the input domain left to fold.

   Do not "simplify" either back. The failure is at C++ compile time with no
   reference to the offending line of Verilog, so it is expensive to
   rediscover.

## What the chip-top bench checks with it

`bash tb/rv32i_regression/asic_top.sh` runs firmware, digital and this model
against a tetrapolar electrode load, then checks that every SAR code equals
the code the model's comparator input implies, that the held voltage and
current survive until they are converted, that nothing clips, and that the
impedance the chip reports from its own I/Q results matches the load's
inner soil segment at 10 MHz, 1 MHz and 312.5 kHz. `asic_top.sh a2` and
`asic_top.sh a3` do the same at the other two transimpedances, with the
firmware rebuilt to select them and the load scaled 2× and 5× (less current,
as from drier soil). They are stages 20, 21 and 22 of `verify_all.sh`.

## On handoff

Ask for **four** things, not one: `.lib` (synthesis/STA), LEF (place and
route), GDS, and a **Verilog functional view** (simulation). A `.lib` alone
cannot be simulated. If no functional view is available, the model here stays
as the permanent stand-in — which is why its port list is written to be the
specification the delivered macro must meet.
