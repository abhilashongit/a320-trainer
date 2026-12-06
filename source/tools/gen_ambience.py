#!/usr/bin/env python3
"""Synthesises the trainer's own ambience: the airport heard through the closed flight deck, a ground power
unit, distant aircraft and ground vehicles passing, and the airframe's small ticks and creaks.
Everything is made from noise and tones here, so nothing is copied from a recording.

usage: gen_ambience.py <out_dir>
Mono, 16 bit, 22.05 kHz WAV. Loops are written to join without a seam.
"""
import os, sys, wave
import numpy as np
from scipy import signal

SR = 22050
rng = np.random.default_rng(320)


def write(path, x, peak=0.5):
    x = np.asarray(x, np.float64)
    x = x / (np.max(np.abs(x)) + 1e-12) * peak
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())


def pink(n):
    """Pink (1/f) noise by spectral shaping."""
    f = np.fft.rfftfreq(n, 1 / SR)
    s = np.fft.rfft(rng.standard_normal(n))
    s[1:] /= np.sqrt(f[1:]); s[0] = 0
    x = np.fft.irfft(s, n)
    return x / np.std(x)


def brown(n):
    x = np.cumsum(rng.standard_normal(n)); x = signal.detrend(x)
    return x / np.std(x)


def lp(x, hz, order=4):
    return signal.sosfilt(signal.butter(order, hz, 'low', fs=SR, output='sos'), x)


def hp(x, hz, order=2):
    return signal.sosfilt(signal.butter(order, hz, 'high', fs=SR, output='sos'), x)


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, hi], 'band', fs=SR, output='sos'), x)


def slow(n, seconds, depth):
    """A slow random wobble around 1, for gusts and drifting levels."""
    k = max(int(n / (seconds * SR)) + 3, 4)
    pts = 1 + depth * rng.standard_normal(k)
    return np.interp(np.arange(n), np.linspace(0, n, k), pts)


def seamless(x, fade_s=2.0):
    """Cross-fades the end into the start so the loop has no click."""
    f = int(fade_s * SR)
    head, body, tail = x[:f], x[f:-f], x[-f:]
    w = np.sin(np.linspace(0, np.pi / 2, f)) ** 2
    joined = tail * (1 - w) + head * w
    return np.concatenate([body, joined])


def apron_bed(seconds=24.0):
    """The airport through the hull: a low broadband rumble of distant engines and APUs, a little wind on the
    skin, and the far-off hum of the terminal's plant. Mostly below 400 Hz: the fuselage stops the rest."""
    n = int(seconds * SR)
    rumble = lp(brown(n), 140) * 1.0
    body = lp(pink(n), 420) * 0.35 * slow(n, 3.5, 0.25)
    wind = bp(pink(n), 180, 900) * 0.10 * np.clip(slow(n, 5.0, 0.6), 0.2, None)
    hum = sum(a * np.sin(2 * np.pi * f * np.arange(n) / SR + rng.uniform(0, 6.28))
              for f, a in [(100.0, 0.03), (200.0, 0.012), (300.0, 0.006)])
    return seamless(rumble + body + wind + hum)


def gpu_loop(seconds=12.0):
    """A diesel ground power unit beside the nose: the engine's firing pulses (1,500 rpm, six cylinders, 75 Hz)
    with their harmonics, the cooling fan, and the 400 Hz generator's faint whine, heard through the floor."""
    n = int(seconds * SR); t = np.arange(n) / SR
    fire = 75.0 * (1 + 0.004 * np.sin(2 * np.pi * 0.37 * t))
    phase = 2 * np.pi * np.cumsum(fire) / SR
    pulses = sum(np.sin(k * phase + rng.uniform(0, 6.28)) / k ** 1.3 for k in range(1, 9))
    sub = 0.6 * np.sin(phase / 2)        # the half-order of a four-stroke
    fan = lp(pink(n), 900) * 0.25
    whine = 0.03 * np.sin(2 * np.pi * 400 * t) + 0.012 * np.sin(2 * np.pi * 800 * t)
    x = lp(pulses + sub, 700) + fan + whine
    # whole-number cycles: the loop length is a multiple of the firing period
    return seamless(x, 1.0)


def jet_pass(seconds=30.0, whine_hz=2900.0, peak_at=0.5):
    """An airliner taxiing past at a distance: its fan whine sweeps down as it passes (Doppler), with the jet
    roar and a slow swell and fade. Heavily dulled, as heard through the hull."""
    n = int(seconds * SR); t = np.arange(n) / SR
    c = peak_at * seconds
    # distance falls to about 120 m and grows again; speed 8 m/s
    d = np.sqrt(120.0 ** 2 + (8.0 * (t - c)) ** 2)
    v_rad = 8.0 * 8.0 * (t - c) / d                      # rate the distance changes
    doppler = 343.0 / (343.0 + v_rad)
    env = (120.0 / d) ** 1.6
    env *= np.clip(t / 3.0, 0, 1) * np.clip((seconds - t) / 3.0, 0, 1)
    phase = 2 * np.pi * np.cumsum(whine_hz * doppler) / SR
    whine = np.sin(phase) + 0.4 * np.sin(2 * phase * 1.003)
    whine = lp(whine * (1 + 0.15 * lp(rng.standard_normal(n), 30)), 3500) * 0.12
    roar = lp(pink(n), 600) * 0.9 + lp(brown(n), 120) * 0.8
    x = (roar + whine) * env
    return lp(x, 2200)


def tug_pass(seconds=16.0):
    """A baggage tractor or tug crossing the apron near the nose: a small diesel revving, then easing off."""
    n = int(seconds * SR); t = np.arange(n) / SR
    rpm = 1400 + 500 * np.exp(-((t - 5.0) / 2.5) ** 2) + 120 * np.sin(2 * np.pi * 0.21 * t)
    fire = rpm / 60.0 * 2.0                               # four cylinders, four-stroke
    phase = 2 * np.pi * np.cumsum(fire) / SR
    eng = sum(np.sin(k * phase + rng.uniform(0, 6.28)) / k for k in range(1, 7)) + 0.5 * np.sin(phase / 2)
    tyres = bp(pink(n), 200, 1200) * 0.15
    env = np.exp(-((t - seconds * 0.45) / (seconds * 0.28)) ** 2)
    env *= np.clip(t / 1.0, 0, 1) * np.clip((seconds - t) / 1.0, 0, 1)
    return lp((lp(eng, 900) + tyres) * env, 1600)


def creak(kind):
    """A tick or creak of the airframe and trim as the skin warms or cools: a few damped resonances."""
    if kind == 'tick':
        n = int(0.25 * SR); t = np.arange(n) / SR
        modes = [(rng.uniform(1800, 4200), 0.02), (rng.uniform(700, 1500), 0.04), (rng.uniform(3500, 6000), 0.012)]
        x = sum(np.sin(2 * np.pi * f * t) * np.exp(-t / tau) * rng.uniform(0.4, 1.0) for f, tau in modes)
        x[:30] *= np.linspace(0, 1, 30)
        return x
    # a creak: a stick-slip train of small impulses through a panel resonance
    n = int(rng.uniform(0.4, 0.9) * SR); t = np.arange(n) / SR
    rate = rng.uniform(35, 90) * (1 + 0.5 * np.sin(np.pi * t / t[-1]))
    clicks = np.zeros(n)
    at = 0.0
    while at < t[-1]:
        i = int(at * SR)
        clicks[i] = rng.uniform(0.3, 1.0)
        at += 1.0 / np.interp(at, t, rate) * rng.uniform(0.7, 1.3)
    f0 = rng.uniform(280, 650)
    res = signal.lfilter(*signal.iirpeak(f0, 9, fs=SR), clicks) + 0.5 * signal.lfilter(*signal.iirpeak(f0 * 2.7, 12, fs=SR), clicks)
    return res * np.sin(np.pi * t / t[-1]) ** 0.5


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for i, name in enumerate('abcd'):
        write(f'{out}/apron_{name}.wav', apron_bed(24.0 + i * 1.7), 0.5)   # lengths differ: they never line up
    write(f'{out}/gpu.wav', gpu_loop(), 0.5)
    for i, (hz, peak) in enumerate([(2900, 0.5), (3300, 0.45), (2500, 0.55)]):
        write(f'{out}/jet_pass_{i + 1}.wav', jet_pass(30.0 + 4 * i, hz, peak), 0.5)
    for i in range(2):
        write(f'{out}/tug_pass_{i + 1}.wav', tug_pass(14.0 + 3 * i), 0.5)
    for i in range(4):
        write(f'{out}/tick_{i + 1}.wav', creak('tick'), 0.5)
    for i in range(4):
        write(f'{out}/creak_{i + 1}.wav', creak('creak'), 0.5)


if __name__ == '__main__':
    main()
