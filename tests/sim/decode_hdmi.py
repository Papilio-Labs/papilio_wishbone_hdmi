#!/usr/bin/env python3
"""Decode TMDS words written by the audio testbenches and check them against the HDMI 1.4 rules.

usage: decode_hdmi.py <on.txt> [--off off.txt] [--mode 720p|480p] [--muted-tail]

Each input line is one pixel clock: 30 bits in hex, {channel 2, channel 1, channel 0}. The decoder is written from the
specification and shares nothing with the gateware. It checks
  - preambles, guard bands, data island length, minimum control periods, sync timing;
  - TERC4 codes, BCH ECC of every header and subpacket (as a polynomial division), InfoFrame checksums and contents;
  - audio clock regeneration N, CTS and rate;
  - IEC 60958 framing: block start every 192 frames, parity, channel status (48 kHz, 16 bits, channel numbers);
  - the samples: an unbroken 1 kHz sine at -12 dBFS, right = -left/2, then silence if --muted-tail;
  - with --off: the decoded picture is the one of the audio-off (DVI) encoder.
Prints PASSED or ERROR lines.
"""
import argparse
import math
import sys

CTRL = {0b1101010100: 0, 0b0010101011: 1, 0b0101010100: 2, 0b1010101011: 3}
TERC4 = {c: i for i, c in enumerate([
    0b1010011100, 0b1001100011, 0b1011100100, 0b1011100010, 0b0101110001, 0b0100011110, 0b0110001110, 0b0100111100,
    0b1011001100, 0b0100111001, 0b0110011100, 0b1011000110, 0b1010001110, 0b1001110001, 0b0101100011, 0b1011000011])}
VIDEO_GUARD = (0b1011001100, 0b0100110011, 0b1011001100)
ISLAND_GUARD = 0b0100110011
MODES = {
    #        line  lines  active      hs  vs   neg    CTS    VIC  pixel clock
    "720p": (1650, 750, (1280, 720), 40, 5, False, 74250, 4, 74.25e6),
    "480p": (858, 525, (720, 480), 62, 6, True, 27000, 3, 27.0e6),
}
errors = []


def err(message):
    errors.append(message)
    if len(errors) <= 20:
        print("ERROR:", message)


def tmds_table():
    table = []
    for w in range(1024):
        d = w & 0xFF
        if w & 0x200:
            d ^= 0xFF
        o = d & 1
        for i in range(1, 8):
            bit = ((d >> i) ^ (d >> (i - 1))) & 1
            o |= (bit if w & 0x100 else bit ^ 1) << i
        table.append(o)
    return table


VIDEO = tmds_table()


def load(path):
    with open(path) as f:
        words = [int(x, 16) for x in f]
    return [(w & 1023, (w >> 10) & 1023, (w >> 20) & 1023) for w in words]


def bch_ok(bits):
    """bits in transmission order (first = highest power); divisible by x^8 + x^7 + x^6 + 1."""
    r = 0
    for b in bits:
        r = (r << 1) | b
        if r & 0x100:
            r ^= 0x1C1
    return r == 0


def to_int(bits):
    return sum(b << i for i, b in enumerate(bits))


def parse(px):
    """Split into control / video / island periods. Returns (videos, packets, syncs)."""
    videos, packets, syncs = [], [], []
    n, i, islands = len(px), 0, 0
    ctl_run, first = [], True
    while i < n:
        a, b, c = px[i]
        if a in CTRL and b in CTRL and c in CTRL:
            ctl_run.append((CTRL[b], CTRL[c]))       # (ctl1:0, ctl3:2)
            syncs.append(CTRL[a])
            i += 1
            continue
        pre = 0
        while pre < len(ctl_run) and ctl_run[-1 - pre] != (0, 0):
            pre += 1
        kinds = set(ctl_run[len(ctl_run) - pre:])
        if pre != 8 or len(kinds) != 1:
            err(f"pixel {i}: preamble is {pre} clocks of {kinds}, want 8 of one kind")
            return videos, packets, syncs
        if any(k != (0, 0) for k in ctl_run[:-8]):
            err(f"pixel {i}: stray CTL bits before the preamble")
        if len(ctl_run) < 12 and not first:
            err(f"pixel {i}: control period of {len(ctl_run)} clocks, minimum 12")
        ctl_run, first, kind = [], False, kinds.pop()
        if kind == (1, 0):                             # video
            for k in range(2):
                if i + k < n and px[i + k] != VIDEO_GUARD:
                    err(f"pixel {i + k}: no video guard band after the video preamble")
            syncs += [syncs[-1]] * min(2, n - i)
            i += 2
            start = i
            while i < n and px[i][0] not in CTRL:
                i += 1
            syncs += [syncs[-1]] * (i - start)
            if i < n:
                videos.append((start, i))
        elif kind == (1, 1):                           # data island
            for k in range(2):
                if i + k < n:
                    if px[i + k][1:] != (ISLAND_GUARD, ISLAND_GUARD) or TERC4.get(px[i + k][0], 0) < 12:
                        err(f"pixel {i + k}: bad leading island guard band")
                    syncs.append(TERC4.get(px[i + k][0], 0) & 3)
            i += 2
            start, data = i, []
            while i < n and px[i][1] != ISLAND_GUARD:
                if not all(w in TERC4 for w in px[i]):
                    err(f"pixel {i}: not a TERC4 code")
                    return videos, packets, syncs
                data.append(tuple(TERC4[w] for w in px[i]))
                syncs.append(data[-1][0] & 3)
                if ((data[-1][0] >> 3) & 1) != (len(data) > 1):
                    err(f"pixel {i}: channel 0 bit 3 must be 0 only in the first clock of an island")
                i += 1
            if i + 1 >= n:
                break                                  # the file ends inside this island
            for k in range(2):
                if px[i + k][1:] != (ISLAND_GUARD, ISLAND_GUARD) or TERC4.get(px[i + k][0], 0) < 12:
                    err(f"pixel {i + k}: bad trailing island guard band")
                syncs.append(TERC4.get(px[i + k][0], 0) & 3)
            i += 2
            if len(data) % 32 or not 1 <= len(data) // 32 <= 18:
                err(f"pixel {start}: island of {len(data)} clocks")
            islands += 1
            for p in range(len(data) // 32):
                chunk = data[p * 32:p * 32 + 32]
                header = [(d[0] >> 2) & 1 for d in chunk]
                subs = [[(d[1 + half] >> s) & 1 for d in chunk for half in (0, 1)] for s in range(4)]
                for name, bits in [("header", header)] + [(f"subpacket {s}", subs[s]) for s in range(4)]:
                    if not bch_ok(bits):
                        err(f"pixel {start + p * 32}: BCH error in the {name}")
                packets.append((start + p * 32, to_int(header[:24]), [to_int(s[:56]) for s in subs]))
        else:
            err(f"pixel {i}: unknown preamble {kind}")
            return videos, packets, syncs
    print(f"{n} pixel clocks: {len(videos)} video lines, {islands} data islands, {len(packets)} packets")
    return videos, packets, syncs


def runs(bits):
    out, start = [], 0
    for i in range(1, len(bits)):
        if bits[i] != bits[i - 1]:
            out.append((bits[start], start, i - start))
            start = i
    return out[1:]                                     # the first run is cut off


def check_syncs(syncs, mode):
    line, lines, _, hw, vw, neg = MODES[mode][:6]
    for name, bit, width, period in (("HSYNC", 1, hw, line), ("VSYNC", 2, vw * line, line * lines)):
        # the first pulse is stretched by the reset
        pulses = [r for r in runs([bool(s & bit) != neg for s in syncs]) if r[0]][1:]
        if not pulses:
            err(f"no {name} pulse")
        if any(r[2] != width for r in pulses):
            err(f"{name} width {sorted({r[2] for r in pulses})}, want {width}")
        gaps = {b[1] - a[1] for a, b in zip(pulses, pulses[1:])}
        if gaps - {period}:
            err(f"{name} period {gaps}, want {period}")


def infoframe(name, pos, header, body, length, version):
    if (header >> 8) & 0xFF != version or header >> 16 != length:
        err(f"{name} at {pos}: header {header:06x}")
    if (sum(header.to_bytes(3, "little")) + sum(body[:length + 1])) & 0xFF:
        err(f"{name} at {pos}: checksum")


def check_packets(packets, mode, muted_tail, total):
    line, lines, _, _, _, _, cts_want, vic, clock = MODES[mode]
    count, acr, samples, block = {}, [], [], None
    status = ([], [])
    for pos, header, subs in packets:
        kind = header & 0xFF
        body = b"".join(s.to_bytes(7, "little") for s in subs)
        count[kind] = count.get(kind, 0) + 1
        if kind == 0x00:
            pass
        elif kind == 0x01:
            if len(set(subs)) != 1:
                err(f"ACR at {pos}: subpackets differ")
            b = body
            cts = (b[1] & 15) << 16 | b[2] << 8 | b[3]
            n = (b[4] & 15) << 16 | b[5] << 8 | b[6]
            if (n, cts) != (6144, cts_want):
                err(f"ACR at {pos}: N {n} CTS {cts}")
            acr.append(pos)
        elif kind == 0x02:
            if (header >> 8) & 0xFF != 0x0F or (header >> 16) & 0x0F:
                err(f"audio packet at {pos}: header {header:06x}")
            for s in range(4):
                left, right, flags = subs[s] & 0xFFFFFF, (subs[s] >> 24) & 0xFFFFFF, subs[s] >> 48
                for word, f in ((left, flags & 15), (right, flags >> 4)):
                    if (bin(word).count("1") + bin(f).count("1")) & 1:
                        err(f"audio packet at {pos}: parity")
                    if f & 3:
                        err(f"audio packet at {pos}: V or U set")
                if (left | right) & 0xFF:
                    err(f"audio packet at {pos}: more than 16 bits")
                start = (header >> (20 + s)) & 1
                if start:
                    if block not in (None, 192):
                        err(f"audio packet at {pos}: block of {block} frames")
                    block = 0
                if block is not None:
                    if block < 192:
                        status[0].append((flags >> 2) & 1)
                        status[1].append((flags >> 6) & 1)
                    block += 1
                signed = [((w >> 8) ^ 0x8000) - 0x8000 for w in (left, right)]
                samples.append(tuple(signed))
        elif kind == 0x82:
            infoframe("AVI InfoFrame", pos, header, body, 13, 2)
            if (body[1] >> 5) & 3 or body[4] != vic or body[3] != 0x88 or body[5] & 0x3F:
                err(f"AVI InfoFrame at {pos}: {body[:14].hex()}")
        elif kind == 0x83:
            infoframe("SPD InfoFrame", pos, header, body, 25, 1)
            if body[1:9] != b"Papilio\0" or body[9:25] != b"Retrocade".ljust(16, b"\0") or body[25] != 8:
                err(f"SPD InfoFrame at {pos}: {body[1:26]}")
        elif kind == 0x84:
            infoframe("audio InfoFrame", pos, header, body, 10, 1)
            if body[1] != 0x01 or any(body[2:11]):
                err(f"audio InfoFrame at {pos}: {body[:11].hex()}")
        else:
            err(f"packet at {pos}: type {kind:02x}")
    names = {0: "null", 1: "ACR", 2: "audio sample", 0x82: "AVI", 0x83: "SPD", 0x84: "audio InfoFrame"}
    print("packets:", ", ".join(f"{names.get(k, hex(k))} {v}" for k, v in sorted(count.items())))

    fields = total // (line * lines)
    for k in (0x82, 0x83, 0x84):
        if count.get(k, 0) < fields:
            err(f"{names[k]}: {count.get(k, 0)} in {fields} fields")
    slack = 2 * line
    for a, b in zip(acr, acr[1:]):
        if abs(b - a - cts_want) > slack:
            err(f"ACR spacing {b - a}, want about {cts_want}")
    if len(acr) < total // cts_want - 1:
        err(f"only {len(acr)} ACR packets")

    for ch in (0, 1):
        blocks = [status[ch][i:i + 192] for i in range(0, len(status[ch]) - 191, 192)]
        if not blocks:
            err("no complete channel status block")
        for b in blocks:
            value = to_int(b)
            fields_ok = (value & 0b11 == 0, value >> 2 & 1 == 1, value >> 20 & 15 == ch + 1,
                         value >> 24 & 15 == 0b0010, value >> 32 & 15 == 0b0010, value >> 40 == 0)
            if not all(fields_ok):
                err(f"channel status {ch}: {value:x} {fields_ok}")

    expected_count = total / clock * 48000
    if abs(len(samples) - expected_count) > 12:
        err(f"{len(samples)} samples, want about {expected_count:.0f}")
    quarter = [int(8231 * math.sin(2 * math.pi * k / 48) + 0.4999) for k in range(13)]   # 4115.5 rounds down
    half = quarter + quarter[11:0:-1]
    tone = half + [-t for t in half]
    want = [(t, -(t >> 1)) for t in tone]
    silent = 0
    while muted_tail and silent < len(samples) and samples[-1 - silent] == (0, 0):
        silent += 1
    played = samples[:len(samples) - silent]
    phase = 0 if played and played[0] == want[0] else None
    if phase is None:
        # the first samples can fall into the reset: find where the table starts
        phase = next((p for p in range(48) if played and all(played[k] == want[(p + k) % 48] for k in range(8))), 0)
    bad = [k for k, s in enumerate(played) if s != want[(phase + k) % 48]]
    if bad or len(played) < 480:
        err(f"tone: {len(played)} samples, {len(bad)} wrong, first at {bad[:1]}")
    print(f"samples: {len(played)} of the 1 kHz tone (peak {max((abs(s[0]) for s in played), default=0)}), {silent} silent")
    if muted_tail and silent < 400:
        err("no silence after mute")


def check_picture(px, videos, mode, off):
    (width, height) = MODES[mode][2]
    if len(videos) < height:
        err(f"{len(videos)} active lines, want at least one field ({height})")
    if any(e - s != width for s, e in videos[1:]):
        err(f"active line lengths {sorted({e - s for s, e in videos})}, want {width}")
    if off is None:
        return
    lines, i, n = [], 0, len(off)
    while i < n:
        if off[i][0] in CTRL:
            i += 1
            continue
        start = i
        while i < n and off[i][0] not in CTRL:
            i += 1
        if i < n:
            lines.append((start, i))
    m = min(len(lines), len(videos))
    if m < height or abs(len(lines) - len(videos)) > 1:
        err(f"{len(videos)} lines with audio, {len(lines)} without")
    shift = {v[0] - o[0] for v, o in zip(videos, lines)}
    if len(shift) != 1:
        err(f"the picture moves against the DVI one: {sorted(shift)[:5]}")
    for v, o in zip(videos, lines):
        if [tuple(VIDEO[w] for w in p) for p in px[v[0]:v[1]]] != [tuple(VIDEO[w] for w in p) for p in off[o[0]:o[1]]]:
            err(f"picture line at {v[0]} differs from the audio-off picture")
            break
    print(f"picture: {m} lines compared with audio off, delay {sorted(shift)} clocks")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("on")
    ap.add_argument("--off")
    ap.add_argument("--mode", default="720p", choices=MODES)
    ap.add_argument("--muted-tail", action="store_true")
    args = ap.parse_args()
    px = load(args.on)
    videos, packets, syncs = parse(px)
    check_syncs(syncs, args.mode)
    check_packets(packets, args.mode, args.muted_tail, len(px))
    check_picture(px, videos, args.mode, load(args.off) if args.off else None)
    print("PASSED: decoded HDMI stream" if not errors else f"FAILED: {len(errors)} errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
