#!/usr/bin/env python3
"""Capture the HDMI picture for every mode shown by main_hdmi_test.cpp.

usage: capture_modes.py <serial port> <out folder> <obsshot.mjs> <obs env file> [obs source]

Reads the serial log; for each "SHOW:<mode>" line waits 3 s (the picture settles) and runs
`node obsshot.mjs <env> <out>/<mode>.png [source]`. Stops after one full round or on RESULT: FAIL.
"""
import subprocess
import sys
import time
from pathlib import Path

import serial  # pyserial

MODES = ["test-pattern-bars", "test-pattern-grid", "test-pattern-gray", "text", "text-full", "framebuffer", "framebuffer-full"]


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
        deadline = time.time() + 300
        while time.time() < deadline and len(done) < len(MODES):
            line = ser.readline().decode(errors="replace").strip()
            if not line:
                continue
            print(line)
            if line.startswith("RESULT:"):
                result = line
            if line.startswith("SHOW:"):
                mode = line[5:]
                time.sleep(3)
                png = str(Path(out) / f"{mode}.png")
                subprocess.run(["node", shot, env, png] + source, check=True)
                done.add(mode)
    print("captured:", ", ".join(sorted(done)), "|", result)
    return 0 if len(done) == len(MODES) and result == "RESULT: PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
