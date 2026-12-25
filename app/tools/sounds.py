"""Makes the sounds of the game: python3 tools/sounds.py (needs numpy and ffmpeg).

Animals, wings, blows and stones are cut from recordings by Joseph Sardin,
bigsoundbank.com, which are CC0; see sounds/LICENSE.txt. The rest is made here.
"""
import os, subprocess, sys, urllib.request
import numpy as np

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "sounds")
CACHE = os.environ.get("SOUND_CACHE", "/tmp/sound_cache")
rng = np.random.default_rng(7)


# ---- recordings ----

def cut(number, start, length, speed=1.0, low=80):
    """A piece of a recording; speed also raises the pitch, low cuts the rumble."""
    path = f"{CACHE}/{number}.ogg"
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        ask = urllib.request.Request(f"https://bigsoundbank.com/UPLOAD/ogg/{number}.ogg", headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(ask) as page, open(path, "wb") as f:
            f.write(page.read())
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", path, "-ac", "1",
        "-af", f"highpass=f={low},asetrate={RATE}*{speed},aresample={RATE}" if speed != 1 else f"highpass=f={low}",
        "-ar", str(RATE), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).astype(float)
    return edge(x / np.abs(x).max())


def edge(x, start=.003, end=.04):
    a, b = int(start * RATE), min(len(x) // 2, int(end * RATE))
    x = x.copy()
    x[:a] *= np.linspace(0, 1, a)
    x[-b:] *= np.linspace(1, 0, b)
    return x


# ---- made here ----

def t(length):
    return np.arange(int(length * RATE)) / RATE


def slide(f1, f2, length, bend=1.0, decay=0.0):
    k = (t(length) / length) ** bend
    x = np.sin(2 * np.pi * np.cumsum(f1 * (f2 / f1) ** k) / RATE)
    return edge(x * np.exp(-decay * t(length)), .004, length * .3)


def noise(length, decay, smooth):
    x = np.convolve(rng.normal(size=int(length * RATE)), np.ones(smooth) / smooth, "same")
    return edge(x / np.abs(x).max() * np.exp(-decay * t(length)))


def hz(note):
    return 440 * 2 ** ((note - 69) / 12)


def pluck(note, length, bright=.5):
    """A string: a burst of noise that goes round in a loop and gets softer."""
    n = int(RATE / hz(note))
    ring = rng.uniform(-1, 1, n)
    for _ in range(int(3 / bright)):
        ring = (ring + np.roll(ring, 1)) / 2
    ring -= ring.mean()
    rounds = []
    for _ in range(int(length * RATE) // n + 3):
        rounds.append(ring)
        ring = .996 * (.5 * ring + .5 * np.roll(ring, 1))
    x = np.concatenate(rounds)
    real = RATE / (n + .5) # the loop is a whole number of samples long, so it is a little out of tune
    x = np.interp(np.arange(int(length * RATE)) * hz(note) / real, np.arange(len(x)), x)
    return edge(x / np.abs(x).max(), .001, .08)


def bar(note, length=.9, hard=1.0):
    """A wooden bar, like a marimba's."""
    f, s = hz(note), t(length)
    return edge(np.sin(2 * np.pi * f * s) * np.exp(-6 * s) + hard * .35 * np.sin(2 * np.pi * f * 3.93 * s) * np.exp(-22 * s)
        + hard * .12 * np.sin(2 * np.pi * f * 9.2 * s) * np.exp(-50 * s), .001)


def bell(note, length=1.2):
    f, s = hz(note), t(length)
    return edge(np.sin(2 * np.pi * f * s) * np.exp(-4 * s) + .3 * np.sin(2 * np.pi * f * 2.76 * s) * np.exp(-9 * s), .001)


def brass(note, length, wah=False):
    f, s = hz(note), t(length)
    f = f * (1 + (.012 * np.sin(2 * np.pi * 5.5 * s) if wah else 0) * np.minimum(1, s * 3))
    phase = 2 * np.pi * np.cumsum(np.full(len(s), 1.0) * f) / RATE
    open_ = np.minimum(1, s / .05) * (.55 + .45 * np.sin(2 * np.pi * 2.2 * s) if wah else np.exp(-1.2 * s))
    return edge(sum(np.sin(phase * k) / k * np.maximum(0, open_) ** (k * .45) for k in range(1, 9)) * .5, .015, .09)


def mix(*layers):
    """Each layer is (sound, when it starts, how loud)."""
    x = np.zeros(max(int(at * RATE) + len(s) for s, at, _ in layers))
    for s, at, loud in layers:
        i = int(at * RATE)
        x[i:i + len(s)] += s * loud
    return x


def save(name, x, loud, quality=4):
    """loud: how strong its loudest tenth of a second is, without the deep part that
    a phone's speaker cannot play, so that no sound jumps out."""
    n = RATE // 10
    wave = np.fft.rfft(x)
    wave[: int(220 * len(x) / RATE)] = 0
    now = np.sqrt(np.convolve(np.fft.irfft(wave, len(x)) ** 2, np.ones(n) / n, "same").max())
    x = np.tanh(x * loud / now * 1.1) / 1.1 # rounds off what is too strong
    if name != "music":
        x = edge(x, .001, .03)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-", "-c:a", "libvorbis",
        "-q:a", str(quality), "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", f"{OUT}/{name}.ogg"], input=x.astype(np.float32).tobytes(), check=True)
    print(f"{name}: {len(x) / RATE:.2f} s")


def effects():
    for i, at in enumerate([.05, .46, 1.08]):
        save(f"cluck{i + 1}", cut("0453", at, .13, low=250), .1)
    thud = cut("1841", .56, .3)
    save("step", cut("1841", .56, .22, 1.35, 150), .09)
    save("land", mix((thud, 0, 1), (slide(330, 130, .2, decay=14), 0, .5)), .2)
    save("fly", cut("2892", .14, .85, low=200), .13)
    save("lay", mix((slide(260, 950, .07), 0, .8), (slide(700, 1500, .05), .06, .35)), .09)
    scream = cut("1040", 1.36, .4, 1.1, 300)
    save("hit", mix((cut("2459", .07, .4), 0, 1), (slide(300, 60, .45, decay=6), 0, .8), (cut("2281", .13, .9, 1.1), .03, .4), (scream, .1, .45)), .27)
    save("fall", slide(1500, 330, .85, .8) * (1 + .15 * np.sin(2 * np.pi * 9 * t(.85))), .05)
    save("thump", mix((cut("2454", .29, .5), 0, 1), (slide(260, 80, .3, decay=9), 0, .5)), .22)

    frog = cut("0819", .1, 1.0, .85, 150)
    save("frog", mix((frog, 0, .8), (cut("2277", .08, .8, .8), .02, .6)), .15)
    hooves = cut("0611", 1.75, .95)
    save("bull", mix((cut("2384", 1.15, 1.25, .85), 0, .55), (hooves, 0, 1), (noise(.9, 0, 300), 0, .15)), .11)
    dig = cut("1305", .95, .3, .8)
    save("mole", mix((dig, 0, 1), (dig, .2, .8), (dig, .42, .9), (noise(.75, 0, 260) * (.6 + .4 * np.sin(2 * np.pi * 11 * t(.75))), 0, .45), (slide(300, 800, .1), .7, .5)), .16)
    caw = cut("2766", 0, .47, low=300)
    save("crow", mix((caw, 0, 1), (caw, .5, .8)), .13)
    save("stone", mix((cut("1022", 4.68, .6), 0, .8), (cut("2459", .07, .3), 0, .8), (slide(280, 80, .3, decay=9), 0, .5)), .16)
    save("crack", mix((cut("1022", .15, .5, .8), 0, .6), (noise(.12, 30, 6), 0, .5), (slide(240, 90, .15, decay=12), 0, .6)), .08)
    save("egg", mix((cut("1594", .28, .22, 1.2, 300), 0, 1), (slide(420, 130, .16, decay=6), .05, .7), (noise(.25, 14, 40), .05, .5)), .16)
    save("warn", mix((bar(62, .5), 0, 1), (bar(62, .5), .13, .9), (bar(57, .7), .26, 1)), .08)

    save("tap", mix((bar(79, .12), 0, 1), (noise(.02, 200, 3), 0, .3)), .07)
    save("tick", mix((bar(84, .15), 0, 1)), .08)
    save("go", mix((bar(79, .4), 0, 1), (bar(83, .4), .06, 1), (bar(86, .6), .12, 1)), .11)
    save("round_won", mix(*[(bar(n, .7) + .5 * np.pad(bell(n + 12, .7), (0, 0)), i * .1, 1) for i, n in enumerate([67, 71, 74, 79])]), .13)
    save("round_lost", mix(*[(bar(n, .7), i * .16, 1) for i, n in enumerate([67, 65, 62])]), .11)
    tune = [(67, 0, .16), (67, .17, .16), (67, .34, .16), (72, .51, .42), (69, .95, .2), (72, 1.17, .2), (76, 1.39, 1.1)]
    parts = [(brass(n, d) + .6 * brass(n - 5, d), at, .7) for n, at, d in tune] + [(bell(n + 24, 1.2), at, .3) for n, at, _ in tune]
    save("won", mix(*parts, (cut("0236", 0, 3.3), 1.3, .6), (cut("0104", 1.6, 2.4, 1.05, 300), 1.9, .8)), .15)
    sad = [(67, 0, .4), (66, .45, .4), (65, .9, .4), (64, 1.35, 1.3)]
    save("lost", mix(*[(brass(n - 12, d, True), at, 1) for n, at, d in sad]), .11)


# ---- the music ----

def music():
    """16 bars that loop: a ukulele, a bass, a marimba and a shaker."""
    beat = 60 / 104
    total = 64 * beat
    x = np.zeros(int(round(total * RATE)))

    def play(sound, at, loud):
        i = (int(at * beat * RATE) + np.arange(len(sound))) % len(x) # what rings past the end is heard at the start
        np.add.at(x, i, sound * loud)

    chords = {"G": [67, 62, 71, 74], "Em": [67, 64, 71, 76], "C": [67, 64, 72, 76], "D": [66, 62, 69, 74], "Am": [69, 64, 72, 76], "Bm": [66, 62, 71, 74]}
    bass = {"G": 43, "Em": 40, "C": 48, "D": 50, "Am": 45, "Bm": 47}
    order = ["G", "Em", "C", "D", "G", "Em", "Am", "D", "C", "D", "Bm", "Em", "C", "D", "G", "G"]
    for b, name in enumerate(order):
        for at, loud in [(0, .30), (1, .16), (1.5, .22), (2.5, .22), (3, .16), (3.5, .2)]:
            down = at in (0, 1, 3)
            for i, n in enumerate(chords[name] if down else chords[name][::-1]):
                play(pluck(n, .8, .6), b * 4 + at + i * .022, loud * .55)
        for at, step in [(0, 0), (1.5, 7), (2, 0), (3.5, 7)]:
            play(pluck(bass[name] + step, .7, .25), b * 4 + at, .34 if step == 0 else .2)
        for i in range(8):
            play(noise(.05, 70, 2), b * 4 + i / 2, .035 if i % 2 else .018)
        play(bar(91, .1), b * 4 + 1, .03)
        play(bar(86, .1), b * 4 + 3, .03)
    # (beat, note): a call, its answer, and a turn that leads back.
    tune = [(0, 74), (.5, 71), (1, 74), (2, 79), (3, 76), (4, 76), (4.5, 74), (5, 71), (6, 67), (8, 72), (8.5, 71), (9, 72), (10, 76), (11, 72), (12, 74), (13, 69), (14, 66),
        (16, 74), (16.5, 71), (17, 74), (18, 79), (19, 83), (20, 81), (20.5, 79), (21, 76), (22, 71), (24, 72), (24.5, 76), (25, 81), (26, 79), (26.5, 76), (28, 78), (29, 74), (30, 69),
        (32, 79), (33, 76), (34, 72), (35, 76), (36, 78), (37, 74), (38, 69), (40, 78), (40.5, 79), (41, 78), (42, 74), (43, 71), (44, 76), (46, 71),
        (48, 72), (48.5, 74), (49, 76), (50, 79), (52, 78), (52.5, 76), (53, 74), (54, 69), (56, 71), (56.5, 74), (57, 79), (58, 83), (60, 79)]
    for at, n in tune:
        play(bar(n, .9, .6), at, .2)
        if 32 <= at:
            play(bell(n + 12, .8), at, .05)
    save("music", x, .1, 3)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    if len(sys.argv) < 2 or sys.argv[1] == "effects":
        effects()
    if len(sys.argv) < 2 or sys.argv[1] == "music":
        music()
