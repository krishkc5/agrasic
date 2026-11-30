# Analog integration gaps

Open questions on the analog/digital boundary, found while building the
behavioural AFE macro (`rtl/analog/agriasic_afe_top.sv`) and the chip top
(`rtl/agriasic_asic_top.sv`), and tracked since.

Each live gap is reflected in the model: either a placeholder parameter whose
value is a guess, or a check that fires. Fixing one means replacing a number
or answering a question — not changing the model's structure.

**2026-11-20: the model is now the analog team's full-chain handoff** (see
`rtl/analog/README.md`). It changes how several entries below show up in
simulation:

- **A2** cannot appear: the new S/H tracks ideally, so the chip-top bench no
  longer reports an acquisition error. The figures in A2 come from the
  previous model.
- **A4 / A8**: superseded 2026-11-22. The handoff's two-equal-pole fit was
  ruled out by analog's measured phase, and its gains were wrong by more than
  10×. Both now come from `agriasic_afe_pkg`. A4 is closed by a3's removal.
- **A5** is unchanged: ±0.45 V and 2 ns are still placeholders in the new
  model.
- The previous model's live checks are gone. The chip-top bench now checks
  converter results, hold integrity, clipping and end-to-end impedance
  against the new model's sampler instead.

The digital boundary itself is not in question. It is the eight signals of
`docs/interface_contract.md`, "Analog front-end interface (Rev 5,
tetrapolar)", and the model implements exactly those.

| | Gap | Status |
|---|---|---|
| A1 | SAR reference pair undocumented | **Closed** 2026-11-19 |
| A2 | S/H acquisition time constant inferred from a plot | Open |
| A3 | Schematic pins with no counterpart on the boundary | **Closed** (interface), numbers provisional |
| A4 | TIA gain code 3 never characterised | **Closed** 2026-11-30 — code retired |
| A5 | E1 drive excursion unspecified | Open |
| A6 | Hold release and acquisition window | **Closed** 2026-11-20 |
| A7 | Temperature channel has no route to the converter | Open |
| A8 | End-to-end current-path response after the restructure | **Partly answered** 2026-11-22; corner spread open |
| A9 | Fast-path window is narrower than the overrange flag | Open |
| A10 | DC headroom at high gain | **Closed** 2026-11-22 |
| A11 | Hold droop over the 264 ns hold | Open, bounded |

---

## A6 — hold release and acquisition window — CLOSED

Kept at the top because it was the one that looked unfixable.

The concern was that `afe_sample_o` is a one-clock pulse with no release
signal anywhere on the boundary, which seemed to force the analog to
self-time the hold against a window the firmware can move. Measured from the
chip-top bench, the budget appeared infeasible: a 450 ns conversion pair and
a 475 ns strobe period leave 25 ns to re-acquire, against roughly 76 ns
needed.

**That was wrong about the analog, in the design's favour.** The hold does
not last the whole conversion pair. It releases once the CDAC has sampled the
current channel onto its own array, so the real figures are a **264 ns hold
and 211 ns of re-acquisition** inside the same 475 ns period — 2.8× the
requirement.

Two follow-ups also came back clean:

- **The release is derived from the digital's own sequencing plus internal
  delays, not a fixed analog timer** (confirmed 2026-11-20). It therefore
  tracks whatever firmware does to `mux_settle` and `conv_cycles`, which was
  the part that looked structurally unfixable.
- **Both hold cells share controls**, so the channels release together. An
  earlier proposal to swap the conversion order so the slower current channel
  got the longer window buys nothing and was dropped. No RTL change.

---

## A2 — the acquisition time constant is read off a plot — OPEN

`SH_TAU_NS = 7.2` is inferred from the sampling slide: settling to half an
LSB of full scale takes about 6.24 time constants, and the curve crosses at
roughly 45 ns. Hold-node capacitance (2.0396 pF) comes from the subsystem
slide.

Less urgent than it was — A6's 211 ns window has margin at any plausible τ —
but it still sets a real error. Running the firmware, worst-case acquisition
error is **1.42 LSB** at the top sweep point, against the half-LSB criterion
the sampling slide itself uses. The cause is the interaction with excitation
frequency, not the settling figure: point 0 runs `exc_divider = 1`, roughly a
10 MHz excitation, where a 7.2 ns time constant is no longer negligible
against the signal's slew rate and the S/H tracks with a lag. A code-domain
ADC model cannot show this, because the error depends on where in the
waveform the strobe lands.

**Treat 1.42 LSB as an upper bound, not a measurement.** It came from the
previous model, which did not model the TIA pole at all — so the excitation
staircase reached the sampler unsmoothed and the soil model differentiated
it. The real front end rolls off at 20–28 MHz (A8) and would have filtered
much of that. The current model cannot reproduce the figure either, for the
opposite reason: its S/H tracks ideally.

**Request:** extracted switch on-resistance and hold capacitance, so this is
back-annotated rather than read off a graph. Neither model can close it —
one overstates the error and the other cannot show it.

---

## A3 — schematic pins with no counterpart — CLOSED for the interface

The ADC schematic shows `CLK_COMP`, `RESET` and `DAC_EN`/`SAMPLE`, none of
which exist on the digital boundary. Resolved 2026-11-19: **the macro
generates them internally from `afe_adc_dac_o`, `afe_conv_start_o` and
`afe_adc_enable_o`, with no second SAR search and no code-out pin.** That is
exactly the contract.

Worth noting an earlier macro version *did* run its own successive
approximation, which would have duplicated `sar_controller` outright.
**Confirm the new version is the one that goes to layout.**

**The numbers are provisional.** Referenced to our code edge — the only
reference the boundary has:

| | |
|---|---|
| enable offset after code edge | 6.25 ns |
| DAC settling after enable | 3.125 ns |
| comparator, worst of five corners at ±1 mV | 0.96 ns |
| **total from code edge** | **10.3 ns** |

`sar_controller` waits `S_TRIAL_SET` + (`conv_cycles`+1) = 3 cycles =
18.75 ns at `REG_CONV = 1`, so there is 8.4 ns of margin. `REG_CONV = 0`
would give 12.5 ns and only 2.2 ns — **too tight; leave it at 1.**

Provisional because the 6.25 ns enable offset was measured on the *old*
sequencer. The new interface's offset is still being characterised.

---

## A4 — TIA gain code 3 never characterised — CLOSED

Closed 2026-11-30 by **retiring the code**, not by characterising it.

a3 is being removed from the macro, so `gain_decode` now aliases `AFE_CTRL`
codes 2 and 3 to `3'b001` and there is no longer a reachable code without
measured numbers behind it. `3'b100` had to go regardless: with a3 gone it
would close nothing and leave the feedback network fully open, which is the
railing condition that function's comment exists to prevent.

`3'b011` (a1 and a2 together) was considered for the spare codes and
rejected. Analog confirms it is legal but untested, and the arithmetic says
it is not worth testing: a parallel pair is dominated by the smaller
resistor, and a1 **is** the smaller one, so it lands at 11.81 kΩ — only
3.2 dB below a1. That is 0.16 decades against a current channel spanning 3–4
(see `docs/agriasic_digital_MAS.md`), and it would have re-created exactly
this gap: a selectable setting with nothing measured behind it.

The lesson worth keeping: this gap existed because a reachable code had no
characterisation. The fix was to make it unreachable.

---

## A8 — end-to-end current-path response after the restructure — PARTLY ANSWERED

The restructure is done: lower feedback resistors plus a fixed-gain stage
after the PGA, holding total transimpedance and closing A10 as a side effect.

The standing request keeps the same shape — **end-to-end gain and phase
versus frequency for the whole current path, per switch setting, not
per-stage specs** — because the off-die de-embedding works on the composite
current path against the composite voltage path, and composing stage specs
ourselves is how we would get it subtly wrong.

**Measured 2026-11-22**, and these are now the model's numbers:

| | transimpedance | cutoff | input-referred noise |
|---|---|---|---|
| a1 (`001`) | 17.06 kΩ (84.64 dBΩ) | 28.13 MHz | 458 nA |
| a2 (`010`) | 38.41 kΩ (91.69 dBΩ) | 20.60 MHz | 454 nA |

**One pole, not two.** Measured phase at 10 MHz is −19.65° (a1) and
−26.38° (a2); a single pole at those cutoffs predicts −19.57° and
−25.89°, inside half a degree, while two equal poles would predict
−25.8° at a1. The handoff model's second pole was deleted on this evidence.

The noise is essentially flat across a 2.25x gain change, which says the
feedback resistor is not setting the floor. Rf's own thermal current noise is
sqrt(4kT/Rf) and *falls* as Rf rises — integrated over each setting's noise
bandwidth it is 6.5 nA and 3.7 nA, under 1.5% of what is measured. A
higher-gain setting would therefore not have been noisier.

Net error reaching `Z = dV / I` is the current channel's lag minus the
voltage channel's (266.9 MHz, so 2.15° at 10 MHz):

| Sweep point | f | a1 phase | a1 mag | a2 phase | a2 mag |
|---|---|---|---|---|---|
| 0 | 10 MHz | −17.5° | +6.1% | −24.2° | +11.5% |
| 1 | 1 MHz | −1.8° | +0.06% | −2.6° | +0.12% |
| 2–7 | ≤312.5 kHz | <1° | negligible | <1° | negligible |

Corrected off die, not in RTL. Analog independently measures under 1° below
500 kHz, which agrees.

**Still open: the corner and temperature spread on the cutoff.** This is now
the largest remaining term in the current path, and what limits us is not the
size of the error but how well the cutoff is known. At a2, d(phase)/d(fc) is
−1.09° per MHz, so a +/-10% spread leaves +/-1.7% on magnitude and +/-20%
leaves +3.1 / −5.0%. **Ask for fc per setting with its spread, not a tighter
nominal.**

### Gain range is now 0.35 decades

Two settings span 38.41/17.06 = 2.25x. The reason the TIA was given
switchable Rf in the first place was that the return current spans **3–4
decades** across the soil range (`docs/agriasic_digital_MAS.md`). The gain
switching no longer carries that, and parallel combinations only go lower, so
a3's removal cost the dry-soil end its only gain lever. What covers the range
instead: excitation amplitude (`AFE_CTRL[5:4]`, 8x = 0.9 decades), the
converter's own span, and `REG_PAIR_LOG2` up to 64 pairs.

The two levers are not equivalent at the large-current end. Reducing
amplitude scales dV too and the PGA has no gain to recover it; lowering Rf
touches only the current channel. That asymmetry is why a *lower* setting
would have been more useful than a higher one, had either been free.

### Usable load range

Recorded because it resized the chip-top bench. The fast path binds before
the amplifier clips: 360 mV of down-swing from the 0.86 V output DC is
21.1 uA at a1 and 9.37 uA at a2. Minimum total electrode path:

| | full amplitude | eighth amplitude |
|---|---|---|
| a1 | 21.3 kΩ | 2.67 kΩ |
| a2 | 48.0 kΩ | 6.00 kΩ |

`tb_agriasic_asic_top.sv` had a 2.3 kΩ load sized to the handoff model's
1637 Ω, which draws 7x full scale at the real transimpedance and clipped
hard. It was rescaled 20x — every resistance up, capacitance down by the same
factor, so every RC product and dV are unchanged and only the current scales.

---

## A10 — DC headroom at high gain — CLOSED

Closed 2026-11-22 by the A8 restructure. Output DC is **0.86 V at both
settings** — 40 mV below VCM, against the 0.59 V that opened this gap.
Provisional: reported from memory rather than a sim run, so worth one
confirmation.

That it does **not move with gain** is the diagnostic. A DC input current
through Rf would droop 2.25x more at a2 than at a1. It does not, so the
offset is Rf-independent — an input offset voltage, or the output stage's own
reference — and the old 0.59 V figure cannot be extrapolated to this path.

Recorded so nobody re-derives it: an earlier version of this entry inferred
an 11 uA DC input current by dividing the 0.31 V of old droop by 28.18 kΩ,
and predicted a2 would sit at 0.478 V, below the fast-path floor. **That was
wrong.** One data point cannot distinguish a current through Rf from a fixed
offset, and the current mechanism was assumed. The two-setting measurement
settles it the other way.

Headroom now, against the 0.5–1.3 V fast path:

| | |
|---|---|
| down to 0.50 V | 360 mV = 92 LSB |
| up to 1.30 V | 440 mV = 113 LSB |
| effective bits, a1 | 5.5, or **8.5** with 64 pairs |
| effective bits, a2 | 4.4, or **7.4** with 64 pairs |

Roughly double what this entry previously recorded off 90 mV of swing.

Two things the digital contributes here, both still true:

- **A static DC offset is not an accuracy problem.** The measurement
  subtracts opposite excitation phases (`dv_i = Σ[D(0°) − D(180°)]`), so a
  constant offset cancels exactly. It costs headroom only. The spec is
  "enough headroom never to clip", not "output DC equals input DC" — a much
  easier target. Clipping is what breaks it, because it is nonlinear and the
  cancellation then fails.
- **Excitation amplitude is the larger lever now.** `AFE_CTRL[5:4]` selects
  full/half/quarter/eighth and firmware currently writes full. With only
  2.25x of gain range left after a3's removal (A8), amplitude's 8x is the
  bigger of the two, and after a3 it is the only lever that reaches the
  high-current end at all. Its cost: dV scales with it and the PGA has no
  gain to recover that, so it trades current-channel headroom for
  voltage-channel resolution. Lowering Rf does not.

Closed on the analog side by the A8 restructure. The one thing left for the
digital is not writing full amplitude into a load near the clipping limit —
see A8's usable load range, which is what resized the chip-top bench.

---

## A9 — the fast-path window is narrower than the overrange flag — OPEN

The converter range is 0.4–1.4 V, but the **fast sampling path is targeted at
0.5–1.3 V** (2026-11-19) — codes 26 to 230 of 0 to 255. Outside that window a
conversion still returns a code, but it is not trustworthy at speed.

`sar_controller.sv:242` flags overrange only at code 0 or code 255, so the
digital cannot currently tell the difference between a trustworthy code and
one outside the fast-path window. If the 0.5–1.3 V target holds, tightening
that comparison to `ADC_FAST_CODE_LO`/`ADC_FAST_CODE_HI` is a one-line change
and makes the flag mean "untrustworthy" rather than just "railed".

Deliberately not changed yet: the window is a target, not a measured limit.

---

## A11 — hold droop over the 264 ns hold — OPEN, BOUNDED

Now that A6 is understood, the current channel's sample is held for about
264 ns before the CDAC captures it. The behavioural model assumes zero
leakage (`DROOP_V_PER_US = 0.0`) and would not catch droop.

The bound is easy: half an LSB over 264 ns on 2.0396 pF allows

```text
  I_leak  <  C * dV / dt  =  2.0396 pF * 1.953 mV / 264 ns  ~=  15 nA
```

15 nA is generous at room temperature but not obviously safe at the top of an
outdoor temperature range, where junction leakage climbs. **Worth one
confirmation rather than an analysis.**

---

## A5 — E1 drive excursion unspecified — OPEN

`afe_sine_code_o` is documented as offset binary with mid-code 128 = VCM,
which fixes the centre of the excitation swing but not its span. The model
uses ±0.45 V as a placeholder.

This matters more than it looks: the excitation amplitude sets the dV the PGA
sees, and the PGA has a fixed 4.1 dB gain with no digital trim, so the drive
level is the only thing setting that channel's operating point.

**Question:** what differential swing do code 0 and code 255 produce at E1?

---

## A7 — the temperature channel has no route to the converter — OPEN

`afe_mux_sel_o` is two bits, but the interface contract defines only codes 0
(dV) and 1 (current). The subsystem slide shows a temperature divider at
`VIN_T` with no other path to the converter.

Code 2 is the obvious candidate, but that is an inference, so the model
drives VCM and warns rather than inventing the channel. `vin_t_i` is present
on the macro boundary and connected to nothing.

**Question:** is `VIN_T` meant to be mux code 2? If so the measurement FSM
needs a third channel state and the contract needs a row — small, but not
free, and better decided before tapeout.

---

## Closed, retained for context

**A1 — SAR reference pair.** Back-derived from the sampling slide's 1.953 mV
half-LSB as 0.4 V / 1.4 V; confirmed directly by the analog side on
2026-11-19. The derivation was right, and every absolute voltage in the model
now rests on a confirmed number: full scale 1.000 V, LSB 3.906 mV.

**`afe_adc_enable_o` cannot serve as a hold release.** It goes low between
the two conversions of a pair. This mattered while A6 was open; recorded so
nobody re-proposes it.
