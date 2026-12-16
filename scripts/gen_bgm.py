#!/usr/bin/env python3
"""合成 BGM（标题曲 / 战斗曲）。纯 numpy，无外部素材、无授权问题，结果可复现（固定随机种子）。

    python3 scripts/gen_bgm.py            # 输出到 assets/audio/bgm_title.wav、bgm_battle.wav

做法：
  - 每个音符渲染成一小段波形，用「环绕叠加」放进整曲缓冲：超出末尾的尾音绕回开头，
    所以循环点没有断口，引擎里直接循环播放即可。
  - 混响用循环卷积（FFT），同样首尾相接。
  - 22.05 kHz / 16 位 / 单声道：两首加起来约 2 MB。
音乐设计：
  - 标题曲：A 小调，72 BPM，8 小节。厚实慢起的垫音 + 低音根音 + 铃音琶音 + 稀疏旋律，神秘而安静。
  - 战斗曲：D 小调，96 BPM，8 小节。低音脉冲 + 轻鼓点（底鼓 / 军鼓 / 踩镲）+ 弦乐垫音 + 短促的小调动机，
    有推进感但不吵（混音留足余量，游戏里再压低音量）。
"""
import os
import sys
import wave

import numpy as np

SR = 22050
OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio")


def midi_hz(n: float) -> float:
    return 440.0 * 2.0 ** ((n - 69.0) / 12.0)


class Loop:
    """固定长度的循环缓冲，写入时自动环绕。"""

    def __init__(self, seconds: float):
        self.n = int(round(seconds * SR))
        self.buf = np.zeros(self.n, dtype=np.float64)

    def add(self, start_s: float, sig: np.ndarray, gain: float = 1.0) -> None:
        start = int(round(start_s * SR)) % self.n
        sig = sig * gain
        i = 0
        while i < len(sig):
            take = min(len(sig) - i, self.n - start)
            self.buf[start:start + take] += sig[i:i + take]
            i += take
            start = 0


def env_adsr(n: int, a: float, d: float, s: float, r: float) -> np.ndarray:
    """a/d/r 为秒；s 为持续电平。总长 n 个采样，释放在末尾。"""
    t = np.arange(n) / SR
    dur = n / SR
    e = np.where(t < a, t / max(a, 1e-6), 1.0)
    e = np.where((t >= a) & (t < a + d), 1.0 - (1.0 - s) * (t - a) / max(d, 1e-6), e)
    e = np.where(t >= a + d, s, e)
    rel = np.clip((dur - t) / max(r, 1e-6), 0.0, 1.0)
    return e * rel


def pad_note(freq: float, dur: float, rng: np.random.Generator, bright: float = 0.5) -> np.ndarray:
    """垫音：几个略微失谐的锯齿（加法合成的前 8 个谐波，随亮度衰减），慢起慢收。"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for detune in (-0.07, 0.0, 0.07):          # 失谐 ±7 音分左右 → 合唱感
        f = freq * (1.0 + detune * 0.01)
        ph = rng.uniform(0, 2 * np.pi)
        for h in range(1, 9):
            out += np.sin(2 * np.pi * f * h * t + ph * h) * (bright ** (h - 1)) / h
    # 缓慢的颤音让垫音「呼吸」
    out *= 1.0 + 0.06 * np.sin(2 * np.pi * 0.35 * t + rng.uniform(0, 6.28))
    return out * env_adsr(n, 0.9, 0.5, 0.8, 1.2) * 0.12


def bell(freq: float, dur: float) -> np.ndarray:
    """铃音：简单 FM（2:1 比），快衰减。"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    mod = np.sin(2 * np.pi * freq * 2.0 * t) * 1.6 * np.exp(-4.0 * t)
    return np.sin(2 * np.pi * freq * t + mod) * np.exp(-3.2 * t) * 0.5


def pluck(freq: float, dur: float) -> np.ndarray:
    """拨弦：三角波 + 低通式衰减（高次谐波先消失）。"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for h in range(1, 7):
        out += np.sin(2 * np.pi * freq * h * t) / (h * h) * np.exp(-(2.5 + 2.2 * h) * t)
    return out * 0.9


def bass_note(freq: float, dur: float, punch: float = 0.0) -> np.ndarray:
    n = int(dur * SR)
    t = np.arange(n) / SR
    out = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 2 * t) * np.exp(-3 * t)
    e = env_adsr(n, 0.012, 0.15, 0.7, min(0.12, dur * 0.4))
    if punch:
        out += punch * np.sin(2 * np.pi * freq * 3 * t) * np.exp(-12 * t)
    return out * e * 0.5


def kick() -> np.ndarray:
    n = int(0.28 * SR)
    t = np.arange(n) / SR
    f = 45.0 + 95.0 * np.exp(-28.0 * t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-9.0 * t) * 0.9


def snare(rng: np.random.Generator) -> np.ndarray:
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    noise = rng.uniform(-1, 1, n) * np.exp(-18.0 * t)
    tone = np.sin(2 * np.pi * 190 * t) * np.exp(-22.0 * t)
    return (noise * 0.55 + tone * 0.5) * 0.55


def hat(rng: np.random.Generator, open_: bool = False) -> np.ndarray:
    n = int((0.16 if open_ else 0.05) * SR)
    t = np.arange(n) / SR
    noise = rng.uniform(-1, 1, n)
    noise = np.diff(noise, prepend=0.0)               # 一阶高通：去掉低频，留「嘶」声
    return noise * np.exp(-(14.0 if open_ else 55.0) * t) * 0.22


def reverb(buf: np.ndarray, seconds: float, wet: float, rng: np.random.Generator) -> np.ndarray:
    """循环卷积混响：指数衰减噪声当脉冲响应，FFT 实现，首尾相接。"""
    n = len(buf)
    ir_n = int(seconds * SR)
    t = np.arange(ir_n) / SR
    ir = rng.standard_normal(ir_n) * np.exp(-3.2 * t / seconds)
    ir = np.diff(ir, prepend=0.0) * 0.5 + ir * 0.5
    ir /= np.sqrt(np.sum(ir ** 2))
    irp = np.zeros(n)
    irp[:ir_n] = ir[:n]
    wet_sig = np.real(np.fft.ifft(np.fft.fft(buf) * np.fft.fft(irp)))
    return buf * (1.0 - wet) + wet_sig * wet


def lowpass(buf: np.ndarray, cutoff: float) -> np.ndarray:
    """循环一阶低通（频域实现，保证首尾连续）。"""
    spec = np.fft.rfft(buf)
    freqs = np.fft.rfftfreq(len(buf), 1.0 / SR)
    spec /= np.sqrt(1.0 + (freqs / cutoff) ** 4)
    return np.fft.irfft(spec, n=len(buf))


def finish(buf: np.ndarray, peak: float = 0.82) -> np.ndarray:
    buf = buf - np.mean(buf)                   # 去直流
    buf = np.tanh(buf * 1.1) / np.tanh(1.1)    # 软限幅，别硬削波
    buf = buf / np.max(np.abs(buf)) * peak
    return buf


def save_wav(path: str, buf: np.ndarray) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = (np.clip(buf, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ---------------------------------------------------------------- 标题曲

def title_track() -> np.ndarray:
    rng = np.random.default_rng(20261217)
    bpm = 72.0
    beat = 60.0 / bpm
    bar = beat * 4
    bars = 8
    loop = Loop(bar * bars)
    # A 小调：Am F C G | Am F Dm E(sus)。每项 = (低音根音, 和弦音)，MIDI 编号
    prog = [
        (45, [57, 60, 64]),   # Am
        (41, [57, 60, 65]),   # F
        (48, [55, 60, 64]),   # C
        (43, [55, 59, 62]),   # G
        (45, [57, 60, 64]),   # Am
        (41, [57, 60, 65]),   # F
        (38, [57, 62, 65]),   # Dm
        (40, [56, 59, 64]),   # E
    ]
    for i, (root, chord) in enumerate(prog):
        t0 = i * bar
        for note in chord:
            loop.add(t0, pad_note(midi_hz(note), bar + 1.4, rng, 0.55))
            loop.add(t0, pad_note(midi_hz(note - 12), bar + 1.4, rng, 0.4), 0.7)
        loop.add(t0, bass_note(midi_hz(root), bar * 0.95), 0.9)
        # 琶音：每拍两个八分音符，循环 上行-上行-下行；力度很轻
        arp = [chord[0] + 12, chord[1] + 12, chord[2] + 12, chord[1] + 12]
        for k in range(8):
            loop.add(t0 + k * beat / 2, bell(midi_hz(arp[k % 4]), 1.6), 0.10 + 0.03 * (k % 2 == 0))
    # 稀疏旋律（A 小调五声：A C D E G），每两小节一句，落在和弦音上
    melody = [(0, 0.0, 76), (0, 2.0, 79), (2, 0.0, 74), (2, 2.5, 72), (4, 0.0, 76), (4, 2.0, 81), (6, 0.0, 77), (6, 2.0, 76)]
    for bar_i, beats, note in melody:
        loop.add(bar_i * bar + beats * beat, bell(midi_hz(note), 2.4), 0.20)
    buf = loop.buf
    buf = reverb(buf, 2.4, 0.38, rng)
    buf = lowpass(buf, 6500.0)
    return finish(buf)


# ---------------------------------------------------------------- 战斗曲

def battle_track() -> np.ndarray:
    rng = np.random.default_rng(20261218)
    bpm = 96.0
    beat = 60.0 / bpm
    bar = beat * 4
    bars = 8
    loop = Loop(bar * bars)
    # D 小调：Dm Dm Bb C | Dm Dm Gm A
    prog = [
        (38, [57, 62, 65]),   # Dm
        (38, [57, 62, 65]),   # Dm
        (46, [58, 62, 65]),   # Bb
        (36, [55, 60, 64]),   # C
        (38, [57, 62, 65]),   # Dm
        (38, [57, 62, 65]),   # Dm
        (43, [58, 62, 67]),   # Gm
        (45, [57, 61, 64]),   # A（大三和弦：制造向主和弦回落的张力）
    ]
    for i, (root, chord) in enumerate(prog):
        t0 = i * bar
        for note in chord:
            loop.add(t0, pad_note(midi_hz(note), bar + 0.8, rng, 0.62), 0.9)
        # 低音脉冲：八分音符，第 1、3 拍重音，每小节第 4 拍后半加一个八度跳音
        for k in range(8):
            f = midi_hz(root + (12 if k == 7 else 0))
            vel = 1.0 if k % 4 == 0 else 0.62
            loop.add(t0 + k * beat / 2, bass_note(f, beat * 0.46, 0.25), vel)
        # 鼓：底鼓 1、3 拍（第 8 小节加一个切分），军鼓 2、4 拍，踩镲八分音符
        for k in range(8):
            tt = t0 + k * beat / 2
            if k in (0, 4):
                loop.add(tt, kick(), 0.85)
            if k in (2, 6):
                loop.add(tt, snare(rng), 0.6)
            loop.add(tt, hat(rng, open_=(k == 7)), 0.7 if k % 2 == 0 else 0.45)
        if i == 7:
            loop.add(t0 + 3.5 * beat, kick(), 0.6)
    # 动机（D 小调：D F G A C）：第 3-4、7-8 小节各一句，拨弦音色
    motif = [
        (2, 0.0, 74, 0.5), (2, 0.5, 77, 0.5), (2, 1.0, 81, 1.0), (2, 2.5, 79, 0.5), (2, 3.0, 77, 1.0),
        (3, 0.0, 76, 0.5), (3, 0.5, 79, 0.5), (3, 1.0, 84, 1.0), (3, 2.5, 83, 0.5), (3, 3.0, 79, 1.0),
        (6, 0.0, 81, 0.5), (6, 0.5, 79, 0.5), (6, 1.0, 77, 1.0), (6, 2.0, 74, 1.0), (6, 3.0, 77, 1.0),
        (7, 0.0, 85, 1.0), (7, 1.0, 81, 0.5), (7, 1.5, 76, 0.5), (7, 2.0, 73, 2.0),
    ]
    for bar_i, beats, note, ln in motif:
        loop.add(bar_i * bar + beats * beat, pluck(midi_hz(note), 0.9 + ln * beat), 0.30)
    buf = loop.buf
    buf = reverb(buf, 1.4, 0.22, rng)
    buf = lowpass(buf, 7500.0)
    return finish(buf)


def report(name: str, buf: np.ndarray) -> None:
    seam = abs(buf[0] - buf[-1])
    rms = float(np.sqrt(np.mean(buf ** 2)))
    print(f"{name}: {len(buf) / SR:.2f}s  peak={np.max(np.abs(buf)):.2f}  rms={rms:.3f}  "
          f"seam={seam:.4f}  (相邻采样平均差 {np.mean(np.abs(np.diff(buf))):.4f})")


def main() -> None:
    tracks = {"bgm_title.wav": title_track(), "bgm_battle.wav": battle_track()}
    for fname, buf in tracks.items():
        save_wav(os.path.join(OUT_DIR, fname), buf)
        report(fname, buf)


if __name__ == "__main__":
    sys.exit(main())
