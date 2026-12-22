#!/usr/bin/env python3
"""cef-popup-wait.py <Chromium Embedded Framework>: an extension's popup shows at once, not two seconds after the click.

The popup's renderer asks CEF which browser it belongs to. An extension's popup belongs to none, and CEF only says so after
kNewBrowserInfoResponseTimeoutMs (browser_info_manager.cc), 2000 ms with no switch for it: 2.28 s from the click to the
popup, measured. Every other page's browser is known when it asks. So the wait becomes 200 ms in the pinned framework:
two instructions that load the delay, 2 000 000 us, checked byte for byte first. Another framework stops the build here:
look for the new place, or drop this step. The build signs the framework afterwards.
Upstream's own CEF had this fixed at the source (scripts/cef-patches/extension-popup-browser-info.patch)."""
import subprocess
import sys

OFFSET = 0x3B2918  # CEF 150.0.19+gcf60f42, OBS's arm64 build
TWO_SECONDS = bytes.fromhex("03909052" "c303a072")  # movz w3, #0x8480; movk w3, #0x1e, lsl #16
A_FIFTH = bytes.fromhex("03a88152" "6300a072")      # movz w3, #0x0d40; movk w3, #0x3, lsl #16

path = sys.argv[1]
if subprocess.run(["lipo", "-archs", path], capture_output=True, text=True).stdout.split() != ["arm64"]:
    print("cef-popup-wait: not the arm64 framework, left as it is (extension popups wait two seconds)")
    sys.exit(0)
with open(path, "r+b") as f:
    f.seek(OFFSET)
    now = f.read(len(TWO_SECONDS))
    if now == A_FIFTH:
        print("cef-popup-wait: already 200 ms")
    elif now == TWO_SECONDS:
        f.seek(OFFSET)
        f.write(A_FIFTH)
        print("cef-popup-wait: 2000 ms -> 200 ms")
    else:
        sys.exit(f"cef-popup-wait: {now.hex()} at {OFFSET:#x}, not the wait this was written for (a new CEF?)")
