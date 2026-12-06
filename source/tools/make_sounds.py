#!/usr/bin/env python3
"""Synthesised PLACEHOLDER sounds (original, not recordings of any aircraft)."""
import os, sys, wave
import numpy as np

R = 44100
rng = np.random.default_rng(7)
out = sys.argv[1]


def save(name, x):
    x = np.clip(x, -1, 1)
    with wave.open(os.path.join(out, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
        w.writeframes((x * 32767).astype('<i2').tobytes())


def lowpass(x, hz):
    f = np.fft.rfft(x)
    f /= 1 + (np.fft.rfftfreq(len(x), 1 / R) / hz) ** 4  # circular, so loops stay seamless
    y = np.fft.irfft(f, len(x))
    return y / np.abs(y).max()


def burst(ms, decay, hz, tone):
    t = np.arange(int(R * ms / 1000)) / R
    return (lowpass(rng.standard_normal(len(t)), hz) * .7 + .5 * np.sin(2 * np.pi * tone * t)) * np.exp(-t / decay)


save('click', .6 * burst(60, .006, 5000, 1900))
save('relay', .5 * burst(160, .022, 1500, 140))
t = np.arange(R * 4) / R  # whole numbers of Hz repeat exactly over 4 s
save('fans', .16 * lowpass(rng.standard_normal(len(t)), 900) + .012 * np.sin(2 * np.pi * 400 * t) + .008 * np.sin(2 * np.pi * 800 * t))
save('apu', .30 * lowpass(rng.standard_normal(len(t)), 2200) + .07 * np.sin(2 * np.pi * 620 * t) + .045 * np.sin(2 * np.pi * 1243 * t) + .1 * np.sin(2 * np.pi * 92 * t))
