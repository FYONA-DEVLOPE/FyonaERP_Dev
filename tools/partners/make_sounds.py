"""FYONA Partners sounds, synthesised (owner 17-12-2026): no borrowed files.

  python make_sounds.py OUT_DIR

  payout   — admin app: a marketer asks for his money (not the money sound)
  p_notify — marketers: any notification (crystal two-tone)
  p_review — marketers: new operation waiting for review (soft hourglass)
  p_reject — marketers: refused (quiet descending minor)
  theme    — marketers: light ↔ dark (airy sweep + soft bell)
  lang     — marketers: language change (turning chimes, like a globe)
  contract — admin app: a marketer's agreement is ending soon — a calm
             reminder (soft page turn, two warm marimba notes, a quiet bell
             over a pad); low and short so it never startles (owner 17-12)

44.1 kHz mono 16-bit WAV, peak −3 dBFS, gentle fades (no clicks).
"""
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100
rng = np.random.default_rng(17122026)


def t_(sec):
    return np.arange(int(SR * sec)) / SR


def env(n, a=0.005, d=0.6, curve=4.0):
    t = np.arange(n) / SR
    att = np.clip(t / max(a, 1e-4), 0, 1)
    dec = np.exp(-curve * t / max(d, 1e-3))
    return att * dec


def bell(freq, dur, amp=1.0, decay=None, bright=1.0):
    """Struck bell / glass: inharmonic partials, each fading at its own pace."""
    t = t_(dur)
    out = np.zeros_like(t)
    for ratio, g, dk in ((1.0, 1.0, 1.0), (2.0, .45 * bright, .7), (2.76, .25 * bright, .5),
                         (5.4, .12 * bright, .3), (8.9, .05 * bright, .2)):
        out += g * np.sin(2 * np.pi * freq * ratio * t) * env(len(t), .003, (decay or dur) * dk, 3.2)
    return amp * out


def marimba(freq, dur=.45, amp=1.0):
    t = t_(dur)
    body = np.sin(2 * np.pi * freq * t) + .3 * np.sin(2 * np.pi * freq * 4 * t) * np.exp(-30 * t)
    return amp * body * env(len(t), .002, dur * .55, 4.5)


def pad(freq, dur, amp=1.0):
    t = t_(dur)
    s = sum(np.sin(2 * np.pi * freq * m * t + p) / m for m, p in ((1, 0), (2, .3), (3, 1.1)))
    a = np.minimum(1, t / (dur * .35)) * np.minimum(1, (dur - t) / (dur * .45))
    return amp * s * np.clip(a, 0, 1)


def tick(amp=1.0, f=1800):
    t = t_(.07)
    n = rng.standard_normal(len(t))
    tone = np.sin(2 * np.pi * f * t)
    return amp * (0.5 * n + tone) * np.exp(-70 * t)


def whoosh(dur, f0, f1, amp=1.0):
    """Filtered noise sweeping from f0 to f1 (one-pole band, time-varying)."""
    n = rng.standard_normal(int(SR * dur))
    fc = np.geomspace(f0, f1, len(n))
    out = np.zeros_like(n)
    lp = bp = 0.0
    for i, x in enumerate(n):
        g = 2 * np.sin(np.pi * fc[i] / SR)
        lp += g * bp
        hp = x - lp - .7 * bp
        bp += g * hp
        out[i] = bp
    shape = np.sin(np.pi * np.linspace(0, 1, len(n))) ** 1.6
    return amp * out * shape


def place(buf, sig, at):
    i = int(at * SR)
    j = min(len(buf), i + len(sig))
    buf[i:j] += sig[: j - i]


def reverb(x, mix=.22):
    out = x.copy()
    for d, g in ((.031, .5), (.047, .42), (.067, .35), (.089, .28), (.113, .2), (.149, .14)):
        k = int(d * SR)
        y = np.zeros_like(x)
        y[k:] = x[:-k] * g
        out += mix * y
    return out


def finish(x, peak_db=-3.0):
    x = reverb(x)
    fade = int(.02 * SR)
    x[-fade:] *= np.linspace(1, 0, fade)
    x[:64] *= np.linspace(0, 1, 64)
    x = x / (np.max(np.abs(x)) + 1e-9) * 10 ** (peak_db / 20)
    return x


def note(name):
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    base, octv = name[:-1], int(name[-1])
    semis = names[base[0]] + (1 if "#" in base else -1 if "b" in base[1:] else 0)
    return 440.0 * 2 ** ((semis + 12 * (octv - 4)) / 12)


def payout():
    # «a request for money is going out»: three ascending marimba notes, a
    # soft confirming double-knock, then a held major sixth. Clearly not the
    # coin sound of a new subscription.
    b = np.zeros(int(SR * 1.5))
    for k, (n, at) in enumerate((("D5", 0), ("F#5", .11), ("A5", .22))):
        place(b, marimba(note(n), .5, .8 + .1 * k), at)
    place(b, tick(.25, 900), .42)
    place(b, tick(.2, 900), .52)
    place(b, bell(note("D6"), 1.0, .55, .9, .6), .6)
    place(b, bell(note("B5"), 1.0, .35, .9, .5), .6)
    return finish(b)


def p_notify():
    b = np.zeros(int(SR * 1.1))
    place(b, bell(note("A5"), .9, .9, .7), 0)
    place(b, bell(note("E6"), .9, .75, .7), .13)
    return finish(b)


def p_review():
    # Hourglass: two soft wooden ticks and a calm, waiting chord that swells.
    b = np.zeros(int(SR * 1.4))
    place(b, tick(.5, 1400), 0)
    place(b, tick(.4, 1100), .16)
    place(b, pad(note("F4"), 1.1, .30), .25)
    place(b, pad(note("C5"), 1.1, .22), .25)
    place(b, bell(note("A5"), .9, .35, .8, .5), .3)
    return finish(b, -4.0)


def p_reject():
    b = np.zeros(int(SR * 1.0))
    place(b, marimba(note("E5"), .45, .8), 0)
    place(b, marimba(note("C5"), .6, .85), .16)
    place(b, pad(note("A3"), .7, .18), .16)
    return finish(b, -4.5)


def theme():
    # Light ↔ dark: an airy sweep and one soft bell as the colour settles.
    b = np.zeros(int(SR * .95))
    place(b, whoosh(.6, 500, 4200, .5), 0)
    place(b, bell(note("E6"), .6, .35, .5, .4), .38)
    return finish(b, -6.0)


def lang():
    # The globe turns: five quick chimes climbing, the last one ringing.
    b = np.zeros(int(SR * 1.1))
    for k, n in enumerate(("C6", "E6", "G6", "C7")):
        place(b, bell(note(n), .35, .35 + .05 * k, .25, .5), .055 * k)
    place(b, whoosh(.45, 1200, 6000, .25), 0)
    place(b, bell(note("G6"), .8, .5, .7, .4), .25)
    return finish(b, -6.0)


def contract():
    # A calendar page turns, then a gentle «remember» — G4 → C5 on marimba,
    # a soft bell answering, warm pad underneath. Quiet (-8 dBFS), 1.4 s.
    b = np.zeros(int(SR * 1.4))
    place(b, whoosh(.22, 900, 2600, .18), 0)
    place(b, pad(note("C4"), 1.3, .22), .05)
    place(b, marimba(note("G4"), .5, .7), .12)
    place(b, marimba(note("C5"), .7, .8), .36)
    place(b, bell(note("E6"), .9, .22, .8, .35), .62)
    return finish(reverb(b, .28), -8.0)


def write(path: Path, x):
    pcm = (x * 32767).astype("<i2").tobytes()
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[2:])
    for fn in (payout, p_notify, p_review, p_reject, theme, lang, contract):
        if only and fn.__name__ not in only:
            continue
        write(out / f"{fn.__name__}.wav", fn())
        print(fn.__name__)
