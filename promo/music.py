"""Composes an original, royalty-free background track for the promo.

Soft strings pad + piano arpeggios + bass in C major, 76 BPM, I-V-vi-IV.
The structure follows the video: pads alone under the opening cards, the
piano enters on the title card (~16s), bells join on the benefits card
(~70s), and it resolves on a held C chord under the credits.

Usage: .venv/Scripts/python music.py  ->  assets/music.wav
"""
import wave

import numpy as np

SR = 44100
BPM = 76
BEAT = 60 / BPM
BAR = 4 * BEAT
BARS = 28                      # ~88 s; build.mjs trims to the video length
LEN = int(SR * (BARS * BAR + 4))
rng = np.random.default_rng(7)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


# C, G/B, Am, F  (midi notes: bass, then chord tones)
PROG = [
    (36, [60, 64, 67]),   # C
    (35, [59, 62, 67]),   # G/B
    (33, [57, 60, 64]),   # Am
    (29, [57, 60, 65]),   # F
]

out_l = np.zeros(LEN)
out_r = np.zeros(LEN)


def add(sig, start, gain=1.0, pan=0.0):
    i = int(start * SR)
    j = min(LEN, i + len(sig))
    if i >= LEN:
        return
    l, r = np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)
    out_l[i:j] += sig[: j - i] * gain * l
    out_r[i:j] += sig[: j - i] * gain * r


def env_adsr(n, a, r):
    e = np.ones(n)
    na, nr = int(a * SR), int(r * SR)
    e[:na] = np.linspace(0, 1, na)
    e[-nr:] *= np.linspace(1, 0, nr)
    return e


def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.empty_like(x)
    acc = 0.0
    for k in range(len(x)):          # one-pole filter
        acc = (1 - a) * x[k] + a * acc
        y[k] = acc
    return y


def pad_note(midi, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(midi)
    s = np.zeros(n)
    for det in (-0.12, 0.0, 0.11):   # detuned soft saws (few harmonics)
        ff = f * 2 ** (det / 12)
        for h in range(1, 7):
            s += np.sin(2 * np.pi * ff * h * t + rng.uniform(0, 6.28)) / h ** 1.4
    s *= env_adsr(n, 1.2, 1.6)
    return s / 6


def piano_note(midi, dur=2.5):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(midi)
    s = np.zeros(n)
    for h, amp in ((1, 1.0), (2, 0.45), (3, 0.2), (4, 0.1), (5, 0.05)):
        s += amp * np.sin(2 * np.pi * f * h * t) * np.exp(-t * (2.2 + h * 0.9))
    s *= np.minimum(1, t / 0.004)    # soft hammer attack
    return s


def bell_note(midi, dur=3.5):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(midi)
    s = np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t * 3)
    return s * np.exp(-t * 1.3) * np.minimum(1, t / 0.003)


def bass_note(midi, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = np.sin(2 * np.pi * hz(midi) * t) + 0.25 * np.sin(2 * np.pi * hz(midi) * 2 * t)
    return s * env_adsr(n, 0.08, 0.8)


PIANO_FROM, BELLS_FROM, END_BAR = 5, 22, 26
ARP = [0, 1, 2, 3, 2, 1, 2, 3]       # index into [root+12, 3rd, 5th, octave]
MELODY = [76, 74, 72, 74, 76, 79, 77, 76]

for b in range(BARS):
    t0 = b * BAR
    bass, chord = PROG[b % 4]
    if b >= END_BAR:                 # resolve: one long C chord
        if b == END_BAR:
            for m in [48, 60, 64, 67, 72]:
                add(pad_note(m, BAR * 2 + 2), t0, 0.33 if m < 72 else 0.18, pan=(m - 62) / 30)
            add(bass_note(36, BAR * 2), t0, 0.2)
            add(piano_note(72, 5), t0, 0.22)
            add(piano_note(60, 5), t0, 0.18)
        continue
    swell = min(1.0, 0.45 + b * 0.12)
    for m in chord:
        add(pad_note(m, BAR + 1.2), t0, 0.30 * swell, pan=(m - 62) / 24)
    if b >= 2:
        add(bass_note(bass, BAR), t0, 0.17)
    if b >= PIANO_FROM:
        tones = [chord[0] + 12, chord[1] + 12, chord[2] + 12, chord[0] + 24]
        for k, idx in enumerate(ARP):
            add(piano_note(tones[idx]), t0 + k * BEAT / 2, 0.16 if k % 2 else 0.21, pan=0.25 * (1 if k % 2 else -1))
    if b >= BELLS_FROM:
        add(bell_note(MELODY[(b - BELLS_FROM) * 2 % len(MELODY)] + 12), t0, 0.07, pan=-0.3)
        add(bell_note(MELODY[((b - BELLS_FROM) * 2 + 1) % len(MELODY)] + 12), t0 + 2 * BEAT, 0.06, pan=0.3)

# warm it up and add a simple stereo reverb (convolution with decaying noise)
out_l, out_r = lowpass(out_l, 5200), lowpass(out_r, 5200)
ir_len = int(2.8 * SR)
decay = np.exp(-np.arange(ir_len) / SR * 2.4)
for ch in (0, 1):
    ir = rng.standard_normal(ir_len) * decay
    ir /= np.abs(ir).sum() / 6
    src = out_l if ch == 0 else out_r
    n = len(src) + ir_len
    wet = np.fft.irfft(np.fft.rfft(src, n) * np.fft.rfft(ir, n), n)[: len(src)]
    if ch == 0:
        out_l = 0.75 * src + 0.35 * wet
    else:
        out_r = 0.75 * src + 0.35 * wet

stereo = np.stack([out_l, out_r], axis=1)
stereo *= 0.89 / np.abs(stereo).max()          # normalise to about -1 dBFS
fade = int(3 * SR)
stereo[-fade:] *= np.linspace(1, 0, fade)[:, None]
pcm = (stereo * 32767).astype("<i2")
with wave.open("assets/music.wav", "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print(f"assets/music.wav  {len(pcm) / SR:.1f}s")
