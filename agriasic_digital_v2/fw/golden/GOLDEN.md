# Golden firmware image

This is the image synthesized into the boot ROM (`rtl/rv32i/agriasic_boot_rom.sv`)
and shadow-loaded into IMEM when the BOOT_SEL strap is low. It is frozen at
tapeout: promote a new build only when it has passed the full regression.

- Promoted: 2026-12-24
- Words: 152 (608 bytes)
- SHA-256 of the hex file: `24b6e836320d9adad0c675679092ff13bde23410db40752a14be842eacb7fc14`

Regenerate the ROM RTL from this image with `python3 gen_boot_rom.py`.
