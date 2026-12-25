"""Build the shared iOS / GLES skinned sidearm from JUST's AnimatedPistol.glb.
Usage: python3 scripts/pack-pistol.py /path/to/animatedpistol.glb
Requires numpy, scipy and ffmpeg. Only reads the embedded buffers.
"""
import json
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

out = Path(__file__).resolve().parents[1] / "ios/Popback/Resources/Sidearm"
out.mkdir(exist_ok=True)
with open(sys.argv[1], 'rb') as f:
    magic, version, _, length, chunk = struct.unpack('<4sIII4s', f.read(20))
    assert (magic, version, chunk) == (b'glTF', 2, b'JSON')
    g = json.loads(f.read(length))
    size, kind = struct.unpack('<I4s', f.read(8))
    assert kind == b'BIN\x00' and 'd52bd01ee951440294a73c40c830a541' in g['asset']['extras']['source']
    buf = f.read(size)


def data(index):
    a = g['accessors'][index]
    view = g['bufferViews'][a['bufferView']]
    assert 'sparse' not in a
    dtype = {5126: '<f4', 5125: '<u4', 5123: '<u2', 5121: 'u1'}[a['componentType']]
    width = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4, 'VEC2': 2, 'MAT4': 16}[a['type']]
    assert view.get('byteStride', width*np.dtype(dtype).itemsize) == width*np.dtype(dtype).itemsize
    return np.frombuffer(buf, dtype, a['count']*width, view.get('byteOffset', 0)
                         + a.get('byteOffset', 0)).reshape(-1, width)


# Offline texture transcode. Keep tiling UVs (some slide islands cross u=1).
for material, scale in enumerate([512, 1024, 1024, 2048], 1):
    mat = g['materials'][material]
    for role, ref in [('base', mat['pbrMetallicRoughness']['baseColorTexture']),
                      ('normal', mat['normalTexture'])]:
        image = g['images'][g['textures'][ref['index']]['source']]
        view = g['bufferViews'][image['bufferView']]
        offset = view['byteOffset']
        target = out / f'{role}{material}.jpg'
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', 'pipe:0', '-vf',
                        f'scale={scale}:-2:flags=lanczos', '-frames:v', '1',
                        '-pix_fmt', 'yuvj444p', '-q:v', '2', str(target)],
                       input=buf[offset:offset+view['byteLength']], check=True)

nodes = g['nodes']
skin = g['skins'][0]
inverse = data(skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
clips = {a['name']: a for a in g['animations']}


def sample(clip, time):
    pose = [node.copy() for node in nodes]
    for c in clip['channels']:
        sampler = clip['samplers'][c['sampler']]
        assert sampler['interpolation'] == 'LINEAR'
        times = data(sampler['input'])[:, 0]
        keys = data(sampler['output'])
        path = c['target']['path']
        i = min(times.searchsorted(time), len(times)-1)
        if i == 0:
            value = keys[0]
        else:
            u = np.clip((time-times[i-1])/(times[i]-times[i-1]), 0, 1)
            a, b = keys[i-1], keys[i]
            if path == 'rotation' and a @ b < 0:
                b = -b
            value = a*(1-u) + b*u
        pose[c['target']['node']][path] = value
    world = np.empty((len(nodes), 4, 4))

    def visit(i, parent):
        node = pose[i]
        m = np.eye(4)
        if 'matrix' in node:
            m = np.array(node['matrix']).reshape(4, 4).T
        else:
            rot = Rotation.from_quat(node.get('rotation', [0, 0, 0, 1]))
            m[:3, :3] = rot.as_matrix() * node.get('scale', [1, 1, 1])
            m[:3, 3] = node.get('translation', [0, 0, 0])
        world[i] = parent @ m
        for child in node.get('children', []):
            visit(child, world[i])

    visit(g['scenes'][0]['nodes'][0], np.eye(4))
    return world[skin['joints']] @ inverse


# Origin at the top of the rear iron sight. Local -Z points down the barrel.
# Rebase *before* extracting rigid transforms to avoid distorting wrist offsets.
bind = np.diag([-5., 5., -5., 1.])
bind[:3, 3] = -bind[:3, :3] @ [-.005125, 1.65701, .300]
slide, frame = 78, 77
assert nodes[skin['joints'][slide]]['name'] == 'Up_78'
view = bind @ np.linalg.inv(sample(clips['Idle'], 0)[slide])
parts = [m['primitives'][0] for m in g['meshes'] if 'JOINTS_0' in m['primitives'][0]['attributes']]
used = set()
for part in parts:
    a = part['attributes']
    used.update(data(a['JOINTS_0'])[data(a['WEIGHTS_0']) > 0])
ids = sorted(used)
assert len(ids) <= 56 and len(parts) == 7
lookup = np.zeros(len(inverse), dtype='u1')
lookup[ids] = np.arange(len(ids))

# Compact 68-byte vertices: position, normal, tangent, uv, indices and weights.
# Store the joint pivots so a rotation interpolates about the joint, not the eye.
pivots = (bind @ np.linalg.inv(inverse[ids]))[:, :3, 3]
order = ['Idle', 'Take', 'RunStart', 'Run', 'RunEnd', 'Shoot', 'Reload', 'Hide']
with (out/'pistol.rig').open('wb') as file:
    def header(*values):
        file.write(struct.pack('<'+'I'*len(values), *values))

    file.write(b'PBR1')
    header(len(ids), len(parts), lookup[slide], lookup[frame])
    file.write(pivots.astype('<f4').tobytes())
    for part in parts:
        a = part['attributes']
        p = data(a['POSITION']) @ bind[:3, :3] + bind[:3, 3]
        n = data(a['NORMAL']) * [-1, 1, -1]
        tangent = data(a['TANGENT']) * [-1, 1, -1, 1]
        uv = data(a['TEXCOORD_0'])
        joints = lookup[data(a['JOINTS_0'])]
        weight = data(a['WEIGHTS_0'])
        indices = data(part['indices'])
        assert indices.max() < len(p) < 65536 and len(indices) % 3 == 0
        header(part['material'], len(p), len(indices))
        values = np.hstack((p, n, tangent, uv)).astype('<f4')
        file.write(np.hstack((values.view('u1'), joints, weight.astype('<f4').view('u1'))).tobytes())
        file.write(indices.astype('<u2').tobytes())
    for name in order:
        clip = clips[name]
        duration = max(data(s['input'])[-1, 0] for s in clip['samplers'])
        count = round(float(duration)*24)+1
        header(count)
        for t in np.linspace(0, duration, count):
            m = view @ sample(clip, t)[ids] @ np.linalg.inv(bind)
            q = Rotation.from_matrix(m[:, :3, :3]).as_quat()
            pos = (m[:, :3, :3] @ pivots[:, :, None])[:, :, 0] + m[:, :3, 3]
            scale = np.cbrt(np.linalg.det(m[:, :3, :3]))
            assert 0.95 < scale.min() and scale.max() < 1.05
            file.write(np.column_stack((q, pos, scale)).astype('<f4').tobytes())
        print(name, count, 'frames')
print(len(ids), 'joints', sum(f.stat().st_size for f in out.iterdir()), 'bytes')
