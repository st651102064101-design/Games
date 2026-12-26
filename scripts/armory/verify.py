"""Verify shipping meshes, animation, audio and resource parity in packaged builds."""
import argparse
import struct
import wave
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

from catalog import GUNS, HERE, MOBILE
from motion import CHANNELS, RATE, duration

ARMORY = MOBILE / 'Armory'
EFFECTS = MOBILE / 'Effects'
SOUNDS = MOBILE / 'Sounds'


def names(folder, extension, expected):
    paths = sorted(folder.glob('*.' + extension))
    actual = {file.stem for file in paths}
    assert actual == expected, (folder, actual ^ expected)
    return paths


def mesh(path):
    with path.open('rb') as src:
        batches, = struct.unpack('<I', src.read(4))
        assert 1 <= batches <= 128, path
        for _ in range(batches):
            vertices, indices = struct.unpack('<II', src.read(8))
            assert 0 < vertices < 65536 and indices > 0 and indices % 3 == 0, path
            data = np.frombuffer(src.read(vertices*18), 'u1').reshape(vertices, 18)
            normals = data[:, 6:9].view('i1') / 127.
            assert np.allclose(np.linalg.norm(normals, axis=1), 1, atol=.008), path
            assert set(np.unique(data[:, 12])) <= {0, 1, 2, 3, 4, 5, 36, 37, 38, 39}, path
            assert set(np.unique(data[:, 13])) <= set(range(5, 11)), path
            index = np.frombuffer(src.read(indices*2), '<u2')
            assert index.size == indices and index.max() < vertices, path
        assert not src.read(1), path


def motion():
    with (MOBILE / 'motion.pba').open('rb') as bank:
        assert struct.unpack('<4sIII', bank.read(16)) == (b'PBA1', CHANNELS, len(GUNS), 5)
        for gun in GUNS:
            for clip in range(5):
                frames, seconds = struct.unpack('<If', bank.read(8))
                length = duration(gun, clip)
                assert abs(seconds-length) < 1e-5 and frames == round(RATE*length)+1, gun['name']
                samples = np.frombuffer(bank.read(frames*CHANNELS*4), '<f4')
                assert samples.size == frames*CHANNELS and np.isfinite(samples).all(), gun['name']
        assert not bank.read(1)


def audio():
    shots = {g['report']+str(v) for g in GUNS for v in (0, 1)}
    reloads = {'load_'+g['handling'] for g in GUNS if g['group'] != '7'}
    assert len(shots) == 2*len(GUNS)
    seen = set()
    for path in names(SOUNDS, 'wav', shots | reloads):
        with wave.open(str(path), 'rb') as wav:
            assert (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) == (44100, 1, 2), path
            pcm = wav.readframes(wav.getnframes())
            assert len(pcm) == wav.getnframes()*2 and pcm not in seen, path
            seen.add(pcm)
            level = np.abs(np.frombuffer(pcm, '<i2').astype(float)) / 32768.
            assert .12 < level.max() < .95, path
            if path.stem in shots:
                assert level[:int(.04*44100)].max() > .06, path
    credits = (MOBILE / 'SOUND_CREDITS.txt').read_text()
    for line in (HERE / 'sources.tsv').read_text().splitlines():
        _, title, author, url, terms = line.split('\t')
        assert all(s in credits for s in [title, author, url, terms]), url
    print(f'{len(shots)} reports, {len(reloads)} reloads and source credits verified')


def packaged(file):
    with zipfile.ZipFile(file) as archive:
        prefixes = {'.zip': 'Popback/Resources/', '.ipa': 'Payload/Popback.app/', '.apk': 'assets/'}
        prefix = prefixes[file.suffix] + 'Sidearm/'
        actual = [n[len(prefix):] for n in archive.namelist() if n.startswith(prefix) and not n.endswith('/')]
        expected = {str(f.relative_to(MOBILE)) for f in MOBILE.rglob('*')
                    if f.is_file() and not f.name.startswith('.')}
        assert len(actual) == len(expected) and set(actual) == expected, (file, set(actual) ^ expected)
        for key in expected:
            assert archive.read(prefix+key) == (MOBILE / key).read_bytes(), key
        forbidden = {'test-pose.jpg', 'test-table.jpg', 'test-room.png', 'table.jpg', 'player.jpg'}
        assert not forbidden.intersection(Path(n).name for n in archive.namelist())
        assert archive.testzip() is None, file
        print(f'{file.name} matches all {len(expected)} shared resources')


def main():
    if not __debug__:
        raise SystemExit('Run with assertions enabled')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('builds', nargs='*', type=Path, help='APK, local IPA or iOS source archive')
    args = parser.parse_args()
    with Image.open(MOBILE / 'range.jpg') as bg:
        assert bg.format == 'JPEG' and bg.size == (2304, 1382)
        bg.verify()
    for path in names(ARMORY, 'png', {g['id'] for g in GUNS}):
        with Image.open(path) as img:
            assert img.size == (760, 328) and 'A' in img.getbands(), path
            img.verify()
    for path in names(ARMORY, 'pbw', {g['id'] for g in GUNS if g['action'] != 'rig'}):
        mesh(path)
    for path in names(EFFECTS, 'pbw', {'tracer', 'flare0', 'flare1', 'flare2', 'case0', 'case1', 'case2'}):
        mesh(path)
    motion()
    print(f'{len(GUNS)} previews, mobile meshes, 7 effects and motion bank verified')
    audio()
    for path in args.builds:
        packaged(path)


if __name__ == '__main__':
    main()
