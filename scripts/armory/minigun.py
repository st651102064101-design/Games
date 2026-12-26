"""Bake the two supplied M134 glTFs for Popback. See README.md for usage.

Keep source attribution in NOTICE.txt and in the exported glTF metadata.
The skinned mesh is a viewmodel only. No background, camera feed or
unweighted control bones are stored in the mobile data.
"""
import argparse
import io
from pathlib import Path
import struct
import tempfile

import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation

from catalog import HERE, MOBILE, GUNS
from glb import File, read_glb

DEST = MOBILE / 'Minigun'
STATIC = HERE / 'M134.glb'
CLIPS = ('Idle', 'Equip', 'Walk', 'Sprint', 'Fire_Start', 'Fire_Loop', 'Fire_Stop',
         'Reload', 'Inspect', 'Unequip')
BODY, ROTOR = 1053, 1054


class Source:
    def __init__(self, file, model):
        self.g, self.buffer = read_glb(file)
        self.info = self.g['asset']['extras']
        assert self.info['source'].endswith(model) and self.info['license'].startswith('CC-BY-4.0')
        self.nodes = self.g['nodes']

    def data(self, index):
        a = self.g['accessors'][index]
        view = self.g['bufferViews'][a['bufferView']]
        dtype = {5126: '<f4', 5125: '<u4', 5123: '<u2', 5121: 'u1'}[a['componentType']]
        width = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4, 'VEC2': 2, 'MAT4': 16}[a['type']]
        stride = width * np.dtype(dtype).itemsize
        assert view.get('byteStride', stride) == stride and 'sparse' not in a
        return np.frombuffer(self.buffer, dtype, a['count'] * width, view.get('byteOffset', 0)
                             + a.get('byteOffset', 0)).reshape(-1, width)

    def maps(self, folder, index, size, orm=False, orm_size=None):
        m = self.g['materials'][index]
        pbr = m['pbrMetallicRoughness']
        refs = {'base': pbr['baseColorTexture'], 'normal': m['normalTexture']}
        if orm:
            refs['orm'] = pbr['metallicRoughnessTexture']
        result = {}
        for key, ref in refs.items():
            image = self.g['images'][self.g['textures'][ref['index']]['source']]
            view = self.g['bufferViews'][image['bufferView']]
            offset = view['byteOffset']
            stream = io.BytesIO(self.buffer[offset:offset+view['byteLength']])
            target = folder / f'{key}{index+1}.jpg'
            with Image.open(stream) as img:
                limit = orm_size if key == 'orm' and orm_size else size
                img.thumbnail((limit, limit), Image.Resampling.LANCZOS)
                img.convert('RGB').save(target, quality=92, subsampling=0, optimize=True)
            result[key] = target
        return result


def product(file):
    """Re-orient the full-length model and animate the barrel group about its axis."""
    src = Source(file, '4644c2023d2f4fd1b4abeced5862326d')
    item = GUNS[33]
    assert item['swift'] == 'mini'
    credit = '{title} / {author} / {license} / {source} / Popback adaptation'.format(**src.info)
    f = File(item['name'], credit)
    body = f.node('Receiver', 0)
    rotor = f.node('Barrels', body)
    meshes = {body: [], rotor: []}
    with tempfile.TemporaryDirectory() as tmp:
        for i, material in enumerate(src.g['materials']):
            maps = src.maps(Path(tmp), i, 1024, True)
            mid = f.material(material['name'], [1]*3, 1., 1., maps['base'], maps['normal'], sided=True)
            mat = f.g['materials'][mid]
            mat['occlusionTexture'] = mat['pbrMetallicRoughness']['metallicRoughnessTexture'] = f.texture(maps['orm'])

    def visit(index, parent):
        node = src.nodes[index]
        transform = parent @ np.array(node.get('matrix', np.eye(4))).reshape(4, 4).T
        if 'mesh' in node:
            part = src.g['meshes'][node['mesh']]['primitives'][0]
            attrs = part['attributes']
            r = transform[:3, :3]
            v = src.data(attrs['POSITION']) @ r.T + transform[:3, 3]
            n = src.data(attrs['NORMAL']) @ np.linalg.inv(r)
            t = src.data(attrs['TANGENT']).copy()
            t[:, :3] = t[:, :3] @ r.T
            pieces = meshes[rotor if node['mesh'] in (0, 1, 2, 3, 4, 5, 46, 47) else body]
            pieces.append(f.primitive(v, n, src.data(part['indices']), part['material'],
                                      uv=src.data(attrs['TEXCOORD_0']), tangent=t))
        for child in node.get('children', []):
            visit(child, transform)

    visit(0, np.diag([-1., 1., -1., 1.]))
    for parent, pieces in meshes.items():
        f.mesh('Housing' if parent == body else 'Barrel cluster', pieces, parent)
    for take, seconds in [('Idle', 3.3), ('Fire_Start', 0.36), ('Fire_Loop', 16/60), ('Fire_Stop', 0.54)]:
        t = np.linspace(0, seconds, round(seconds*60)+1)
        u = t / seconds
        turns = {'Idle': 0*u, 'Fire_Start': u**2, 'Fire_Loop': u, 'Fire_Stop': 1-(1-u)**2}[take]
        f.take(take, t)
        f.move(rotor, angle=np.column_stack((t*0, t*0, turns*2*np.pi)))
    f.write(STATIC)


class Animation(Source):
    def __init__(self, file):
        super().__init__(file, 'be0238198a6742faaac6055dd24ef90e')
        skin = self.g['skins'][0]
        self.inverse = self.data(skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        self.parts = [p for m in self.g['meshes'] for p in m['primitives'] if 'JOINTS_0' in p['attributes']]
        self.ids = []
        for part in self.parts:
            a = part['attributes']
            used = np.unique(self.data(a['JOINTS_0'])[self.data(a['WEIGHTS_0']) > 0])
            self.ids.extend(map(int, used))
        assert len(set(self.ids)) == len(self.ids) == 60 and self.ids[54:56] == [BODY, ROTOR]
        self.joints = [skin['joints'][i] for i in self.ids]
        self.parent = {c: i for i, n in enumerate(self.nodes) for c in n.get('children', [])}
        self.used = set()
        for node in self.joints:
            while node is not None:
                self.used.add(node)
                node = self.parent.get(node)
        self.clips = {a['name'].removeprefix('rig|'): a for a in self.g['animations']}
        assert set(self.clips) == set(CLIPS)

    def matrices(self, name):
        """Evaluate the ancestor chains, retaining 60 Hz for the fast rotor."""
        clip = self.clips[name]
        duration = max(self.data(s['input'])[-1, 0] for s in clip['samplers'])
        rate = 60 if name.startswith('Fire_') else 30
        times = np.linspace(0, duration, round(float(duration)*rate)+1)
        pose = {i: self.nodes[i].copy() for i in self.used}
        for c in clip['channels']:
            i = c['target']['node']
            if i not in self.used:
                continue
            s = clip['samplers'][c['sampler']]
            path = c['target']['path']
            assert s['interpolation'] == 'LINEAR'
            stamps, values = self.data(s['input'])[:, 0], self.data(s['output'])
            end = np.minimum(stamps.searchsorted(times), len(stamps)-1)
            start = np.maximum(end-1, 0)
            f = np.clip((times-stamps[start])/np.maximum(stamps[end]-stamps[start], 1e-8), 0, 1)
            a, b = values[start], values[end]
            if path == 'rotation':
                b[(a*b).sum(-1) < 0] *= -1
            pose[i][path] = a + (b-a)*f[:, None]
        world = {}

        def absolute(i):
            if i not in world:
                node = pose[i]
                if 'matrix' in node:
                    m = np.array(node['matrix']).reshape(4, 4).T
                else:
                    m = np.broadcast_to(np.eye(4), (len(times), 4, 4)).copy()
                    rot = Rotation.from_quat(node.get('rotation', [0, 0, 0, 1]))
                    m[:, :3, :3] = rot.as_matrix()*np.array(node.get('scale', [1]*3)).reshape(-1, 1, 3)
                    m[:, :3, 3] = node.get('translation', [0, 0, 0])
                world[i] = absolute(self.parent[i]) @ m if i in self.parent else m
            return world[i]

        return np.stack([absolute(i) for i in self.joints], axis=1)

    @staticmethod
    def fit_arms(world):
        # Match the eye height and FOV of the mobile camera. Preserve
        # all finger, wrist and handle contact. Bend the upper arms back
        # from the elbows so the open shoulder edges stay behind the eye.
        for shoulder, elbow, sign in [(3, 5, -1), (28, 30, 1)]:
            start = world[:, shoulder, :3, 3]
            origin = world[:, elbow, :3, 3].copy()
            direction = start - origin
            direction /= np.linalg.norm(direction, axis=1, keepdims=True)
            wrist = world[:, elbow+2, :3, 3]
            away = origin - wrist
            away /= np.linalg.norm(away, axis=1, keepdims=True)
            target = away + [sign*.40, -.55, .48]
            target /= np.linalg.norm(target, axis=1, keepdims=True)
            q = np.column_stack((np.cross(direction, target), 1 + np.sum(direction*target, axis=1)))
            r = Rotation.from_quat(q).as_matrix()
            indices = [shoulder-1, shoulder, shoulder+1, 52 if sign < 0 else 53]
            part = world[:, indices]
            offsets = part[:, :, :3, 3] - origin[:, None, :]
            part[:, :, :3, :3] = r[:, None] @ part[:, :, :3, :3]
            part[:, :, :3, 3] = (r[:, None] @ offsets[..., None])[..., 0] + origin[:, None, :]
            part[:, :, :3, 3] += target[:, None] * np.array([.60,.48,.15,.6])[None,:,None]
            world[:, indices] = part

    def bake(self):
        DEST.mkdir(exist_ok=True)
        for i, size in enumerate((1024, 2048)):
            self.maps(DEST, i, size, orm=i == 1, orm_size=1024)
        rest = self.matrices('Idle')[0]
        # Use the receiver's coordinates with the barrel on the -Z axis.
        # Bake the initial finger stretch into the bind pose. All poses then
        # reference that fitted grip, including the separate ammo feed joints.
        base = np.diag([-2., 2., -2., 1.])
        base[:3, 3] = -base[:3, :3] @ [0.0002, 0.1112, 0]
        body = self.ids.index(BODY)
        rotor = self.ids.index(ROTOR)
        to_gun = base @ np.linalg.inv(rest[body] @ self.inverse[BODY])
        neutral = to_gun @ rest
        pivots = neutral[:, :3, 3]
        lookup = np.zeros(len(self.inverse), dtype='u1')
        lookup[self.ids] = np.arange(len(self.ids))
        with (DEST/'m134.rig').open('wb') as f:
            f.write(struct.pack('<4s4I', b'PBR2', len(self.ids), len(self.parts), body, rotor))
            f.write(pivots.astype('<f4').tobytes())
            for part in self.parts:
                a = part['attributes']
                weights = self.data(a['WEIGHTS_0'])
                joints = np.where(weights > 0, lookup[self.data(a['JOINTS_0'])], 0).astype('u1')
                skin = neutral @ self.inverse[self.ids]
                transform = np.sum(skin[joints]*weights[:, :, None, None], axis=1)
                r = transform[:, :3, :3]
                p = (r @ self.data(a['POSITION'])[:, :, None])[:, :, 0] + transform[:, :3, 3]
                n = (np.linalg.inv(r).transpose(0, 2, 1) @ self.data(a['NORMAL'])[:, :, None])[:, :, 0]
                n /= np.linalg.norm(n, axis=1, keepdims=True)
                t = self.data(a['TANGENT']).copy()
                t[:, :3] = (r @ t[:, :3, None])[:, :, 0]
                t[:, :3] /= np.linalg.norm(t[:, :3], axis=1, keepdims=True)
                indices = self.data(part['indices'])
                if part['material'] == 0:
                    # Remove the original open neck and shoulder caps,
                    # invisible from the first-person camera.
                    bind = self.data(a['POSITION'])
                    trimmed = bind[:, 1] < 1.352
                    tri = indices.reshape(-1, 3)
                    indices = tri[trimmed[tri].all(axis=1)].reshape(-1)
                assert indices.max() < len(p) < 65536 and len(indices) % 3 == 0
                f.write(struct.pack('<3I', part['material']+1, len(p), len(indices)))
                values = np.hstack((p, n, t, self.data(a['TEXCOORD_0']))).astype('<f4')
                f.write(np.hstack((values.view('u1'), joints, weights.view('u1'))).tobytes())
                f.write(indices.astype('<u2').tobytes())
            for name in CLIPS:
                world = to_gun @ self.matrices(name)
                self.fit_arms(world)
                m = world @ np.linalg.inv(neutral)
                if name == 'Fire_Stop':
                    # The source brake rewinds. Mirror just the relative
                    # barrel angle so momentum carries through the release.
                    m[:, rotor] = m[:, body] @ np.linalg.inv(m[:, rotor]) @ m[:, body]
                r = m[:, :, :3, :3].reshape(-1, 3, 3)
                scale = np.cbrt(np.linalg.det(r))
                assert 0 < scale.min() and np.isfinite(r).all()
                q = Rotation.from_matrix(r).as_quat()
                pos = world[:, :, :3, 3].reshape(-1, 3)
                f.write(struct.pack('<I', len(m)))
                f.write(np.column_stack((q, pos, scale)).astype('<f4').tobytes())
                print(name, len(m), 'samples')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('product', type=Path)
    parser.add_argument('animated', type=Path)
    args = parser.parse_args()
    product(args.product)
    Animation(args.animated).bake()
