"""ママチャリ（シークレットの乗り物）の効果音。外部の素材は使わず、ここで合成する。

    python tools/audio/make_bike_sfx.py

書き出すもの（assets/audio/sfx/game/、48 kHz ステレオ、Ogg Vorbis q7、ピーク -3 dBFS）：
  bike_bell.ogg   自転車のベル「チリンチリン」。親指でレバーを2回弾く（2回目は 0.21 秒後。
                  scripts/world/mamachari/mamachari_ride.gd の BELL_SECOND と合わせてある）
  bike_skid.ogg   切り返しすぎてタイヤが横へ滑る音と、倒れた車体が地面に当たる「ガシャン」（0.24 秒後。FALL_IMPACT_TIME）
"""
from pathlib import Path
import json
import subprocess
import tempfile
import wave

import numpy as np

SR = 48000
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/audio/sfx/game"
RNG = np.random.default_rng(20261115)

BELL_SECOND = 0.21
FALL_IMPACT_TIME = 0.24


def times(n):
    return np.arange(n) / SR


def noise(n, low, high):
    hz = np.fft.rfftfreq(n, 1 / SR)
    spec = np.fft.rfft(RNG.standard_normal(n))
    spec *= np.minimum(1, hz / max(low, 1)) ** 4 / (1 + (hz / high) ** 6)
    y = np.fft.irfft(spec, n)
    return y / max(1e-9, np.sqrt(np.mean(y * y)))


def env(t, attack, decay):
    return np.minimum(1, t / max(attack, 1e-6)) * np.exp(-np.maximum(0, t - attack) / decay)


def stereo(mono, width=0.0, delay_ms=0.0):
    """左右に少しだけ時間差をつけて広げる。"""
    d = int(delay_ms * SR / 1000)
    left = mono
    right = np.concatenate([np.zeros(d), mono[:len(mono) - d]]) if d > 0 else mono
    return np.stack([left * (1 - width) + right * width, right * (1 - width) + left * width], axis=1)


def write(name, y, peak=-3.0, fade_out=0.02):
    y = y - np.mean(y, axis=0)
    k = int(0.001 * SR)
    y[:k] *= np.linspace(0, 1, k)[:, None]
    k = int(fade_out * SR)
    y[-k:] *= np.linspace(1, 0, k)[:, None]
    y *= 10 ** (peak / 20) / np.max(np.abs(y))
    OUT.mkdir(parents=True, exist_ok=True)
    destination = OUT / name
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "source.wav"
        with wave.open(str(wav), "wb") as f:
            f.setparams((2, 2, SR, 0, "NONE", "not compressed"))
            f.writeframes((y * 32767).astype("<i2").tobytes())
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "7", str(destination)], check=True)
    rms = float(20 * np.log10(np.sqrt(np.mean(y * y))))
    return {"path": str(destination.relative_to(ROOT)).replace("\\", "/"), "seconds": round(len(y) / SR, 3),
            "peak_dbfs": peak, "rms_dbfs": round(rms, 2)}


def strike(seconds, gain, brightness):
    """鉄のふた（おわん形）を1回たたいた音。

    おわん形の鐘の響きは倍音がそろわない（基音の 2.7 倍・5.2 倍・8.4 倍あたり）。同じ形の響きが
    わずかにずれた高さで2つずつ鳴るので、うなり（チリンの「リン」）が出る。高い響きほど早く消える。
    """
    n = int(seconds * SR)
    t = times(n)
    base = 2380.0
    # (基音に対する高さ, 大きさ, 消える速さ[秒], うなりの幅[Hz])
    partials = ((1.0, 1.0, 0.62, 9.0), (2.71, 0.62, 0.36, 13.0), (5.18, 0.34, 0.20, 21.0),
                (8.43, 0.16 * brightness, 0.11, 0.0), (1.52, 0.10, 0.25, 6.0))
    y = np.zeros(n)
    for ratio, level, decay, beat in partials:
        hz = base * ratio
        if hz > SR * 0.45:
            continue
        phase = RNG.uniform(0, 2 * np.pi)
        tone = np.sin(2 * np.pi * (hz - beat / 2) * t + phase) + 0.8 * np.sin(2 * np.pi * (hz + beat / 2) * t)
        y += level * tone * env(t, 0.0006, decay)
    # たたいた瞬間の「チ」：とても短い高い雑音
    y += 0.9 * brightness * noise(n, 3500, 12000) * env(t, 0.0003, 0.0035)
    return gain * y


def bell():
    seconds = 1.25
    n = int(seconds * SR)
    y = np.zeros(n)
    for at, gain, brightness in ((0.0, 1.0, 1.0), (BELL_SECOND, 0.86, 0.8)):
        s = strike(seconds - at, gain, brightness)
        start = int(at * SR)
        y[start:start + len(s)] += s[:n - start]
    # レバーのばねが戻る小さな「カチ」
    t = times(n)
    for at in (0.075, BELL_SECOND + 0.075):
        click = noise(n, 900, 3200) * env(np.maximum(t - at, 0), 0.0005, 0.004) * (t >= at)
        y += 0.10 * click
    return stereo(y, width=0.18, delay_ms=0.35)


def skid():
    seconds = 0.95
    n = int(seconds * SR)
    t = times(n)
    # タイヤが床をこする音：中くらいの高さの雑音。滑りはじめで強く、倒れるまでに弱まる。
    scrub_env = env(t, 0.02, 0.16) * (1 - np.clip((t - 0.34) / 0.2, 0, 1))
    scrub = noise(n, 500, 2600) * scrub_env
    # ゴムの鳴き：高さが下がっていく、少しざらついた音
    pitch = 1150 - 520 * np.clip(t / 0.3, 0, 1)
    wobble = 1 + 0.03 * noise(n, 20, 90)
    squeal = np.sin(2 * np.pi * np.cumsum(pitch * wobble) / SR)
    squeal *= env(t, 0.03, 0.12) * (1 - np.clip((t - 0.26) / 0.1, 0, 1)) * (0.6 + 0.4 * np.abs(noise(n, 30, 140)))
    y = 0.85 * scrub + 0.35 * squeal
    # 車体が地面に当たる：低い「ドッ」と、かご・泥よけ・ベルの金物が鳴る「ガシャ」
    at = FALL_IMPACT_TIME
    late = np.maximum(t - at, 0)
    on = (t >= at)
    y += 1.1 * noise(n, 60, 320) * env(late, 0.002, 0.05) * on
    y += 0.7 * noise(n, 1800, 7500) * env(late, 0.001, 0.035) * on
    for hz, level, decay, delay in ((640, 0.5, 0.09, 0.0), (1130, 0.4, 0.07, 0.012), (1790, 0.32, 0.06, 0.03),
                                    (2380, 0.22, 0.22, 0.02), (930, 0.3, 0.05, 0.075), (1480, 0.25, 0.05, 0.11)):
        later = np.maximum(t - at - delay, 0)
        y += level * np.sin(2 * np.pi * hz * later + RNG.uniform(0, 6.28)) * env(later, 0.0008, decay) * (t >= at + delay)
    return stereo(y, width=0.22, delay_ms=0.5)


def main():
    report = [write("bike_bell.ogg", bell(), fade_out=0.12), write("bike_skid.ogg", skid(), fade_out=0.06)]
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
