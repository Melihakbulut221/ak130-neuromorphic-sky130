"""Narration of the MCOTS-C-270HL-28-QP reverse-engineering video: pronunciation, Kokoro synthesis (cached per sentence), timing.

Voice: Kokoro am_puck, speed 1.04 (the user's choice since 2026-11-28). Every sentence is
synthesised on its own, so each sentence start is known exactly and drives the animation cues. The text and its numbers
live in script.py.
env: TTS_PY = a Python >= 3.10 with kokoro-onnx and soundfile; KOKORO_DIR = folder with the model files.
"""
import hashlib
import json
import os
import re
import subprocess
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                       # mpfic_u_28/
TOP = os.path.dirname(ROOT)                        # the projects folder
CACHE = os.path.join(HERE, "tts_cache")
VOICE, SPEED, SR = "am_puck", 1.04, 24000
GAP, SCENE_GAP = 0.30, 0.60
_PREV = ("/private/tmp/claude-501/-Users-hasanmelihakbulut-Library-Application-Support-Claude-scratch-workspaces-"
         "df873414-ee9b-4c5a-a6b3-748d7a927db4-4a1404b0-77ad-4126-b208-0dec54d7c908-scratch-2026-11-24-12b31c/"
         "8e205934-ea49-456a-847a-0103b3b3479c/scratchpad/tts_py")
TTS_PY = os.environ.get("TTS_PY", os.path.join(TOP, "pll_sky130", "tools", "tts_venv", "bin", "python"))
KOKORO_DIR = os.environ.get("KOKORO_DIR", os.path.join(TOP, "pll_sky130", "tools", "kokoro"))
TTS_SCRIPT = os.path.join(TOP, "dc_power", "video", "tts_kokoro.py")


import sys  # noqa: E402
sys.path.insert(0, HERE)
from script import FULL, SHORT  # noqa: E402,F401

SAY = [
    (r"\bSKY130\b", "sky one thirty"), (r"\bAK130-1500\b", "A K one thirty, fifteen hundred"), (r"\bAK130-1000X\b", "A K one thirty, one thousand X"), (r"\bAK130-1000\b", "A K one thirty, one thousand"),
    (r"\bAK130-Pico\b", "A K one thirty pico"), (r"\bAKD1000\b", "A K D one thousand"), (r"\bAKD1500\b", "A K D fifteen hundred"),
    (r"\bRISC-V\b", "risk five"), (r"\bSRAM\b", "S ram"), (r"\bOpenRAM\b", "open ram"), (r"\bMNIST\b", "em nist"), (r"\bSPI\b", "S P I"),
    (r"\bKLayout\b", "K layout"), (r"\bAkida\b", "a keeda"), (r"\bBrainChip's\b", "brain chip's"), (r"\bCPU\b", "C P U"), (r"(?<=\d) mm²", " square millimeters"),
    (r"(?<=\d) nm\b", " nanometer"), (r"(?<=\d) MHz\b", " megahertz"), (r"(?<=\d) bit\b", " bit"),
    (r"(?<=\d),(?=\d{3})", ""),
    (r"\bMCOTS\b", "M cots"), (r"\bMilQor\b", "mil core"), (r"\bUCC28C43\b", "U C C 28 C 43"), (r"\bUCC25600\b", "U C C 25 600"),
    (r"\bUCC27611\b", "U C C 27 6 11"), (r"\bSi8271\b", "S I 82 71"), (r"\bBSS126\b", "B S S 1 26"), (r"\bLM393\b", "L M 3 93"),
    (r"\bPS2581L\b", "P S 25 81 L"), (r"\bUVLO\b", "U V L O"), (r"\bZVS\b", "Z V S"), (r"\bSR\b", "S R"), (r"\bFR4\b", "F R 4"),
    (r"\bUCC28881\b", "U C C 28 8 81"), (r"\bUCC21220A\b", "U C C 21 2 20 A"), (r"\bNNLS\b", "N N L S"), (r"\bGHz\b", "gigahertz"),
    (r"\bAPFIC\b", "A P F I C"), (r"\bAeroQor\b", "aero core"), (r"\bUCC28180\b", "U C C 28 180"), (r"\bUCC27712\b", "U C C 27 7 12"),
    (r"\bTL431\b", "T L 4 31"), (r"(?<=\d) kΩ", " kilohms"), (r"(?<=\d) µF\b", " microfarads"), (r"(?<=\d) µH\b", " microhenries"),
    (r"(?<=\d) nF\b", " nanofarads"), (r"(?<=\d) ns\b", " nanoseconds"), (r"(?<=\d) mA\b", " milliamps"), (r"\bIPC 2221\b", "I P C 22 21"),
    (r"\bDRC\b", "D R C"), (r"\bPFC\b", "P F C"), (r"\bHU\b", "H U"),
    (r"mΩ", " milliohms"), (r"(?<=\d) kHz\b", " kilohertz"), (r"(?<=\d) Hz\b", " hertz"), (r"(?<=\d) kW\b", " kilowatts"),
    (r"(?<=\d) mm\b", " millimeters"), (r"(?<=\d) µm\b", " microns"), (r"(?<=\d) µA\b", " microamps"), (r"(?<=\d) °C\b", " degrees"),
    (r"(?<=\d) K\b", " kelvin"), (r"(?<=\d) A\b", " amps"), (r"(?<=\d) V\b", " volts"), (r"(?<=\d) W\b", " watts"),
    (r"\bMINV-4000\b", "min-vee four thousand"), (r"\bMIL-STD-461\b", "mil standard 4 61"), (r"\bRS-232\b", "R S 2 32"),
    (r"\bLLC\b", "L L C"), (r"\bPIC32\b", "pick 32"), (r"\bSTM32\b", "S T M 32"), (r"\bI/O\b", "I O"), (r"\bCFM\b", "C F M"),
    (r"\bERC\b", "E R C"), (r"\bEMI\b", "E M I"), (r"\bMOSFETs\b", "moss fets"), (r"\bGaN\b", "gan"), (r"\bSynQor's\b", "sin core's"),
    (r"\bSynQor\b", "sin core"), (r"\bD-sub\b", "D sub"), (r"\bAC\b", "A C"), (r"\bDC\b", "D C"), (r"\bCAN\b", "can"),
    (r"±", "plus or minus "), (r"·", " "), (r"%", " percent"),
]


def speech(text):
    for pat, rep in SAY:
        text = re.sub(pat, rep, text)
    return re.sub(r"\s+", " ", text).strip()


def sentences(text):
    return [p.strip() for p in re.split(r"(?<=[.!?])\s+(?=[A-Z0-9])", text.strip()) if p.strip()]


def wav_path(sentence):
    key = hashlib.sha1(f"{VOICE}|{SPEED}|{speech(sentence)}".encode()).hexdigest()[:16]
    return os.path.join(CACHE, key + ".wav")


def synthesize(all_sentences, workers=4):
    os.makedirs(CACHE, exist_ok=True)
    jobs, seen = [], set()
    for sen in all_sentences:
        out = wav_path(sen)
        if out not in seen and not os.path.exists(out):
            jobs.append({"text": speech(sen), "out": out, "speed": SPEED})
        seen.add(out)
    procs = []
    for w in range(workers):
        chunk = jobs[w::workers]
        if chunk:
            jpath = os.path.join(CACHE, f"jobs_{w}.json")
            json.dump(chunk, open(jpath, "w"))
            procs.append(subprocess.Popen([TTS_PY, TTS_SCRIPT, KOKORO_DIR, jpath], env=dict(os.environ, KOKORO_VOICE=VOICE)))
    for p in procs:
        assert p.wait() == 0, "Kokoro TTS failed"
    return len(jobs)


def tts(sentence):
    with wave.open(wav_path(sentence)) as w:
        assert w.getframerate() == SR and w.getnchannels() == 1
        return np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16)


class Timing:
    """Sentence times of a script (list of (key, section, text)); lead = seconds of cover before the narration."""

    def __init__(self, script, lead=2.0):
        self.script = script
        synthesize([sen for _, _, txt in script for sen in sentences(txt)])
        audio, t = [np.zeros(int(SR * (lead + 0.5)), dtype=np.int16)], lead + 0.5
        self.st, self.items = {}, []
        for k, (key, sec, txt) in enumerate(script):
            if k:
                pad = np.zeros(int(SR * SCENE_GAP), dtype=np.int16)
                audio.append(pad)
                t += len(pad) / SR
            for sen in sentences(txt):
                a = tts(sen)
                sp = len(a) / SR
                a = np.concatenate([a, np.zeros(int(SR * GAP), dtype=np.int16)])
                self.st.setdefault(key, []).append((t, len(a) / SR, sen, sp))
                self.items.append([key, sen, t, len(a) / SR])
                audio.append(a)
                t += len(a) / SR
        audio.append(np.zeros(int(SR * 1.6), dtype=np.int16))
        self.audio = np.concatenate(audio)
        self.total = len(self.audio) / SR
        self.lead = lead

    def has(self, key):
        return key in self.st

    def s(self, key, j=0):
        st = self.st[key]
        return st[min(j, len(st) - 1)][0]

    def e(self, key, j=-1):
        t, _, _, sp = self.st[key][j]
        return t + sp

    def at(self, key, phrase, shift=0.0, frac=None):
        """Moment at which `phrase` is spoken. If the phrase is not in this cut of the script, fall back to a
        fraction of the scene's narration (frac), so the same scene code serves the short cut."""
        for t, d, sen, sp in self.st[key]:
            k = sen.find(phrase)
            if k >= 0:
                return t + sp * len(speech(sen[:k])) / max(1, len(speech(sen))) + shift
        if frac is None:                                  # short cut: spread the cues through the scene
            frac = 0.15 + 0.7 * (sum(map(ord, phrase)) % 100) / 100
        a, b = self.s(key, 0), self.e(key, -1)
        return a + (b - a) * frac + shift


if __name__ == "__main__":
    tm = Timing(FULL)
    words = sum(len(t.split()) for _, _, t in FULL)
    print(f"{words} words, {len(tm.items)} sentences, {tm.total:.1f} s")
    for key, _, _ in FULL:
        print(f"  {key:8s} {tm.s(key):7.2f} - {tm.e(key):7.2f}")
