"""Makes the sounds of the game: python3 tools/sounds.py (needs numpy and ffmpeg).

Animals, wings, blows and stones are cut from recordings by Joseph Sardin,
bigsoundbank.com, which are CC0; see sounds/LICENSE.txt. The rest is plain noise made here.
"""
import os, subprocess, urllib.request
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


def noise(length, decay, smooth):
    x = np.convolve(rng.normal(size=int(length * RATE)), np.ones(smooth) / smooth, "same")
    return edge(x / np.abs(x).max() * np.exp(-decay * t(length)))


def mix(*layers):
    """Each layer is (sound, when it starts, how loud)."""
    x = np.zeros(max(int(at * RATE) + len(s) for s, at, _ in layers))
    for s, at, loud in layers:
        i = int(at * RATE)
        x[i:i + len(s)] += s * loud
    return x


def save(name, x, loud):
    """loud: how strong its loudest tenth of a second is, without the deep part that
    a phone's speaker cannot play, so that no sound jumps out."""
    n = RATE // 10
    wave = np.fft.rfft(x)
    wave[: int(220 * len(x) / RATE)] = 0
    now = np.sqrt(np.convolve(np.fft.irfft(wave, len(x)) ** 2, np.ones(n) / n, "same").max())
    x = np.tanh(x * loud / now * 1.1) / 1.1 # rounds off what is too strong
    x = edge(x, .001, .03)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-", "-c:a", "libvorbis",
        "-q:a", "4", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", f"{OUT}/{name}.ogg"], input=x.astype(np.float32).tobytes(), check=True)
    print(f"{name}: {len(x) / RATE:.2f} s")


def effects():
    """Only noises that things make: no notes, chimes or tunes (Beko, 2026-12-26)."""
    for i, at in enumerate([.05, .46, 1.08]):
        save(f"cluck{i + 1}", cut("0453", at, .13, low=250), .1)
    thud = cut("1841", .56, .3)
    punch = cut("2459", .07, .4)
    save("step", cut("1841", .56, .22, 1.35, 150), .09)
    save("land", thud, .2)
    save("fly", cut("2892", .14, .85, low=200), .13)
    save("lay", mix((noise(.16, 22, 30), 0, 1), (cut("1841", .56, .12, 1.6, 200), .05, .35)), .07)
    save("hit", mix((punch, 0, 1), (thud, .02, .6), (cut("1040", 1.36, .4, 1.1, 300), .1, .45)), .27)
    save("fall", cut("2892", .14, .8, 1.35, 300), .1)
    save("thump", cut("2454", .29, .5), .22)

    save("frog", cut("0819", .1, 1.0, .85, 150), .15)
    hooves = cut("0611", 1.75, .95)
    save("bull", mix((cut("2384", 1.15, 1.25, .85), 0, .55), (hooves, 0, 1), (noise(.9, 0, 300), 0, .15)), .11)
    dig = cut("1305", .95, .3, .8)
    save("mole", mix((dig, 0, 1), (dig, .2, .8), (dig, .42, .9), (noise(.75, 0, 260) * (.6 + .4 * np.sin(2 * np.pi * 11 * t(.75))), 0, .45)), .16)
    caw = cut("2766", 0, .47, low=300)
    save("crow", mix((caw, 0, 1), (caw, .5, .8)), .13)
    save("stone", mix((cut("1022", 4.68, .6), 0, .8), (cut("2459", .07, .3), 0, .8)), .16)
    save("crack", mix((cut("1022", .15, .5, .8), 0, .6), (noise(.12, 30, 6), 0, .5)), .08)
    crunch = cut("1594", .28, .22, 1.2, 300)
    save("egg", mix((crunch, 0, 1), (noise(.25, 14, 40), .05, .5)), .16)

    save("corn", mix((crunch, 0, 1), (cut("1594", .28, .22, 1.35, 300), .17, .8)), .12)
    save("wings", mix((cut("2892", .14, .45, 1.25, 250), 0, 1), (cut("2892", .14, .45, 1.4, 250), .22, .8)), .13)
    save("shield", mix((cut("1841", .56, .2, 1.7, 200), 0, 1), (cut("1841", .56, .3, 1.2, 150), .12, 1)), .14)
    save("won", mix((cut("0236", 0, 3.3), 0, .6), (cut("0104", 1.6, 2.4, 1.05, 300), .5, .8)), .15)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    effects()
