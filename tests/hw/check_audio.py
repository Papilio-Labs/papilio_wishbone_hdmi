#!/usr/bin/env python3
"""Measure the 1 kHz HDMI test tone in a recording.

usage: check_audio.py <recording.wav> [expected dBFS, default -12] [tolerance dB, default 3]

Takes 16-bit WAV files (for other formats: ffmpeg -i in.mkv -vn -c:a pcm_s16le out.wav). Prints level, strongest
frequency and the tone's share of the power for each second and channel. Fails unless at least one second holds a clean
tone at 1 kHz with the expected peak level, and reports silent seconds (mute). Only the standard library is used.
"""
import cmath
import math
import struct
import sys
import wave


def fft(x):
    n = len(x)
    if n == 1:
        return x
    even, odd = fft(x[0::2]), fft(x[1::2])
    t = [cmath.exp(-2j * math.pi * k / n) * odd[k] for k in range(n // 2)]
    return [even[k] + t[k] for k in range(n // 2)] + [even[k] - t[k] for k in range(n // 2)]


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    want = float(sys.argv[2]) if len(sys.argv) > 2 else -12.0
    tolerance = float(sys.argv[3]) if len(sys.argv) > 3 else 3.0
    with wave.open(sys.argv[1]) as w:
        rate, channels, width = w.getframerate(), w.getnchannels(), w.getsampwidth()
        if width != 2:
            print("ERROR: 16-bit WAV needed")
            return 2
        raw = w.readframes(w.getnframes())
    samples = struct.unpack(f"<{len(raw) // 2}h", raw)
    n, good, silent, wrong = 16384, 0, 0, 0
    print(f"{rate} Hz, {channels} channels, {len(samples) / channels / rate:.1f} s")
    for second in range(len(samples) // channels // rate):
        for ch in range(channels):
            x = [s / 32768 for s in samples[second * rate * channels + ch::channels][:n]]
            if len(x) < n:
                continue
            mean = sum(x) / n
            power = sum((v - mean) ** 2 for v in x) / n
            level = 10 * math.log10(2 * power + 1e-12)        # peak level of a sine with this power
            if level < -70:
                silent += 1
                print(f"  {second:3d} s ch {ch}: silent ({level:.1f} dBFS)")
                continue
            window = [(v - mean) * (0.5 - 0.5 * math.cos(2 * math.pi * i / n)) for i, v in enumerate(x)]
            spectrum = [abs(c) ** 2 for c in fft(window)[:n // 2]]
            k = max(range(1, n // 2 - 1), key=spectrum.__getitem__)
            a, b, c = (math.log(spectrum[k + d] + 1e-30) for d in (-1, 0, 1))
            freq = (k + 0.5 * (a - c) / (a - 2 * b + c)) * rate / n
            noise = 10 * math.log10(sum(spectrum[max(0, k - 3):k + 4]) / sum(spectrum))
            ok = abs(freq - 1000) < 1 and abs(level - want) <= tolerance and noise > -0.1
            good += ok
            wrong += not ok
            print(f"  {second:3d} s ch {ch}: {freq:8.2f} Hz, {level:6.1f} dBFS, tone share {noise:.3f} dB{'' if ok else '  <-- not the tone'}")
    print(f"tone {good}, silent {silent}, other {wrong} (channel-seconds; a second with a mute change counts as other)")
    print("RESULT: PASS" if good else "RESULT: FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
