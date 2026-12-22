# Golden firmware image

This is the image synthesized into the boot ROM (`rtl/rv32i/agriasic_boot_rom.sv`)
and shadow-loaded into IMEM when the BOOT_SEL strap is low. It is frozen at
tapeout: promote a new build only when it has passed the full regression.

- Promoted: 2026-10-25
- Words: 148 (592 bytes)
- SHA-256 of the hex file: `2e4dedb7d6b859a88726dd706f2dede7a89722f21a2217973e26aa74ce24cb61`
- Patched: 2026-12-22, word 58 `47058000` -> `47098000` (`li a4,1` -> `li a4,2`),
  so the ROM image writes `REG_CONV = 2` like `fw.c`. Patched rather than
  promoted because a rebuild moves every later instruction: this way the ROM
  differs from the placed-and-routed one in two bits. Same behaviour as the
  current build, different register scheduling. A later `--promote` drops the patch.

Regenerate the ROM RTL from this image with `python3 gen_boot_rom.py`.
