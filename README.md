# SCR01 (`SM-H412J` / `SCR01KDU1AVK2`) USB Audio Kernel Modules

Builds `snd-hwdep.ko`, `snd-usbmidi-lib.ko`, and `snd-usb-audio.ko` for Samsung Galaxy 5G Mobile Wi-Fi SCR01 (`4.14.186-24165939`, ARM64, Android Clang `r383902` 11.0.1) via GitHub Actions.

## Included Device Ground-Truth Files
- `device.config`: Extracted directly from `/proc/config.gz` on SCR01.
- `Module.symvers`: Extracted from SCR01 `boot.img` (`__ksymtab` + `__kcrctab`), verified 32/32 against `/vendor/lib/modules/fpsgo.ko`.
- `scripts/patch_module.py`: Verifies `vermagic`, Samsung `struct module` layout (`768` bytes, `.init` at `0x158`, `.exit` at `0x2e8`), and `__versions` CRCs.
- `scripts/verify_abi.py`: Compares `genksyms` struct/symbol CRCs against `Module.symvers` so any ABI mismatch is caught before loading on device.
