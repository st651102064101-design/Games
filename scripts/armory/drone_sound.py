"""Cut the CC0 DJI Mini 3 field recording (Freesound 706891 HQ MP3) offline."""
import argparse
import hashlib
import subprocess
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

from catalog import MOBILE

RATE = 44100
OUTPUT = MOBILE / 'Sounds'


def build(file):
    if hashlib.sha256(file.read_bytes()).hexdigest() != '97932936647e29466e4b7bccae76613ee92abd324711c3918ccfdfb3660293cb':
        raise ValueError('Expected 706891_14079947-hq.mp3 from Freesound')
    raw = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', str(file), '-vn',
                                   '-ar', str(RATE), '-ac', '1', '-f', 'f32le', '-'])
    # Suppress room rumble and tame the upper whine on small speakers.
    source = sosfilt(butter(2, [88, 8400], 'bandpass', fs=RATE, output='sos'),
                     np.frombuffer(raw, '<f4'))

    def write(name, samples):
        samples = samples * min(.92 / np.max(np.abs(samples)), .138 / samples.std())
        wavfile.write(OUTPUT / (name + '.wav'), RATE, np.rint(samples * 32767).astype('<i2'))

    # One shared takeoff per wave. Exclude the controller click and idle time.
    rise = source[round(4.56*RATE):round(6.29*RATE)].copy()
    rise[:4410] *= np.linspace(0, 1, 4410)
    rise[-17640:] *= np.linspace(1, 0, 17640)
    write('liftoff', rise)

    # Motor coast-down only. Cut before the end-of-recording handling noise.
    fall = source[round(140.12*RATE):round(141.01*RATE)].copy()
    fall[:882] *= np.linspace(0, 1, 882)
    fall[-8820:] *= np.linspace(1, 0, 8820)
    write('spindown', fall)

    # Independent flight takes and durations prevent phase-locked beating.
    fade = np.linspace(0, np.pi/2, round(.48*RATE))
    for index, (start, duration) in enumerate([(22, 5.8), (41, 6.7), (76, 6.2)]):
        n = round(duration*RATE)
        take = source[start*RATE:start*RATE+n+len(fade)]
        loop = take[:n].copy()
        loop[:len(fade)] = take[n:]*np.cos(fade) + take[:len(fade)]*np.sin(fade)
        # Put the split on a quiet zero crossing for clean starts as well.
        cut = np.argmin(np.abs(loop[:4410]) + np.abs(np.roll(loop, 1)[:4410]))
        write(f'rotor{index}', np.roll(loop, -cut))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path)
    build(parser.parse_args().file)
