#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""NamiMusic 内置试听专辑《三幕风景》原创器乐合成脚本。

所有声音由 numpy 合成（无采样、无第三方素材），44.1 kHz 立体声。
输出 16-bit WAV 到 /tmp/nami-build，供 pack_demo.py 编码为 MP3。

用法: python3 build_audio.py [1|2|3|all]
"""
import json
import math
import os
import subprocess
import sys
import wave

import numpy as np

SR = 44100
BUILD = "/tmp/nami-build"
os.makedirs(BUILD, exist_ok=True)


# --------------------------------------------------------------------------
# 基础工具
# --------------------------------------------------------------------------
def f_of(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def wt_table(kind, f, cutoff=3000.0, K=24):
    """带限波表：按截止频率限制谐波数，避免混叠。"""
    N = 2048
    ph = np.arange(N) / N * 2 * np.pi
    k_max = max(1, min(K, int(cutoff * 1.6 / max(f, 30.0))))
    tb = np.zeros(N)
    for k in range(1, k_max + 1):
        if kind == "saw":
            a = 1.0 / k
        elif kind == "sq":
            a = (1.0 / k) if k % 2 else 0.0
        else:
            a = (1.0 / (k * k)) * (1 if (k // 2) % 2 == 0 else -1)
        tb += a * np.sin(k * ph)
    m = np.max(np.abs(tb))
    return tb / m if m > 1e-9 else tb


def wt_play(tb, phase):
    N = len(tb)
    x = (phase % 1.0) * N
    i0 = x.astype(np.int64) % N
    fr = x - np.floor(x)
    return tb[i0] * (1 - fr) + tb[(i0 + 1) % N] * fr


def saw_note(f, n, cutoff=2600.0, detune=0.0, vib_rate=0.0, vib_cents=0.0):
    f2 = f * 2 ** (detune / 1200.0)
    t = np.arange(n) / SR
    if vib_rate > 0:
        freq = f2 * (1 + (vib_cents / 1200.0) * np.sin(2 * np.pi * vib_rate * t))
        phase = np.cumsum(freq) / SR
    else:
        phase = f2 * t
    return wt_play(wt_table("saw", f2, cutoff), phase)


def fft_filter(x, hp=None, lp=None, slope=2.0):
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    H = np.ones_like(f)
    if hp:
        H *= 1.0 / np.sqrt(1.0 + (hp / np.maximum(f, 1e-6)) ** (2 * slope))
    if lp:
        H *= 1.0 / np.sqrt(1.0 + (f / lp) ** (2 * slope))
    return np.fft.irfft(X * H, n)


# --------------------------------------------------------------------------
# 乐器
# --------------------------------------------------------------------------
def ep(f, dur, vel=1.0, decay=2.2, idx=2.2, ratio=1.0, tine=0.32):
    """FM 电钢琴：温暖、带一点铁片敲击感。"""
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    I = idx * np.exp(-t / 0.35) + 0.12
    body = np.sin(2 * np.pi * f * t + I * np.sin(2 * np.pi * f * ratio * t))
    tn = np.sin(2 * np.pi * f * ratio * 8 * t) * np.exp(-t / 0.045) * tine
    env = (1 - np.exp(-t / 0.004)) * np.exp(-t / decay)
    rn = min(n, int(0.09 * SR))
    env[-rn:] *= np.linspace(1, 0, rn) ** 1.4
    return (body + tn) * env * vel


def piano(f, dur, vel=1.0, bright=1.0):
    """毛毡钢琴：加法合成，高次泛音衰减更快。"""
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    out = np.zeros(n)
    B = 0.00035
    for k in range(1, 14):
        fk = f * k * math.sqrt(1 + B * k * k)
        if fk > SR * 0.45:
            break
        amp = (1.0 / k ** 1.45) * math.exp(-k * 0.10 / bright)
        d = 2.2 / (1 + 0.45 * (k - 1))
        out += amp * np.sin(2 * np.pi * fk * t) * np.exp(-t / d)
    env = 1 - np.exp(-t / 0.005)
    out *= env * vel
    # 毛毡锤头的一点细噪声
    rng = np.random.default_rng(int(f * 1000) + 7)
    ham = rng.standard_normal(n) * np.exp(-t / 0.012) * 0.015 * bright
    out += ham * env * vel
    rn = min(n, int(0.10 * SR))
    out[-rn:] *= np.linspace(1, 0, rn) ** 1.3
    return out


def bass(f, dur, vel=1.0, pluck=0.55, harm=0.30):
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    x = (np.sin(2 * np.pi * f * t) + harm * np.sin(2 * np.pi * 2 * f * t)
         + 0.1 * np.sin(2 * np.pi * 3 * f * t))
    env = (1 - np.exp(-t / 0.008)) * (0.3 + 0.7 * np.exp(-t / pluck))
    rn = min(n, int(0.05 * SR))
    env[-rn:] *= np.linspace(1, 0, rn)
    return x * env * vel


def cello(f, dur, vel=1.0):
    n = max(1, int((dur + 0.5) * SR))
    t = np.arange(n) / SR
    x = saw_note(f, n, cutoff=650, vib_rate=4.6, vib_cents=9)
    x = 0.6 * x + 0.6 * np.sin(2 * np.pi * f * t)
    env = np.ones(n)
    a = int(0.35 * SR)
    env[:a] = np.linspace(0, 1, a) ** 1.5
    r = int(0.6 * SR)
    env[-r:] = np.linspace(1, 0, r) ** 1.5
    return x * env * vel * 0.5


def lead(f, dur, vel=1.0):
    n = max(1, int((dur + 0.25) * SR))
    t = np.arange(n) / SR
    x1 = saw_note(f, n, cutoff=4600, vib_rate=5.2, vib_cents=14)
    x2 = saw_note(f, n, cutoff=3600, detune=7, vib_rate=5.2, vib_cents=14)
    x = 0.65 * x1 + 0.35 * x2
    env = np.ones(n)
    a = int(0.02 * SR)
    env[:a] = np.linspace(0, 1, a)
    r = int(0.22 * SR)
    env[-r:] = np.linspace(1, 0, r) ** 1.5
    env *= 0.75 + 0.25 * np.exp(-t / 1.2)
    return x * env * vel


def pad_stereo(f, dur, vel=1.0, cutoff=1500.0, attack=1.1, release=1.8):
    n = int((dur + release) * SR)
    L = np.zeros(n)
    R = np.zeros(n)
    for det, gl, gr in ((-8, 0.75, 0.35), (0, 0.5, 0.5), (8, 0.35, 0.75)):
        v = saw_note(f, n, cutoff=cutoff, detune=det)
        L += v * gl
        R += v * gr
    env = np.ones(n)
    a_n = int(attack * SR)
    env[:a_n] = np.linspace(0, 1, a_n) ** 1.6
    r_n = int(release * SR)
    env[-r_n:] = np.linspace(1, 0, r_n) ** 1.8
    return np.stack([L * env, R * env]) * vel * 0.16


def pluck(f, dur=0.45, vel=1.0, bright=1.0, decay=0.2):
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    out = np.zeros(n)
    K = min(26, int(SR * 0.45 / f))
    for k in range(1, K + 1):
        amp = (1.0 / k) * math.exp(-k * 0.16 / bright)
        d = decay / (1 + 0.32 * (k - 1))
        out += amp * np.sin(2 * np.pi * k * f * t) * np.exp(-t / d)
    env = 1 - np.exp(-t / 0.0025)
    rn = min(n, int(0.02 * SR))
    out[-rn:] *= np.linspace(1, 0, rn)
    return out * env * vel


def glock(f, dur=2.4, vel=1.0):
    n = max(1, int(dur * SR))
    t = np.arange(n) / SR
    x = (np.sin(2 * np.pi * f * t) * np.exp(-t / (dur * 0.42))
         + 0.32 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t / (dur * 0.16))
         + 0.12 * np.sin(2 * np.pi * f * 5.40 * t) * np.exp(-t / (dur * 0.08))
         + 0.05 * np.sin(2 * np.pi * f * 8.93 * t) * np.exp(-t / (dur * 0.04)))
    x *= 1 - np.exp(-t / 0.002)
    return x * vel


def kick(vel=1.0, f0=112.0, f1=45.0, dur=0.32, decay=0.15, click=0.4):
    n = int(dur * SR)
    t = np.arange(n) / SR
    freq = f1 + (f0 - f1) * np.exp(-t / 0.04)
    phase = 2 * np.pi * np.cumsum(freq) / SR
    body = np.sin(phase) * np.exp(-t / decay)
    click_s = np.random.randn(n) * np.exp(-t / 0.0025) * click * 0.35
    x = body + click_s
    rn = int(0.02 * SR)
    x[-rn:] *= np.linspace(1, 0, rn)
    return x * vel


def snare(vel=1.0, dur=0.24, tone=188.0, decay=0.085, hp=1):
    n = int(dur * SR)
    t = np.arange(n) / SR
    noise = np.random.randn(n)
    for _ in range(hp):
        noise = np.diff(noise, prepend=0.0)
    body = np.sin(2 * np.pi * tone * t) * np.exp(-t / 0.05)
    x = noise * 0.5 * np.exp(-t / decay) + 0.45 * body
    rn = int(0.02 * SR)
    x[-rn:] *= np.linspace(1, 0, rn)
    return x * vel


def hat(vel=1.0, dur=0.07, decay=0.018, hp=2):
    n = int(dur * SR)
    t = np.arange(n) / SR
    noise = np.random.randn(n)
    for _ in range(hp):
        noise = np.diff(noise, prepend=0.0)
    return noise * 0.5 * np.exp(-t / decay) * vel


def shaker(vel=1.0, dur=0.09, decay=0.03, hp=1):
    n = int(dur * SR)
    t = np.arange(n) / SR
    noise = np.random.randn(n)
    for _ in range(hp):
        noise = np.diff(noise, prepend=0.0)
    env = (1 - np.exp(-t / 0.004)) * np.exp(-t / decay)
    return noise * 0.5 * env * vel


def rim(vel=1.0, dur=0.06):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = (np.sin(2 * np.pi * 820 * t) * np.exp(-t / 0.006)
         + 0.6 * np.sin(2 * np.pi * 1730 * t) * np.exp(-t / 0.004))
    return x * vel


def bird_chirp(seed=0):
    rng = np.random.default_rng(seed)
    notes = []
    for _ in range(rng.integers(2, 4)):
        dur = rng.uniform(0.07, 0.13)
        n = int(dur * SR)
        t = np.arange(n) / SR
        f0 = rng.uniform(2600, 3400)
        f1 = f0 + rng.uniform(-500, 900)
        freq = np.linspace(f0, f1, n)
        ph = 2 * np.pi * np.cumsum(freq) / SR
        env = np.sin(np.linspace(0, np.pi, n)) ** 1.5
        notes.append((np.sin(ph) * env, rng.uniform(0.0, 0.06)))
    total = int(sum(len(x) for x, _ in notes) + sum(g for _, g in notes) * SR + 0.05 * SR)
    out = np.zeros(total)
    pos = 0
    for x, gap in notes:
        out[pos:pos + len(x)] += x
        pos += len(x) + int(gap * SR)
    return out


# --------------------------------------------------------------------------
# 环境声床 / 混响 / 混音
# --------------------------------------------------------------------------
def ocean_bed(dur, seed=11):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n)
        low = fft_filter(noise, hp=120, lp=1400, slope=2.0)
        swell = (0.35 + 0.35 * np.sin(2 * np.pi * 0.105 * t + ch * 0.9 + 0.4)
                 + 0.30 * np.sin(2 * np.pi * 0.061 * t + 1.3 + ch * 0.5))
        swell = np.clip(swell, 0.05, None) ** 1.5
        out[ch] = low * swell
    return out / np.max(np.abs(out)) * 0.9


def rain_bed(dur, seed=21):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n)
        hi = fft_filter(noise, hp=2500, lp=9000, slope=2.0)
        mod = 0.8 + 0.2 * np.sin(2 * np.pi * 0.23 * t + ch)
        out[ch] = hi * mod
    for _ in range(int(dur * 9)):
        pos = rng.uniform(0.1, dur - 0.2)
        f = rng.uniform(1400, 4200)
        ln = int(0.03 * SR)
        tt = np.arange(ln) / SR
        ping = np.sin(2 * np.pi * f * tt) * np.exp(-tt / 0.008) * rng.uniform(0.1, 0.35)
        pan = rng.uniform(0.3, 0.7)
        i = int(pos * SR)
        if i + ln < n:
            out[0, i:i + ln] += ping * (1 - pan) * 2
            out[1, i:i + ln] += ping * pan * 2
    return out / np.max(np.abs(out)) * 0.9


def wind_bed(dur, seed=31):
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n)
        low = fft_filter(noise, hp=80, lp=420, slope=2.0)
        mod = 0.5 + 0.3 * np.sin(2 * np.pi * 0.047 * t + ch) + 0.2 * np.sin(2 * np.pi * 0.031 * t + 2 + ch)
        out[ch] = low * np.clip(mod, 0.05, None)
    return out / np.max(np.abs(out)) * 0.9


def air_bed(dur, seed=41):
    """很轻的高频“空气”底噪，给混音一点通透感。"""
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    out = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n)
        out[ch] = fft_filter(noise, hp=3500, lp=11000, slope=2.0)
    return out / (np.max(np.abs(out)) + 1e-12)


def make_ir(seconds=2.4, t60=2.2, predelay=0.022, cutoff=7500.0, seed=7):
    rng = np.random.default_rng(seed)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    ir = np.zeros((2, n))
    for ch in range(2):
        noise = rng.standard_normal(n)
        env = np.exp(-t * (6.9 / t60))
        ir[ch] = noise * env
    F = np.fft.rfft(ir, axis=1)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    F *= 1.0 / np.sqrt(1.0 + (freqs / cutoff) ** 4)
    ir = np.fft.irfft(F, axis=1)
    ir /= np.sqrt((ir ** 2).sum(axis=1, keepdims=True)) + 1e-12
    pd = int(predelay * SR)
    return np.concatenate([np.zeros((2, pd)), ir], axis=1)


def convolve_reverb(x, ir):
    L = x.shape[1] + ir.shape[1] - 1
    nfft = 1 << int(np.ceil(np.log2(L)))
    out = np.zeros_like(x)
    for ch in range(2):
        y = np.fft.irfft(np.fft.rfft(x[ch], nfft) * np.fft.rfft(ir[ch], nfft), nfft)
        out[ch] = y[: x.shape[1]]
    return out


class Mix:
    def __init__(self, dur):
        self.n = int(dur * SR)
        self.dry = np.zeros((2, self.n))
        self.send = np.zeros((2, self.n))

    def add(self, x, start, gain=1.0, pan=0.0, send=0.0):
        i = int(round(start * SR))
        if i >= self.n:
            return
        if i < 0:
            x = x[-i:]
            i = 0
        m = min(len(x), self.n - i)
        if m <= 0:
            return
        ang = (pan + 1.0) * np.pi / 4.0
        gl = math.cos(ang) * math.sqrt(2.0) * gain
        gr = math.sin(ang) * math.sqrt(2.0) * gain
        seg = x[:m]
        self.dry[0, i:i + m] += seg * gl
        self.dry[1, i:i + m] += seg * gr
        if send:
            self.send[0, i:i + m] += seg * gl * send
            self.send[1, i:i + m] += seg * gr * send

    def add_stereo(self, x2, start, gain=1.0, send=0.0):
        i = int(round(start * SR))
        if i >= self.n:
            return
        m = min(x2.shape[1], self.n - i)
        if m <= 0:
            return
        self.dry[0, i:i + m] += x2[0, :m] * gain
        self.dry[1, i:i + m] += x2[1, :m] * gain
        if send:
            self.send[0, i:i + m] += x2[0, :m] * gain * send
            self.send[1, i:i + m] += x2[1, :m] * gain * send


def eq_shelf(x, fc, gain_db, kind="high", order=2.0):
    """平滑搁架/峰值均衡（频域实现）。"""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.maximum(np.fft.rfftfreq(n, 1.0 / SR), 1e-6)
    g = 10 ** (gain_db / 20.0)
    if kind == "high":
        w = 1.0 / (1.0 + (fc / f) ** order)
    elif kind == "low":
        w = 1.0 / (1.0 + (f / fc) ** order)
    else:  # peak
        w = np.exp(-(np.log2(f / fc) / order) ** 2)
    return np.fft.irfft(X * (1.0 + (g - 1.0) * w), n)


def write_wav(path, x):
    x = np.clip(x.T, -1.0, 1.0)
    pcm = (x * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def measure_loudness(wav):
    p = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-i", wav,
         "-af", "loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"],
        capture_output=True, text=True)
    txt = p.stderr
    i = txt.rfind("{")
    j = txt.rfind("}")
    d = json.loads(txt[i:j + 1])
    return float(d["input_i"]), float(d["input_tp"]), float(d["input_lra"])


def render(mix, ir, wet=0.30, fade_in=0.6, fade_out=5.0, target_lufs=-16.0, peak_db=-1.5, name="track"):
    n = mix.n
    dry = mix.dry.copy()
    send = mix.send.copy()
    if np.max(np.abs(send)) > 0:
        wet_sig = convolve_reverb(send, ir)
        out = dry + wet * wet_sig[:, :n]
    else:
        out = dry
    for ch in range(2):
        out[ch] = fft_filter(out[ch], hp=30.0, slope=2.0)
        # 母带：切一点低频泥，抬空气感与临场感
        out[ch] = eq_shelf(out[ch], 260.0, -2.2, "peak", 0.75)
        out[ch] = eq_shelf(out[ch], 2600.0, 4.5, "high", 2.0)
        out[ch] = eq_shelf(out[ch], 4500.0, 2.5, "high", 2.0)
        out[ch] = eq_shelf(out[ch], 9000.0, 5.5, "high", 2.0)
    # 轻微立体声加宽（Mid/Side）
    mid = (out[0] + out[1]) * 0.5
    side = (out[0] - out[1]) * 0.5
    side *= 1.22
    out[0] = mid + side
    out[1] = mid - side
    fi = int(fade_in * SR)
    fo = int(fade_out * SR)
    if fi > 0:
        out[:, :fi] *= np.linspace(0, 1, fi)[None, :] ** 1.6
    if fo > 0:
        out[:, -fo:] *= np.linspace(1, 0, fo)[None, :] ** 1.6
    out -= out.mean(axis=1, keepdims=True)
    # 轻度软限幅：降低峰均比，让三首曲目都能落在目标响度附近
    pk = np.max(np.abs(out)) + 1e-12
    out /= pk
    drive = 1.9
    out = np.tanh(out * drive) / np.tanh(drive) * pk
    out *= 0.9 / (np.max(np.abs(out)) + 1e-12)
    wav = os.path.join(BUILD, name + ".wav")
    write_wav(wav, out)
    i, tp, lra = measure_loudness(wav)
    gain_db = target_lufs - i
    max_gain_db = peak_db - tp
    if gain_db > max_gain_db:
        gain_db = max_gain_db
    out *= 10 ** (gain_db / 20.0)
    pk = np.max(np.abs(out))
    lim = 10 ** (peak_db / 20.0)
    if pk > lim:
        out *= lim / pk
    write_wav(wav, out)
    i2, tp2, lra2 = measure_loudness(wav)
    peak = 20 * math.log10(np.max(np.abs(out)) + 1e-12)
    print(f"[{name}] {n / SR:.2f}s  LUFS={i2:.1f}  TP={tp2:.1f} dBTP  LRA={lra2:.1f}  peak={peak:.2f} dBFS -> {wav}")
    return wav


class Song:
    def __init__(self, bpm, bars, tail=0.0):
        self.beat = 60.0 / bpm
        self.bar = self.beat * 4.0
        self.bars = bars
        self.dur = bars * self.bar + tail
        self.mx = Mix(self.dur)

    def t(self, bar, beat=0.0):
        return bar * self.bar + beat * self.beat


# --------------------------------------------------------------------------
# Track 1 ·《海岸日落》 — F 大调，80 BPM，28 小节 + 尾音
# --------------------------------------------------------------------------
T1_CHORDS = {
    "Fmaj7": dict(ep=[53, 57, 60, 64], pad=[53, 57, 60, 64, 69], bass=41),
    "Dm7": dict(ep=[50, 53, 57, 60], pad=[50, 53, 57, 60, 65], bass=38),
    "Bbmaj7": dict(ep=[46, 50, 53, 57], pad=[46, 50, 53, 57, 62], bass=34),
    "C69": dict(ep=[48, 52, 55, 57], pad=[48, 52, 55, 57, 60], bass=36),
}


def build_track1():
    np.random.seed(101)
    s = Song(80.0, 28, tail=2.0)
    mx = s.mx
    bar, beat = s.bar, s.beat
    plan = [
        (0, 2, "Fmaj7"), (2, 2, "Dm7"),
        (4, 2, "Fmaj7"), (6, 2, "Dm7"), (8, 2, "Bbmaj7"), (10, 2, "C69"),
        (12, 2, "Fmaj7"), (14, 2, "Dm7"), (16, 2, "Bbmaj7"), (18, 2, "C69"),
        (20, 2, "Fmaj7"), (22, 2, "Dm7"), (24, 1, "Bbmaj7"), (25, 1, "C69"),
        (26, 2, "Fmaj7"),
    ]

    # 海浪
    ocean = ocean_bed(s.dur, seed=11)
    tt = np.arange(int(s.dur * SR)) / SR
    og = np.interp(tt, [0, 8, 12, 34, 38, 58, 62, 76, 82, 86],
                   [0.62, 0.62, 0.28, 0.28, 0.24, 0.24, 0.5, 0.5, 0.35, 0.0])
    mx.add_stereo(ocean * og, 0.0, 0.55, send=0.15)
    mx.add_stereo(air_bed(s.dur, seed=41), 0.0, 0.14, send=0.0)

    # 铺底 / 电钢琴 / 贝斯
    for (b0, nb, name) in plan:
        ch = T1_CHORDS[name]
        t0 = s.t(b0)
        dur_s = nb * bar
        is_intro = b0 < 4
        is_out = b0 >= 26
        pgain = 0.95 if is_intro else (1.0 if 12 <= b0 < 20 else 0.9)
        for m in ch["pad"]:
            st = pad_stereo(f_of(m), dur_s, vel=1.0,
                            cutoff=1100 if is_intro else 1250,
                            attack=1.4 if is_intro else 0.9, release=2.0)
            mx.add_stereo(st, t0, pgain * 0.9, send=0.55)
        if not is_intro:
            for b in range(nb):
                tb = s.t(b0 + b)
                for bt, v, dd in ((0.0, 0.72, 2.6), (2.5, 0.44, 1.6)):
                    for i, m in enumerate(ch["ep"]):
                        mx.add(ep(f_of(m), dd, vel=v, decay=2.4, idx=1.6, tine=0.2),
                               tb + bt * beat + i * 0.014, gain=0.8,
                               pan=-0.15 + i * 0.1, send=0.45)
        if 4 <= b0 < 20:
            for b in range(nb):
                tb = s.t(b0 + b)
                for bt, v, dd in ((0.0, 1.0, 1.4), (1.5, 0.62, 0.9), (2.0, 0.85, 1.2), (3.5, 0.58, 0.7)):
                    m = ch["bass"] + (7 if bt == 3.5 else 0)
                    mx.add(bass(f_of(m), dd * beat, vel=v), tb + bt * beat, gain=0.72, send=0.05)
        elif b0 >= 20:
            for b in range(nb):
                mx.add(bass(f_of(ch["bass"]), 3.2 * beat, vel=0.8, pluck=1.2),
                       s.t(b0 + b), gain=0.72, send=0.1)

    def ep_mel(bar0, phrase, gain=0.85, vel=0.8, octave=0.34):
        for (b, bt, m, dur_beats, v) in phrase:
            d = dur_beats * beat + 0.7
            mx.add(ep(f_of(m), d, vel=v * vel, decay=2.6, idx=1.9, tine=0.3),
                   s.t(bar0 + b, bt), gain=gain, pan=0.08, send=0.5)
            if octave > 0:
                mx.add(ep(f_of(m + 12), d * 0.9, vel=v * vel * 0.5, decay=1.6, idx=2.6, tine=0.5),
                       s.t(bar0 + b, bt), gain=gain * octave, pan=0.22, send=0.6)

    phrase_a = [
        (0, 0.0, 69, 0.5, 0.8), (0, 0.5, 72, 0.5, 0.75), (0, 1.0, 76, 1.5, 0.9), (0, 2.5, 74, 0.5, 0.7), (0, 3.0, 72, 1.0, 0.8),
        (1, 0.0, 69, 1.0, 0.8), (1, 1.0, 72, 0.5, 0.7), (1, 1.5, 74, 0.5, 0.75), (1, 2.0, 76, 2.0, 0.9),
        (2, 0.0, 77, 0.5, 0.85), (2, 0.5, 76, 0.5, 0.75), (2, 1.0, 74, 1.0, 0.8), (2, 2.0, 72, 0.5, 0.7), (2, 2.5, 69, 1.5, 0.8),
        (3, 0.0, 72, 1.0, 0.8), (3, 1.0, 74, 1.0, 0.8), (3, 2.0, 72, 2.0, 0.85),
    ]
    phrase_a2 = [
        (0, 0.0, 69, 0.5, 0.8), (0, 0.5, 72, 0.5, 0.75), (0, 1.0, 76, 1.5, 0.9), (0, 2.5, 77, 0.5, 0.8), (0, 3.0, 76, 1.0, 0.8),
        (1, 0.0, 74, 1.0, 0.8), (1, 1.0, 72, 0.5, 0.7), (1, 1.5, 74, 0.5, 0.75), (1, 2.0, 72, 2.0, 0.85),
        (2, 0.0, 74, 0.5, 0.8), (2, 0.5, 76, 0.5, 0.8), (2, 1.0, 79, 1.0, 0.9), (2, 2.0, 77, 0.5, 0.8), (2, 2.5, 76, 1.5, 0.85),
        (3, 0.0, 74, 1.0, 0.8), (3, 1.0, 72, 1.0, 0.8), (3, 2.0, 69, 2.0, 0.85),
    ]
    phrase_b = [
        (0, 0.0, 72, 0.5, 0.85), (0, 0.5, 74, 0.5, 0.8), (0, 1.0, 77, 1.5, 0.95), (0, 2.5, 76, 0.5, 0.8), (0, 3.0, 74, 1.0, 0.85),
        (1, 0.0, 72, 1.0, 0.85), (1, 1.0, 69, 0.5, 0.75), (1, 1.5, 72, 0.5, 0.8), (1, 2.0, 74, 2.0, 0.9),
        (2, 0.0, 76, 0.5, 0.85), (2, 0.5, 77, 0.5, 0.85), (2, 1.0, 79, 1.0, 0.95), (2, 2.0, 81, 0.5, 0.95), (2, 2.5, 79, 1.5, 0.9),
        (3, 0.0, 77, 1.0, 0.85), (3, 1.0, 76, 1.0, 0.85), (3, 2.0, 72, 2.0, 0.9),
    ]
    phrase_b2 = [
        (0, 0.0, 72, 0.5, 0.85), (0, 0.5, 74, 0.5, 0.8), (0, 1.0, 77, 1.5, 0.95), (0, 2.5, 79, 0.5, 0.85), (0, 3.0, 77, 1.0, 0.85),
        (1, 0.0, 76, 1.0, 0.85), (1, 1.0, 74, 0.5, 0.8), (1, 1.5, 72, 0.5, 0.8), (1, 2.0, 74, 2.0, 0.9),
        (2, 0.0, 77, 0.5, 0.9), (2, 0.5, 79, 0.5, 0.9), (2, 1.0, 81, 1.0, 0.95), (2, 2.0, 79, 0.5, 0.85), (2, 2.5, 77, 1.5, 0.9),
        (3, 0.0, 76, 1.0, 0.85), (3, 1.0, 74, 1.0, 0.85), (3, 2.0, 72, 2.0, 0.9),
    ]
    phrase_bd = [
        (0, 0.0, 77, 2.0, 0.85), (0, 2.0, 76, 1.0, 0.8), (0, 3.0, 74, 1.0, 0.8),
        (1, 0.0, 72, 2.0, 0.85), (1, 2.0, 69, 2.0, 0.8),
        (2, 0.0, 74, 2.0, 0.8), (2, 2.0, 77, 2.0, 0.85),
        (3, 0.0, 76, 2.0, 0.85), (3, 2.0, 72, 2.0, 0.8),
        (4, 0.0, 77, 1.5, 0.85), (4, 1.5, 76, 0.5, 0.75), (4, 2.0, 74, 2.0, 0.85),
        (5, 0.0, 72, 1.0, 0.8), (5, 1.0, 74, 1.0, 0.8), (5, 2.0, 72, 2.0, 0.85),
    ]
    phrase_out = [
        (0, 0.0, 53, 2.0, 0.7), (0, 1.0, 60, 2.0, 0.65), (0, 2.0, 64, 2.0, 0.65), (0, 3.0, 69, 2.0, 0.7),
        (1, 0.0, 72, 3.0, 0.75), (1, 1.5, 69, 3.0, 0.65),
    ]

    # 前奏：稀疏电钢琴琶音（让开头可听）
    for (b0, m, bt) in ((0, 53, 0.0), (0, 60, 1.0), (0, 64, 2.0), (0, 69, 3.0),
                        (1, 72, 0.0), (1, 69, 1.0), (1, 64, 2.0), (1, 60, 3.0),
                        (2, 50, 0.0), (2, 57, 1.0), (2, 60, 2.0), (2, 65, 3.0),
                        (3, 69, 0.0), (3, 65, 1.0), (3, 60, 2.0), (3, 57, 3.0)):
        mx.add(ep(f_of(m), 2.4, vel=0.6, decay=2.4, idx=2.0, tine=0.3),
               s.t(b0, bt), gain=0.8, pan=-0.1, send=0.55)

    ep_mel(4, phrase_a)
    ep_mel(8, phrase_a2)
    ep_mel(12, phrase_b)
    ep_mel(16, phrase_b2)
    ep_mel(20, phrase_bd, vel=0.78)
    ep_mel(26, phrase_out, vel=0.72)

    # B 段弦乐长音
    for (b0, nb, m) in ((12, 2, 72), (14, 2, 69), (16, 2, 74), (18, 2, 76)):
        n = int((nb * bar + 0.8) * SR)
        x = saw_note(f_of(m), n, cutoff=3000, vib_rate=5.0, vib_cents=10)
        env = np.ones(n)
        a = int(0.5 * SR)
        env[:a] = np.linspace(0, 1, a) ** 1.4
        r = int(0.8 * SR)
        env[-r:] = np.linspace(1, 0, r) ** 1.5
        mx.add(x * env, s.t(b0), gain=0.2, pan=-0.2, send=0.7)

    # 鼓组
    for b in range(4, 20):
        tb = s.t(b)
        in_b = b >= 12
        if not in_b:
            mx.add(kick(0.72), tb + 0 * beat, gain=0.75)
            mx.add(kick(0.5), tb + 2.5 * beat, gain=0.7)
            mx.add(rim(0.55), tb + 1 * beat, gain=0.55, pan=0.2, send=0.3)
            mx.add(rim(0.55), tb + 3 * beat, gain=0.55, pan=0.2, send=0.3)
            for i in range(8):
                mx.add(shaker(0.4 if i % 2 == 0 else 0.28), tb + i * 0.5 * beat, gain=1.0, pan=0.3, send=0.2)
        else:
            mx.add(kick(0.85), tb + 0 * beat, gain=0.8)
            mx.add(kick(0.55), tb + 1.5 * beat, gain=0.7)
            mx.add(kick(0.7), tb + 2.5 * beat, gain=0.75)
            mx.add(snare(0.6), tb + 1 * beat, gain=0.55, pan=0.05, send=0.25)
            mx.add(snare(0.6), tb + 3 * beat, gain=0.55, pan=0.05, send=0.25)
            for i in range(16):
                v = 0.30 if i % 4 == 0 else (0.20 if i % 2 == 0 else 0.14)
                mx.add(shaker(v), tb + i * 0.25 * beat, gain=0.92, pan=0.3, send=0.2)
            mx.add(hat(0.34, dur=0.14, decay=0.055), tb + 2.5 * beat, gain=0.92, pan=-0.25, send=0.25)

    # 钟琴点缀
    for i, (bar0, bt, m, v) in enumerate((
            (12, 0, 81, 0.35), (14, 0, 84, 0.30), (16, 0, 81, 0.30), (18, 0, 79, 0.32),
            (20, 0, 84, 0.28), (24, 0, 74, 0.30), (25, 0, 76, 0.28), (26, 0, 84, 0.30), (27, 1.5, 81, 0.22))):
        mx.add(glock(f_of(m), 3.0, vel=v), s.t(bar0, bt), gain=0.5,
               pan=0.25 if i % 2 == 0 else -0.25, send=0.8)

    render(mx, make_ir(), wet=0.32, fade_in=1.0, fade_out=5.5,
           target_lufs=-16.0, name="track1")


# --------------------------------------------------------------------------
# Track 2 ·《雨夜电车》 — A 小调，96 BPM，30 小节 + 尾音
# --------------------------------------------------------------------------
T2_CHORDS = {
    "Am9": dict(ep=[57, 64, 67, 71], pad=[45, 52, 55, 60, 64],
                arp=[57, 60, 64, 67, 71, 67, 64, 60], bass=33),
    "Fmaj7": dict(ep=[53, 57, 60, 64], pad=[41, 48, 52, 57, 60],
                  arp=[53, 57, 60, 64, 69, 64, 60, 57], bass=29),
    "Cmaj7": dict(ep=[52, 55, 59, 64], pad=[48, 55, 59, 64, 67],
                  arp=[52, 55, 59, 64, 67, 64, 59, 55], bass=36),
    "G6": dict(ep=[55, 59, 62, 64], pad=[43, 50, 55, 59, 64],
               arp=[55, 59, 62, 64, 67, 64, 62, 59], bass=31),
}


def build_track2():
    np.random.seed(202)
    s = Song(96.0, 30, tail=2.5)
    mx = s.mx
    bar, beat = s.bar, s.beat
    plan = [
        (0, 2, "Am9"), (2, 2, "Fmaj7"),
        (4, 2, "Am9"), (6, 2, "Fmaj7"), (8, 2, "Cmaj7"), (10, 2, "G6"),
        (12, 2, "Am9"), (14, 2, "Fmaj7"), (16, 2, "Cmaj7"), (18, 2, "G6"),
        (20, 2, "Am9"), (22, 2, "Fmaj7"), (24, 2, "Cmaj7"),
        (26, 2, "Am9"), (28, 2, "Fmaj7"),
    ]

    # 雨声
    rain = rain_bed(s.dur, seed=21)
    tt = np.arange(int(s.dur * SR)) / SR
    rg = np.interp(tt, [0, 8, 10, 28, 30, 48, 50, 64, 66, 74, 77.5],
                   [0.55, 0.5, 0.3, 0.26, 0.24, 0.2, 0.5, 0.5, 0.3, 0.26, 0.0])
    mx.add_stereo(rain * rg, 0.0, 0.46, send=0.1)
    mx.add_stereo(air_bed(s.dur, seed=42), 0.0, 0.10, send=0.0)

    # 电车驶过的低频隆隆声（两段）
    rng = np.random.default_rng(77)
    rum = fft_filter(rng.standard_normal(int(s.dur * SR)), hp=45, lp=230, slope=2.0)
    rum /= np.max(np.abs(rum)) + 1e-12
    tt2 = np.arange(len(rum)) / SR
    rum_env = (np.exp(-((tt2 - 23.0) / 3.2) ** 2) * 0.8
               + np.exp(-((tt2 - 55.0) / 3.0) ** 2) * 0.7)
    mx.add_stereo(np.stack([rum, rum * 0.85]) * rum_env, 0.0, 0.16, send=0.05)

    for (b0, nb, name) in plan:
        ch = T2_CHORDS[name]
        t0 = s.t(b0)
        dur_s = nb * bar
        is_intro = b0 < 4
        pgain = 0.95 if is_intro else (1.0 if 20 <= b0 < 26 else 0.85)
        for m in ch["pad"]:
            st = pad_stereo(f_of(m), dur_s,
                            cutoff=1500 if 20 <= b0 < 26 else 1250,
                            attack=1.0 if is_intro else 0.6, release=1.6)
            mx.add_stereo(st, t0, pgain * 0.95, send=0.5)
        if not is_intro:
            for b in range(nb):
                tb = s.t(b0 + b)
                for bt, v, dd in ((0.0, 0.7, 2.2), (2.5, 0.42, 1.4)):
                    for i, m in enumerate(ch["ep"]):
                        mx.add(ep(f_of(m), dd, vel=v, decay=2.2, idx=1.6, tine=0.18),
                               tb + bt * beat + i * 0.012, gain=0.72,
                               pan=-0.2 + i * 0.12, send=0.45)
        # 拨弦琶音
        for b in range(nb):
            tb = s.t(b0 + b)
            for step in range(16):
                if is_intro and (b0 + b) < 1:
                    continue
                idx = step % 8
                m = ch["arp"][idx]
                v = 0.50 if step % 4 == 0 else (0.36 if step % 2 == 0 else 0.26)
                if is_intro:
                    v *= 0.7
                mx.add(pluck(f_of(m), 0.36, vel=v, bright=1.2, decay=0.2),
                       tb + step * 0.25 * beat, gain=0.68,
                       pan=0.35 * (1 if idx % 2 == 0 else -1), send=0.5)
                if step % 4 == 0:
                    mx.add(pluck(f_of(m + 12), 0.3, vel=v * 0.6, bright=1.5, decay=0.14),
                           tb + step * 0.25 * beat, gain=0.45,
                           pan=-0.35 * (1 if idx % 2 == 0 else -1), send=0.55)
        if b0 >= 4:
            for b in range(nb):
                tb = s.t(b0 + b)
                if 20 <= b0 < 26:
                    mx.add(bass(f_of(ch["bass"]), 3.4 * beat, vel=0.75, pluck=1.1),
                           tb, gain=0.66, send=0.1)
                else:
                    for bt, v, off in ((0.0, 1.0, 0), (0.5, 0.7, 0), (1.5, 0.85, 0),
                                       (2.0, 0.9, 7), (2.5, 0.7, 0), (3.5, 0.8, 0)):
                        mx.add(bass(f_of(ch["bass"] + off), 0.42 * beat, vel=v, pluck=0.4),
                               tb + bt * beat, gain=0.66, send=0.05)

    # 主旋律（锯齿合成器 + 附点八分延迟）
    def lead_mel(bar0, phrase, gain=0.2):
        for (b, bt, m, dur_beats, v) in phrase:
            d = dur_beats * beat
            t0 = s.t(bar0 + b, bt)
            mx.add(lead(f_of(m), d, vel=v), t0, gain=gain, pan=0.05, send=0.6)
            mx.add(lead(f_of(m + 12), d * 0.9, vel=v * 0.75), t0, gain=gain * 0.3, pan=-0.15, send=0.65)
            mx.add(lead(f_of(m), d, vel=v), t0 + 0.75 * beat, gain=gain * 0.32, pan=-0.35, send=0.7)
            mx.add(lead(f_of(m), d, vel=v), t0 + 1.5 * beat, gain=gain * 0.14, pan=0.4, send=0.7)

    lead_a = [
        (0, 0.0, 76, 1.5, 0.9), (0, 1.5, 74, 0.5, 0.8), (0, 2.0, 72, 1.0, 0.85), (0, 3.0, 69, 1.0, 0.8),
        (1, 0.0, 72, 1.0, 0.85), (1, 1.0, 74, 1.0, 0.85), (1, 2.0, 76, 2.0, 0.9),
        (2, 0.0, 79, 1.5, 0.95), (2, 1.5, 76, 0.5, 0.85), (2, 2.0, 74, 1.0, 0.85), (2, 3.0, 72, 1.0, 0.85),
        (3, 0.0, 69, 1.0, 0.85), (3, 1.0, 72, 1.0, 0.85), (3, 2.0, 74, 2.0, 0.9),
    ]
    lead_b = [
        (0, 0.0, 76, 1.0, 0.9), (0, 1.0, 79, 1.0, 0.9), (0, 2.0, 81, 1.5, 0.95), (0, 3.5, 79, 0.5, 0.85),
        (1, 0.0, 76, 1.0, 0.85), (1, 1.0, 74, 1.0, 0.85), (1, 2.0, 72, 2.0, 0.9),
        (2, 0.0, 74, 1.0, 0.85), (2, 1.0, 76, 1.0, 0.85), (2, 2.0, 72, 1.0, 0.85), (2, 3.0, 69, 1.0, 0.8),
        (3, 0.0, 69, 2.0, 0.85), (3, 2.0, 72, 1.0, 0.8), (3, 3.0, 74, 1.0, 0.85),
    ]
    lead_d = [
        (0, 0.0, 76, 1.0, 0.85), (0, 1.0, 74, 1.0, 0.85), (0, 2.0, 72, 2.0, 0.9),
        (1, 0.0, 69, 1.5, 0.85), (1, 1.5, 72, 0.5, 0.8), (1, 2.0, 74, 2.0, 0.85),
        (2, 0.0, 72, 1.0, 0.8), (2, 1.0, 69, 1.0, 0.8), (2, 2.0, 67, 2.0, 0.8),
    ]
    lead_mel(12, lead_a)
    lead_mel(16, lead_b)
    lead_mel(26, lead_d, gain=0.18)

    # 间奏电钢琴旋律
    ep_bd = [
        (0, 0.0, 76, 2.0, 0.8), (0, 2.0, 74, 1.0, 0.75), (0, 3.0, 72, 1.0, 0.75),
        (1, 0.0, 69, 2.0, 0.8), (1, 2.0, 72, 2.0, 0.75),
        (2, 0.0, 67, 2.0, 0.75), (2, 2.0, 72, 1.0, 0.75), (2, 3.0, 76, 1.0, 0.8),
        (3, 0.0, 74, 2.0, 0.8), (3, 2.0, 72, 2.0, 0.75),
        (4, 0.0, 76, 1.5, 0.8), (4, 1.5, 74, 0.5, 0.7), (4, 2.0, 72, 1.0, 0.75), (4, 3.0, 69, 1.0, 0.75),
        (5, 0.0, 67, 1.0, 0.75), (5, 1.0, 69, 1.0, 0.75), (5, 2.0, 72, 2.0, 0.8),
    ]
    for (b, bt, m, dur_beats, v) in ep_bd:
        mx.add(ep(f_of(m), dur_beats * beat + 0.7, vel=v, decay=2.6, idx=1.9, tine=0.3),
               s.t(20 + b, bt), gain=0.85, pan=0.08, send=0.55)

    # 鼓组
    for b in range(4, 30):
        if 20 <= b < 26:
            continue
        tb = s.t(b)
        in_b = 12 <= b < 20
        mx.add(kick(0.8), tb, gain=0.78)
        mx.add(kick(0.6), tb + 1 * beat, gain=0.72)
        mx.add(kick(0.75), tb + 2 * beat, gain=0.76)
        mx.add(kick(0.6), tb + 3 * beat, gain=0.72)
        mx.add(snare(0.6, dur=0.22, tone=190, decay=0.1), tb + 1 * beat, gain=0.56, pan=0.05, send=0.3)
        mx.add(snare(0.6, dur=0.22, tone=190, decay=0.1), tb + 3 * beat, gain=0.56, pan=0.05, send=0.3)
        for i in range(8):
            v = 0.3 if i % 2 == 0 else 0.22
            mx.add(hat(v), tb + i * 0.5 * beat, gain=0.95, pan=-0.2, send=0.2)
        if in_b:
            for i in range(16):
                if i % 2 == 1:
                    mx.add(hat(0.14, dur=0.05, decay=0.012), tb + i * 0.25 * beat,
                           gain=0.75, pan=-0.2, send=0.2)
            mx.add(hat(0.3, dur=0.14, decay=0.06), tb + 3.5 * beat, gain=0.75, pan=-0.25, send=0.25)
        for i in range(16):
            v = 0.16 if i % 4 == 0 else 0.1
            mx.add(shaker(v), tb + i * 0.25 * beat, gain=0.78, pan=0.3, send=0.2)

    render(mx, make_ir(seed=9), wet=0.28, fade_in=0.8, fade_out=5.0,
           target_lufs=-16.0, name="track2")


# --------------------------------------------------------------------------
# Track 3 ·《雾谷晨光》 — 降 E 大调，72 BPM，24 小节 + 尾音
# --------------------------------------------------------------------------
T3_CHORDS = {
    "Ebmaj7": dict(ep=[51, 55, 58, 62], pad=[51, 55, 58, 62, 67],
                   arp=[51, 55, 58, 62, 67, 62, 58, 55], bass=39, str=[70, 74]),
    "Cm7": dict(ep=[48, 51, 55, 58], pad=[48, 51, 55, 58, 63],
                arp=[48, 51, 55, 58, 63, 58, 55, 51], bass=36, str=[67, 70]),
    "Abmaj7": dict(ep=[44, 48, 51, 55], pad=[44, 48, 51, 55, 60],
                   arp=[44, 48, 51, 55, 60, 55, 51, 48], bass=32, str=[72, 75]),
    "Bb69": dict(ep=[46, 50, 53, 55, 60], pad=[46, 50, 53, 55, 60],
                 arp=[46, 50, 53, 55, 60, 55, 53, 50], bass=34, str=[65, 74]),
}


def build_track3():
    np.random.seed(303)
    s = Song(72.0, 24, tail=2.5)
    mx = s.mx
    bar, beat = s.bar, s.beat
    plan = []
    cyc = ["Ebmaj7", "Cm7", "Abmaj7", "Bb69"]
    for c in range(3):
        for i, name in enumerate(cyc):
            plan.append((c * 8 + i * 2, 2, name))

    # 风与薄雾
    wind = wind_bed(s.dur, seed=31)
    tt = np.arange(int(s.dur * SR)) / SR
    wg = np.interp(tt, [0, 6, 70, 80, 82.5], [0.25, 0.5, 0.5, 0.3, 0.0])
    mx.add_stereo(wind * wg, 0.0, 0.22, send=0.15)
    mx.add_stereo(air_bed(s.dur, seed=43), 0.0, 0.17, send=0.0)

    for (b0, nb, name) in plan:
        ch = T3_CHORDS[name]
        t0 = s.t(b0)
        dur_s = nb * bar
        for m in ch["pad"]:
            st = pad_stereo(f_of(m), dur_s, cutoff=1700, attack=1.6, release=2.2)
            mx.add_stereo(st, t0, 0.86, send=0.55)
        for b in range(nb):
            tb = s.t(b0 + b)
            for step in range(8):
                if b0 < 2 and step in (3, 7):
                    continue
                m = ch["arp"][step]
                v = 0.34 if step == 0 else (0.28 if step % 2 == 0 else 0.22)
                mx.add(piano(f_of(m), 1.9, vel=v), tb + step * 0.5 * beat,
                       gain=0.85, pan=-0.12, send=0.6)
                if step in (0, 4):
                    mx.add(piano(f_of(m + 12), 1.4, vel=v * 0.5, bright=1.2),
                           tb + step * 0.5 * beat, gain=0.55, pan=0.18, send=0.6)
        if b0 >= 4:
            mx.add(cello(f_of(ch["bass"]), dur_s, vel=0.9), t0, gain=0.8, send=0.35)
        if b0 >= 8:
            for j, m in enumerate(ch["str"]):
                n = int((dur_s + 1.2) * SR)
                x = saw_note(f_of(m), n, cutoff=2400, vib_rate=5.0, vib_cents=9)
                xh = saw_note(f_of(m + 12), n, cutoff=3400, vib_rate=5.0, vib_cents=9)
                env = np.ones(n)
                a = int(0.9 * SR)
                env[:a] = np.linspace(0, 1, a) ** 1.4
                r = int(1.4 * SR)
                env[-r:] = np.linspace(1, 0, r) ** 1.5
                mx.add(x * env, t0 + j * 0.01, gain=0.115 if b0 < 16 else 0.14,
                       pan=-0.25 + j * 0.4, send=0.7)
                mx.add(xh * env, t0 + j * 0.01 + 0.015, gain=0.05,
                       pan=0.3 - j * 0.4, send=0.75)

    def piano_mel(bar0, phrase, gain=0.95):
        for (b, bt, m, dur_beats, v) in phrase:
            d = dur_beats * beat + 1.6
            mx.add(piano(f_of(m), d, vel=v), s.t(bar0 + b, bt), gain=gain,
                   pan=-0.08, send=0.62)
            mx.add(piano(f_of(m + 12), d * 0.8, vel=v * 0.55, bright=1.3),
                   s.t(bar0 + b, bt), gain=gain * 0.42, pan=0.14, send=0.65)

    phrase1 = [
        (0, 0.0, 70, 1.5, 0.75), (0, 1.5, 67, 0.5, 0.65), (0, 2.0, 63, 2.0, 0.7),
        (1, 0.0, 65, 1.0, 0.68), (1, 1.0, 67, 1.0, 0.7), (1, 2.0, 70, 2.0, 0.75),
        (2, 0.0, 72, 1.5, 0.78), (2, 1.5, 70, 0.5, 0.68), (2, 2.0, 67, 2.0, 0.72),
        (3, 0.0, 65, 1.0, 0.68), (3, 1.0, 63, 1.0, 0.68), (3, 2.0, 62, 2.0, 0.72),
    ]
    phrase2 = [
        (0, 0.0, 67, 1.0, 0.72), (0, 1.0, 70, 1.0, 0.75), (0, 2.0, 72, 1.0, 0.78), (0, 3.0, 75, 1.0, 0.8),
        (1, 0.0, 74, 1.5, 0.8), (1, 1.5, 72, 0.5, 0.7), (1, 2.0, 70, 2.0, 0.75),
        (2, 0.0, 68, 1.0, 0.72), (2, 1.0, 67, 1.0, 0.72), (2, 2.0, 65, 1.0, 0.7), (2, 3.0, 63, 1.0, 0.68),
        (3, 0.0, 65, 1.0, 0.7), (3, 1.0, 67, 1.0, 0.72), (3, 2.0, 70, 2.0, 0.78),
    ]
    phrase3 = [
        (0, 0.0, 75, 1.5, 0.82), (0, 1.5, 74, 0.5, 0.72), (0, 2.0, 72, 2.0, 0.78),
        (1, 0.0, 70, 1.0, 0.75), (1, 1.0, 72, 1.0, 0.75), (1, 2.0, 67, 2.0, 0.72),
        (2, 0.0, 68, 1.0, 0.72), (2, 1.0, 70, 1.0, 0.75), (2, 2.0, 72, 1.0, 0.78), (2, 3.0, 75, 1.0, 0.82),
        (3, 0.0, 74, 2.0, 0.8), (3, 2.0, 70, 2.0, 0.75),
    ]
    phrase4 = [
        (0, 0.0, 67, 1.0, 0.75), (0, 1.0, 70, 1.0, 0.78), (0, 2.0, 75, 2.0, 0.85),
        (1, 0.0, 74, 1.0, 0.8), (1, 1.0, 72, 1.0, 0.78), (1, 2.0, 70, 2.0, 0.78),
        (2, 0.0, 72, 1.0, 0.78), (2, 1.0, 75, 1.0, 0.82), (2, 2.0, 79, 1.0, 0.85), (2, 3.0, 77, 1.0, 0.82),
        (3, 0.0, 75, 2.0, 0.85), (3, 2.0, 70, 2.0, 0.78),
    ]
    phrase5 = [
        (0, 0.0, 70, 1.5, 0.75), (0, 1.5, 67, 0.5, 0.65), (0, 2.0, 63, 2.0, 0.7),
        (1, 0.0, 65, 1.0, 0.68), (1, 1.0, 67, 1.0, 0.7), (1, 2.0, 70, 2.0, 0.75),
        (2, 0.0, 72, 1.5, 0.78), (2, 1.5, 70, 0.5, 0.68), (2, 2.0, 67, 2.0, 0.72),
        (3, 0.0, 65, 1.0, 0.68), (3, 1.0, 63, 1.0, 0.68), (3, 2.0, 63, 2.0, 0.7),
    ]
    piano_mel(4, phrase1)
    piano_mel(8, phrase2)
    piano_mel(12, phrase3)
    piano_mel(16, phrase4)
    piano_mel(20, phrase5)

    # 钟琴
    bells = [
        (1, 2.0, 79, 0.30), (2, 3.0, 82, 0.28), (3, 1.0, 86, 0.26),
        (4, 2.5, 79, 0.28), (5, 3.0, 87, 0.26), (6, 2.0, 84, 0.28), (7, 1.0, 82, 0.26),
        (8, 2.0, 79, 0.30), (9, 3.0, 86, 0.28), (10, 2.0, 87, 0.26), (11, 1.0, 82, 0.28),
        (12, 2.0, 84, 0.30), (13, 3.0, 79, 0.26), (14, 2.0, 86, 0.28), (15, 1.0, 82, 0.26),
        (16, 2.0, 79, 0.30), (17, 3.0, 86, 0.28), (18, 2.0, 84, 0.26), (19, 1.0, 82, 0.28),
        (20, 2.0, 79, 0.26), (21, 3.0, 86, 0.24), (22, 2.0, 82, 0.22), (23, 1.0, 79, 0.20),
    ]
    for i, (b, bt, m, v) in enumerate(bells):
        mx.add(glock(f_of(m), 3.2, vel=v), s.t(b, bt), gain=0.6,
               pan=0.3 if i % 2 else -0.3, send=0.85)

    # 鸟鸣
    for i, tsec in enumerate((5.2, 16.8, 30.4, 44.2, 57.6, 69.0, 77.5)):
        ch = bird_chirp(seed=400 + i)
        mx.add(ch, tsec, gain=0.055, pan=-0.4 + 0.13 * i, send=0.8)

    render(mx, make_ir(seconds=2.8, t60=2.6, seed=13), wet=0.36, fade_in=1.2, fade_out=6.0,
           target_lufs=-16.0, name="track3")


def main():
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    if which in ("1", "all"):
        build_track1()
    if which in ("2", "all"):
        build_track2()
    if which in ("3", "all"):
        build_track3()


if __name__ == "__main__":
    main()
