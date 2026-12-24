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

  p_broadcast / p_contract / p_payout / p_welcome — marketers (owner 17-12c):
             one calm sound of its own per kind of notice
  p_intro  — marketers: the opening motion (saved as intro.wav)
  partner_new — admin app: a new marketer asks to join (never a monitoring
             alarm sound)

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


def p_broadcast():
    # A word from the administration to every marketer: one soft breath, then
    # three glass notes stepping up and resting (A5 · C#6 · E6) over a pad.
    b = np.zeros(int(SR * 1.5))
    place(b, whoosh(.25, 700, 2200, .12), 0)
    place(b, pad(note("A3"), 1.35, .20), .05)
    for k, n in enumerate(("A5", "C#6", "E6")):
        place(b, bell(note(n), .9, .42 - .05 * k, .7, .35), .14 + .17 * k)
    return finish(reverb(b, .26), -8.0)


def p_contract():
    # The marketer's own agreement reminder: a page turns, two low warm
    # marimba notes (D4 → A4) and a far bell. Unhurried.
    b = np.zeros(int(SR * 1.4))
    place(b, whoosh(.2, 800, 2400, .15), 0)
    place(b, pad(note("D4"), 1.25, .2), .05)
    place(b, marimba(note("D4"), .55, .7), .12)
    place(b, marimba(note("A4"), .7, .75), .38)
    place(b, bell(note("F#6"), .8, .16, .7, .3), .66)
    return finish(reverb(b, .28), -8.5)


def p_payout():
    # A transfer request on its way (received / accepted, not yet paid):
    # two rounded marimba steps and one small confirming bell. No coins.
    b = np.zeros(int(SR * 1.2))
    place(b, marimba(note("G4"), .45, .75), 0)
    place(b, marimba(note("B4"), .55, .8), .15)
    place(b, bell(note("D6"), .8, .3, .7, .35), .32)
    place(b, pad(note("G3"), .9, .14), .1)
    return finish(reverb(b, .24), -7.5)


def p_welcome():
    # The account is approved: a warm major arpeggio opening upward
    # (C5 · E5 · G5 · C6), the last note left to ring.
    b = np.zeros(int(SR * 1.6))
    place(b, pad(note("C4"), 1.45, .2), 0)
    for k, n in enumerate(("C5", "E5", "G5")):
        place(b, marimba(note(n), .45, .7), .1 * k)
    place(b, bell(note("C6"), 1.1, .4, 1.0, .35), .32)
    return finish(reverb(b, .26), -7.5)


def p_lead():
    # An activation request (a merchant to visit): a soft «map pin» — one
    # low wooden tap, then three light marimba steps walking up (D5 · F#5 ·
    # A5) and a small glass note that settles. Short and quiet: it may ring
    # several times a day (owner 21-12b).
    b = np.zeros(int(SR * 1.25))
    t = t_(.08)
    place(b, .32 * np.sin(2 * np.pi * 220 * t) * np.exp(-50 * t), 0)
    place(b, pad(note("D4"), 1.0, .13), .04)
    for k, n in enumerate(("D5", "F#5", "A5")):
        place(b, marimba(note(n), .4, .62), .09 + .11 * k)
    place(b, bell(note("D6"), .8, .26, .7, .3), .44)
    return finish(reverb(b, .24), -8.5)


def lead_note():
    # Admin app — a marketer could not activate a merchant (failure note):
    # two soft falling marimba notes and a low pad. Calm, not an alarm.
    b = np.zeros(int(SR * 1.2))
    place(b, pad(note("A3"), 1.0, .15), 0)
    place(b, marimba(note("E5"), .45, .6), .05)
    place(b, marimba(note("C5"), .6, .62), .24)
    place(b, bell(note("A5"), .7, .12, .6, .3), .42)
    return finish(reverb(b, .25), -8.5)


def partner_new():
    # Admin app — a new marketer asks to join: two soft knocks on a wooden
    # door, then two warm notes (E4 → B4) that wait for an answer. Nothing
    # like the monitoring alarms: low, round, short.
    b = np.zeros(int(SR * 1.35))
    for at, a in ((0, .5), (.14, .42)):
        t = t_(.09)
        place(b, a * np.sin(2 * np.pi * 190 * t) * np.exp(-45 * t), at)
        place(b, tick(a * .12, 700), at)
    place(b, pad(note("E3"), 1.0, .16), .28)
    place(b, marimba(note("E4"), .5, .65), .32)
    place(b, marimba(note("B4"), .7, .7), .52)
    place(b, bell(note("G#5"), .7, .14, .6, .3), .7)
    return finish(reverb(b, .26), -8.5)


def p_intro():
    # The marketers' own opening (it was the admin app's): a pad that opens
    # like a curtain, two glass notes a fifth apart and one high sparkle as
    # the name settles. 2.4 s, quiet.
    b = np.zeros(int(SR * 2.4))
    place(b, pad(note("D3"), 2.2, .26), 0)
    place(b, pad(note("A3"), 2.0, .18), .15)
    place(b, whoosh(.7, 400, 2600, .12), .05)
    place(b, bell(note("D5"), 1.3, .42, 1.1, .35), .55)
    place(b, bell(note("A5"), 1.3, .36, 1.1, .35), .85)
    place(b, bell(note("F#6"), 1.0, .16, .9, .3), 1.3)
    return finish(reverb(b, .3), -8.0)


def kalimba(freq, dur=.7, amp=1.0):
    """A thumb piano: a round fundamental, a quick bright tine on top."""
    t = t_(dur)
    body = np.sin(2 * np.pi * freq * t) + .35 * np.sin(2 * np.pi * freq * 3.01 * t) * np.exp(-18 * t) \
        + .15 * np.sin(2 * np.pi * freq * 5.4 * t) * np.exp(-40 * t)
    return amp * body * env(len(t), .002, dur * .5, 3.6)


def harp(freq, dur=1.0, amp=1.0):
    """A plucked string: harmonics fading from the top down."""
    t = t_(dur)
    out = sum(np.sin(2 * np.pi * freq * k * t) / (k ** 1.6) * np.exp(-(1.5 + 1.2 * k) * t / dur * 2.2) for k in range(1, 7))
    return amp * out * np.minimum(1, t / .003)


# «مركز الإدارة والمراقبة» (owner 24-12c): five calm sounds of its own — none
# of them is heard anywhere else in the app.

def c_plan():
    # A marketing plan: a sheet is laid on the table, then a harp walks up
    # four steps of a calm major scale (D4 · A4 · D5 · F#5) and rests.
    b = np.zeros(int(SR * 1.7))
    place(b, whoosh(.22, 600, 1800, .10), 0)
    place(b, pad(note("D3"), 1.5, .16), .05)
    for k, n in enumerate(("D4", "A4", "D5", "F#5")):
        place(b, harp(note(n), 1.0, .55 - .04 * k), .12 + .14 * k)
    return finish(reverb(b, .3), -8.5)


def c_promo():
    # A promotion: a small gift opening — two kalimba notes close together
    # (G5 · B5), a third above (D6) and a far glass sparkle.
    b = np.zeros(int(SR * 1.4))
    place(b, pad(note("G3"), 1.2, .14), 0)
    place(b, kalimba(note("G5"), .6, .6), .04)
    place(b, kalimba(note("B5"), .6, .6), .15)
    place(b, kalimba(note("D6"), .8, .55), .28)
    place(b, bell(note("G6"), .7, .12, .6, .25), .46)
    return finish(reverb(b, .28), -8.5)


def c_event():
    # An event or a workshop: a soft hand drum calls twice, then two warm
    # harp notes a fourth apart (E4 → A4) invite.
    b = np.zeros(int(SR * 1.5))
    for at, a in ((0, .42), (.17, .34)):
        t = t_(.16)
        place(b, a * np.sin(2 * np.pi * (150 - 120 * t) * t) * np.exp(-26 * t), at)
    place(b, pad(note("A2"), 1.2, .14), .3)
    place(b, harp(note("E4"), .9, .55), .36)
    place(b, harp(note("A4"), 1.0, .6), .58)
    place(b, bell(note("C#6"), .7, .1, .6, .25), .8)
    return finish(reverb(b, .28), -8.5)


def c_news():
    # News or an announcement: one clear low glass note, answered softly a
    # fifth higher (C5 → G5) — like a quiet «listen».
    b = np.zeros(int(SR * 1.35))
    place(b, pad(note("C3"), 1.2, .13), 0)
    place(b, bell(note("C5"), 1.0, .5, .9, .22), .04)
    place(b, bell(note("G5"), 1.0, .34, .9, .2), .36)
    return finish(reverb(b, .3), -9.0)


def c_reply():
    # The administration answered in a discussion: two light kalimba taps,
    # the second a step up (A5 → B5). Very short.
    b = np.zeros(int(SR * .8))
    place(b, kalimba(note("A5"), .4, .55), 0)
    place(b, kalimba(note("B5"), .5, .6), .12)
    return finish(reverb(b, .22), -9.5)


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
    for fn in (payout, p_notify, p_review, p_reject, theme, lang, contract,
               p_broadcast, p_contract, p_payout, p_welcome, partner_new, p_intro, p_lead, lead_note,
               c_plan, c_promo, c_event, c_news, c_reply):
        if only and fn.__name__ not in only:
            continue
        write(out / f"{fn.__name__}.wav", fn())
        print(fn.__name__)
