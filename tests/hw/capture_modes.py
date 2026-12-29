#!/usr/bin/env python3
"""Capture the HDMI picture for every mode shown by main_hdmi_test.cpp.

usage: capture_modes.py <serial port> <out folder> <obsshot.mjs> <obs env file> [obs source]

Reads the serial log; for each "SHOW:<mode>" line waits 3 s (the picture settles) and runs
`node obsshot.mjs <env> <out>/<mode>.png [source]`. Stops at once on RESULT: FAIL; succeeds only with every mode captured and RESULT: PASS.
"""
import subprocess
import sys
import time
from pathlib import Path

import serial  # pyserial

MODES = ["test-pattern-bars", "test-pattern-grid", "test-pattern-gray", "text", "text-full", "framebuffer", "framebuffer-full", "framebuffer-window"]


def main():
    if len(sys.argv) < 5:
        print(__doc__)
        return 2
    port, out, shot, env = sys.argv[1:5]
    source = sys.argv[5:6]
    Path(out).mkdir(parents=True, exist_ok=True)
    done, result = set(), None
    with serial.Serial(port, 115200, timeout=1) as ser:
        ser.dtr = False
        ser.rts = False
        deadline = time.time() + 400
        # Success needs every expected screenshot AND a RESULT: PASS line. The result is printed
        # before and after each round of screens, so a run that starts mid-round waits for the next one.
        while time.time() < deadline and not (len(done) == len(MODES) and result == "RESULT: PASS"):
            line = ser.readline().decode(errors="replace").strip()
            if not line:
                continue
            print(line)
            if line.startswith("RESULT:"):
                result = line
                if line != "RESULT: PASS":
                    print("hardware checks failed, stopping")
                    return 1
            elif line.startswith("SHOW:"):
                mode = line[5:]
                if mode not in MODES or mode in done:
                    continue            # unknown mode, or a second round: never overwrite a capture
                time.sleep(3)
                png = str(Path(out) / f"{mode}.png")
                subprocess.run(["node", shot, env, png] + source, check=True)
                done.add(mode)
    missing = [m for m in MODES if m not in done]
    print("captured:", ", ".join(sorted(done)), "| result:", result, "| missing:", ", ".join(missing) or "none")
    return 0 if not missing and result == "RESULT: PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
