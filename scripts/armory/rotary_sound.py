"""Build the in-game M134 burst from the user-supplied 34086 MP3.

Keep these files with the game. The standalone armory export uses only
the separately credited CC0 single-shot edits from Sounds/mini[01].wav.
"""
import argparse
from pathlib import Path
import subprocess

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

from catalog import MOBILE

RATE = 44100
OUTPUT = MOBILE / 'Minigun'


def build(file):
    decoded = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', str(file), '-vn',
                                       '-ar', str(RATE), '-ac', '1', '-f', 'f32le', '-'])
    source = np.frombuffer(decoded, '<f4').astype(float)
    assert 32.6 < len(source)/RATE < 32.9, 'Expected Minigun Burst Audio 34086'
    source = sosfilt(butter(2, 61, 'highpass', fs=RATE, output='sos'), source)

    def section(at, duration):
        first = round(at*RATE)
        return source[first:first+round(RATE*duration)].copy()

    def ramp(seconds):
        return np.sin(np.linspace(0, np.pi/2, round(RATE*seconds)))**2

    def write(key, data):
        assert len(data)*2 < 1_000_000 and np.max(np.abs(data)) < .89
        wavfile.write(OUTPUT/(key+'.wav'), RATE, np.rint(data*32767).astype('<i2'))

    OUTPUT.mkdir(exist_ok=True)
    # Lead with the motor and a short report. No second shot is queued.
    start = section(.634, .125)*.28
    start += section(1.037, .125)*.32
    start[:88] *= np.linspace(0, 1, 88)
    start[-len(ramp(.043)):] *= ramp(.043)[::-1]
    write('spin', start)

    # Constant-power join. Move the seam away from the attack and join
    # the final sample to the first at a quiet sign crossing.
    body = section(4.2, 3.76)
    fade = np.sqrt(ramp(.16))
    tail = body[-len(fade):]
    body = body[:-len(fade)]
    body[:len(fade)] = body[:len(fade)]*fade + tail*fade[::-1]
    cut = np.argmin(np.abs(body[8000:12000])+np.abs(body[7999:11999]))+8000
    body = np.roll(body, -cut)
    write('burst', .34*body)

    # A short release retains the original motor brake. The remaining
    # seconds of the source are never queued on a tap or after a pause.
    brake = section(31.497, .54)*.47
    brake[:88] *= np.linspace(0, 1, 88)
    brake *= np.linspace(1, .38, len(brake))
    brake[-len(ramp(.19)):] *= ramp(.19)[::-1]
    write('brake', brake)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path)
    build(parser.parse_args().file)
