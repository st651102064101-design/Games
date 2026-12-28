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
    drones = {'liftoff', 'spindown', 'rotor0', 'rotor1', 'rotor2'}
    for path in names(SOUNDS, 'wav', shots | reloads | drones):
        with wave.open(str(path), 'rb') as wav:
            assert (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) == (44100, 1, 2), path
            pcm = wav.readframes(wav.getnframes())
            assert len(pcm) == wav.getnframes()*2 and pcm not in seen, path
            seen.add(pcm)
            level = np.abs(np.frombuffer(pcm, '<i2').astype(float)) / 32768.
            assert .12 < level.max() < .95, path
            if path.stem in shots:
                assert level[:int(.04*44100)].max() > .06, path
            if path.stem in drones:
                assert len(pcm) < 1_000_000 and max(level[0], level[-1]) < .01, path
                if path.stem.startswith('rotor'):
                    assert 5 < len(level)/44100 < 9, path
                    assert min(np.mean(p) for p in np.array_split(level, 64)) > .04, path
    credits = (MOBILE / 'SOUND_CREDITS.txt').read_text()
    assert 'DrinkingPeter/sounds/706891/' in credits
    for line in (HERE / 'sources.tsv').read_text().splitlines():
        _, title, author, url, terms = line.split('\t')
        assert all(s in credits for s in [title, author, url, terms]), url
    print(f'{len(shots)} reports, {len(reloads)} reloads, {len(drones)} drone cues and source credits verified')


def minigun():
    folder = MOBILE / 'Minigun'
    for path in names(folder, 'jpg', {'base1', 'normal1', 'base2', 'normal2', 'orm2'}):
        with Image.open(path) as img:
            assert img.size == ((2048, 2048) if path.stem in ('base2', 'normal2') else (1024, 1024)), path
            img.verify()
    for path in names(folder, 'wav', {'spin', 'burst', 'brake'}):
        with wave.open(str(path), 'rb') as wav:
            assert (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) == (44100, 1, 2)
            samples = np.frombuffer(wav.readframes(wav.getnframes()), '<i2').astype(float)/32768
            assert samples.nbytes/4 < 1_000_000 and .12 < np.max(abs(samples)) < .9
            assert abs(samples[0]-samples[-1]) < .025, path
            if path.stem == 'burst':
                assert 3 < len(samples)/44100 < 6
                assert min(np.std(part) for part in np.array_split(samples, 36)) > .07
    with (folder / 'm134.rig').open('rb') as stream:
        magic, nj, nparts, body, rotor = struct.unpack('<4s4I', stream.read(20))
        assert (magic, nj, nparts, body, rotor) == (b'PBR2', 60, 2, 54, 55)
        pivots = np.frombuffer(stream.read(nj*12), '<f4').reshape(-1, 3)
        assert np.isfinite(pivots).all() and np.linalg.norm(pivots[rotor, :2]) < .001
        for i in range(nparts):
            mat, n, nt = struct.unpack('<3I', stream.read(12))
            raw = np.frombuffer(stream.read(n*68), 'u1').reshape(n, 68)
            geo = raw[:, :48].copy().view('<f4')
            indices = np.frombuffer(stream.read(nt*2), '<u2')
            assert nt % 3 == 0 and indices.max() < n < 65536 and mat == i+1
            assert np.isfinite(geo).all()
            for k in (3, 6):
                assert np.allclose(np.linalg.norm(geo[:, k:k+3], axis=1), 1, atol=.001)
            weights = raw[:, 52:].copy().view('<f4')
            assert (weights >= 0).all() and np.allclose(weights.sum(axis=1), 1)
            used = np.unique(raw[:, 48:52][weights > 0])
            assert len(used) <= 56
            assert np.array_equal(used, np.arange(body, nj) if i else np.arange(body))
            if i:
                assert abs(-geo[:, 2].min()-float(GUNS[33]['muzzle'])) < .005
        for clip, frames in enumerate((100, 78, 40, 68, 33, 17, 40, 174, 290, 38)):
            assert struct.unpack('<I', stream.read(4))[0] == frames
            motion = np.frombuffer(stream.read(nj*frames*32), '<f4').reshape(frames, nj, 8)
            assert np.isfinite(motion).all() and (motion[:, :, 7] > 0).all()
            assert np.allclose(np.linalg.norm(motion[:, :, :4], axis=2), 1, atol=.001)
            if clip in (4, 5, 6):
                from scipy.spatial.transform import Rotation
                a, b = [Rotation.from_quat(motion[:, k, :4]) for k in (body, rotor)]
                turn = a.inv()*b
                increments = (turn[:-1].inv()*turn[1:]).as_rotvec()[:, 2]
                assert increments.min() > -.001 and abs(increments.sum()-2*np.pi) < .001
            if clip == 7:
                assert np.ptp(motion[:, -1, 4]) > .20, 'No belt movement during reload'
        assert not stream.read(1)
    assert '1Matzh' in (MOBILE/'NOTICE.txt').read_text() and 'spiritseth' in (MOBILE/'NOTICE.txt').read_text()
    assert '34086' in (MOBILE/'SOUND_CREDITS.txt').read_text()
    print('M134: 2 skin batches, 60 joints, 10 clips, rotor direction, belt and 3 burst cues verified')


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
    for path in names(ARMORY, 'pbw', {g['id'] for g in GUNS if g['action'] not in ('rig', 'rotary')}):
        mesh(path)
    for path in names(EFFECTS, 'pbw', {'tracer', 'flare0', 'flare1', 'flare2', 'case0', 'case1', 'case2'}):
        mesh(path)
    minigun()
    motion()
    print(f'{len(GUNS)} previews, mobile meshes, 7 effects and motion bank verified')
    audio()
    for path in args.builds:
        packaged(path)


if __name__ == '__main__':
    main()
