"""Sons de l'application (D108) : synthétisés ici, aucun son emprunté. Mêmes réglages que la page « Animations et
sons » (Web Audio). Écrit des WAV mono 16 bits, 22 050 Hz, dans apps/mobile/assets/sounds.
Usage : python3 scripts/generate-sounds.py
"""
import math
import os
import random
import struct
import wave

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'apps', 'mobile', 'assets', 'sounds')


def wave_fn(kind, ph):
    if kind == 'sine':
        return math.sin(ph)
    if kind == 'triangle':
        return 2 / math.pi * math.asin(math.sin(ph))
    if kind == 'square':
        return 1.0 if math.sin(ph) >= 0 else -1.0
    raise ValueError(kind)


def tone(buf, f, t0, d, kind='sine', vol=.18, f2=None):
    start, n = int(t0 * SR), int(d * SR)
    ph = 0.0
    for i in range(n):
        t = i / SR
        freq = f * (f2 / f) ** (t / d) if f2 else f
        ph += 2 * math.pi * freq / SR
        att = min(1.0, t / .012)
        env = att * math.exp(-5.5 * t / d)
        j = start + i
        if j < len(buf):
            buf[j] += vol * env * wave_fn(kind, ph)


def noise(buf, t0, d, vol=.08):
    random.seed(7)
    start, n = int(t0 * SR), int(d * SR)
    prev = 0.0
    for i in range(n):
        x = random.uniform(-1, 1)
        hp = x - prev  # passe-haut grossier
        prev = x
        j = start + i
        if j < len(buf):
            buf[j] += vol * hp * (1 - i / n)


SOUNDS = {
    'tap': (.06, lambda b: tone(b, 1800, 0, .035, 'triangle', .08)),
    'add': (.2, lambda b: (tone(b, 420, 0, .09, 'sine', .22, 900), tone(b, 900, .07, .08, 'sine', .12))),
    'like': (.18, lambda b: tone(b, 660, 0, .14, 'sine', .16, 1320)),
    'ok': (.36, lambda b: (tone(b, 784, 0, .12, 'sine', .18), tone(b, 1175, .1, .22, 'sine', .16))),
    'err': (.32, lambda b: (tone(b, 392, 0, .12, 'triangle', .14), tone(b, 311, .11, .18, 'triangle', .12))),
    'order': (.75, lambda b: (tone(b, 659, 0, .25, 'sine', .16), tone(b, 880, .13, .25, 'sine', .14),
                              tone(b, 1319, .26, .45, 'sine', .12))),
    'cash': (.48, lambda b: (noise(b, 0, .06, .1), tone(b, 1568, .03, .12, 'square', .05), tone(b, 2093, .1, .35, 'sine', .12))),
    'tick': (.03, lambda b: tone(b, 1400, 0, .02, 'square', .03)),
}

os.makedirs(OUT, exist_ok=True)
for name, (dur, fn) in SOUNDS.items():
    buf = [0.0] * int((dur + .02) * SR)
    fn(buf)
    peak = max(1e-9, max(abs(x) for x in buf))
    target = {'tap': .25, 'tick': .2}.get(name, .6)  # niveau de crête, discret
    with wave.open(os.path.join(OUT, f'{name}.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', int(x / peak * target * 32767)) for x in buf))
    print(name)
