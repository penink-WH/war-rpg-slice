#!/usr/bin/env python3
"""程序化音效產生器（本專案原創素材，CC0）。

重新生成 assets/audio/sfx/ 下的合成音效；已有檔不覆蓋，
避免手動調過的檔被無意間重寫。新增音效請在此加函式並補 CREDITS。
"""
import math
import os
import random
import struct
import wave

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                   "..", "assets", "audio", "sfx")


def write_wav(name, samples, amp=0.9):
    path = os.path.normpath(os.path.join(OUT, name))
    if os.path.exists(path):
        print("skip (exists):", name)
        return
    peak = max(1e-9, max(abs(min(samples)), abs(max(samples))))
    k = amp / peak
    data = bytearray()
    for s in samples:
        v = int(max(-1.0, min(1.0, s * k)) * 32767)
        data += struct.pack("<h", v)
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(bytes(data))
    print("wrote:", name, "%.2fs" % (len(samples) / SR))


def sword_hit():
    """劍命中金属撞擊：非諧和高頻泛音指數衰減＋起始短噪擊。"""
    random.seed(77)
    n_total = int(SR * 0.22)
    out = [0.0] * n_total
    for i, freq in enumerate((6200, 8731, 11219, 13777, 16901)):
        a = 0.5 / (i + 1)
        decay = math.exp(-i * 0.6)
        for n in range(n_total):
            t = n / SR
            out[n] += a * math.exp(-t * (90 + i * 70)) * decay \
                * math.sin(2 * math.pi * freq * t + 0.7 * i)
    nn = int(SR * 0.01)
    for n in range(nn):
        out[n] += (random.random() * 2 - 1) * (1 - n / nn) * 0.5
    write_wav("sword_hit.wav", out)


def boss_hit():
    """BOSS 受擊：沉悶重擊——低頻 thud＋一階低通噪聲。"""
    random.seed(78)
    n_total = int(SR * 0.3)
    out = [0.0] * n_total
    for n in range(n_total):
        t = n / SR
        out[n] += math.exp(-t * 14) * (
            math.sin(2 * math.pi * 62 * t) * 0.85
            + math.sin(2 * math.pi * 97 * t) * 0.3)
    y = 0.0
    for n in range(n_total):
        x = random.random() * 2 - 1
        y += (x - y) * 0.10
        out[n] += y * math.exp(-n / SR * 30) * 0.55
    write_wav("boss_hit.wav", out)


def whoosh(name: str, base_hz: float, dur: float, seed: int) -> None:
    """揮空風聲：帶通噪聲掃頻（上掃再下掃）＋快速淡入淡出包絡。"""
    random.seed(seed)
    n_total = int(SR * dur)
    out = [0.0] * n_total
    # 兩級帶通（一階低通減一階更低通 ≈ 帶通），中心頻沿高斯包絡掃過
    y1 = y2 = 0.0
    for n in range(n_total):
        t = n / SR
        p = t / dur
        # 中心頻：base → 3×base → base（掃過感）
        f = base_hz * (1.0 + 2.0 * math.sin(math.pi * p))
        k = min(1.0, 2 * math.pi * f / SR)
        k_lo = k * 0.35
        x = random.random() * 2 - 1
        y1 += (x - y1) * k
        y2 += (y1 - y2) * k_lo
        env = math.sin(math.pi * p) ** 2
        out[n] = (y1 - y2) * env * 2.2
    write_wav(name, out, amp=0.55)


def sword_whoosh() -> None:
    whoosh("sword_whoosh.wav", 700.0, 0.22, 101)


def spell_whoosh() -> None:
    whoosh("spell_whoosh.wav", 320.0, 0.35, 202)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    sword_hit()
    boss_hit()
    sword_whoosh()
    spell_whoosh()
