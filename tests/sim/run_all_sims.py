#!/usr/bin/env python3
"""
Run all simulation tests for papilio_wishbone_hdmi.

Discovers all tb_*.v files in this directory and runs them with iverilog/vvp.
Uses papilio_dev_tools run_sim module for simulation infrastructure.

Usage:
    python run_all_sims.py

Requirements:
    - OSS CAD Suite (iverilog, vvp) on PATH or in standard install locations
    - papilio_dev_tools library present in workspace

Author: Papilio Labs
License: MIT
"""

import sys
import os
import glob
import subprocess
from pathlib import Path

# ---------------------------------------------------------------------------
# Locate papilio_dev_tools/scripts on the Python path
# ---------------------------------------------------------------------------
_this_dir   = Path(__file__).resolve().parent          # tests/sim/
_lib_root   = _this_dir.parent.parent        # papilio_wishbone_hdmi/
_dev_tools  = _lib_root.parent / "papilio_dev_tools" / "scripts"

sys.path.insert(0, str(_dev_tools))

try:
    import run_sim
except ImportError:
    print("Error: Could not import run_sim from papilio_dev_tools/scripts", file=sys.stderr)
    print(f"  Expected path: {_dev_tools}", file=sys.stderr)
    print("  Ensure papilio_dev_tools is present alongside this library.", file=sys.stderr)
    sys.exit(1)

# ---------------------------------------------------------------------------
# Gateware sources to include when compiling testbenches
# ---------------------------------------------------------------------------
GATEWARE_DIR = _lib_root / "gateware"

# The HDMI audio testbenches use the complete block
HDMI_SOURCES = ([str(p) for p in sorted(GATEWARE_DIR.glob("*.v"))]
                + [str(p) for p in sorted((GATEWARE_DIR / "third_party" / "hdl-util-hdmi").glob("*.v"))]
                + [str(_this_dir / "hdmi_primitives_stub.v")])

# Arguments for decode_hdmi.py after a testbench that writes TMDS words
DECODE_AFTER = {
    "tb_hdmi_audio.v": ["tb_hdmi_audio_on.txt", "--off", "tb_hdmi_audio_off.txt", "--muted-tail"],
    "tb_hdmi_audio_480p.v": ["tb_hdmi_audio_480p.txt", "--mode", "480p"],
}

# Modules under test — add the DUT sources for each testbench
TESTBENCH_SOURCES = {
    "tb_hdmi_audio.v": HDMI_SOURCES,
    "tb_hdmi_audio_480p.v": HDMI_SOURCES,
    "tb_hdmi_audio_off.v": HDMI_SOURCES,
    "tb_hdmi_mode.v": HDMI_SOURCES,
    "tb_hdmi_audio_reset.v": HDMI_SOURCES,
    "tb_font_rom.v": [
        str(GATEWARE_DIR / "char_ram_8x8.v"),
    ],
    "tb_wb_video_testpattern.v": [
        str(GATEWARE_DIR / "wb_video_testpattern.v"),
    ],
    "tb_wb_video_framebuffer.v": [
        str(GATEWARE_DIR / "wb_video_framebuffer.v"),
        str(GATEWARE_DIR / "framebuffer_ram.v"),
    ],
    "tb_wb_video_text.v": [
        str(GATEWARE_DIR / "wb_video_text.v"),
        str(GATEWARE_DIR / "text_ram_dp.v"),
        str(GATEWARE_DIR / "char_ram_8x8.v"),
    ],
}


def find_testbenches():
    """Find all testbench files (tb_*.v) in this directory."""
    return sorted(Path(_this_dir).glob("tb_*.v"))


def resolve_sources(testbench_name):
    """Return list of source files for a testbench, filtering out missing files."""
    sources = [str(_this_dir / testbench_name)]
    extra = TESTBENCH_SOURCES.get(testbench_name, [])
    for src in extra:
        if Path(src).exists():
            sources.append(src)
        else:
            # Check archive directory
            archive_path = GATEWARE_DIR / "archive" / Path(src).name
            if archive_path.exists():
                sources.append(str(archive_path))
            else:
                print(f"  Warning: source not found, skipping: {src}")
    return sources


def run_testbench(testbench: Path, oss_cad_path) -> bool:
    """Compile and run a single testbench."""
    print(f"\n{'='*60}")
    print(f"Running: {testbench.name}")
    print("=" * 60)

    sources = resolve_sources(testbench.name)
    output  = str(_this_dir / testbench.stem) + ".vvp"

    success = run_sim.compile_verilog(
        sources    = sources,
        output     = output,
        include_dirs = [str(GATEWARE_DIR)],
        standard   = "2012",
        oss_cad_path = oss_cad_path,
    )
    if not success:
        return False

    if not run_sim.run_simulation(output, oss_cad_path=oss_cad_path):
        return False
    if testbench.name in DECODE_AFTER:
        decoder = [sys.executable, str(_this_dir / "decode_hdmi.py")] + DECODE_AFTER[testbench.name]
        return subprocess.run(decoder, cwd=str(_this_dir)).returncode == 0
    return True


def main():
    print("=" * 60)
    print("papilio_wishbone_hdmi — Simulation Test Runner")
    print("=" * 60)

    # Testbenches write their dump files to the current directory
    os.chdir(_this_dir)

    # Set up environment (finds OSS CAD Suite)
    oss_cad_path = run_sim.setup_environment()

    # Discover testbenches
    testbenches = find_testbenches()
    if not testbenches:
        print("No testbenches found (tb_*.v)")
        return 0

    print(f"\nFound {len(testbenches)} testbench(es):")
    for tb in testbenches:
        print(f"  - {tb.name}")

    # Run each testbench
    results = []
    for tb in testbenches:
        success = run_testbench(tb, oss_cad_path)
        results.append((tb.name, success))

    # Summary
    print(f"\n{'='*60}")
    print("Test Summary")
    print("=" * 60)

    passed = sum(1 for _, ok in results if ok)
    failed = len(results) - passed

    for name, ok in results:
        status = "[PASS]" if ok else "[FAIL]"
        print(f"  {status}: {name}")

    print(f"\nTotal: {len(results)} | Passed: {passed} | Failed: {failed}")

    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
