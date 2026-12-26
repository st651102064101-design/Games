"""glTF 2.0 writer for the armory. No external files and no engine dependency."""
import json
import struct
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation


def read_glb(path):
    """Read a self-contained GLB with a single JSON and BIN chunk."""
    with Path(path).open('rb') as stream:
        magic, version, length, size, kind = struct.unpack('<4sIII4s', stream.read(20))
        assert (magic, version, kind) == (b'glTF', 2, b'JSON')
        data = json.loads(stream.read(size))
        count, kind = struct.unpack('<I4s', stream.read(8))
        assert kind == b'BIN\0'
        payload = stream.read(count)
        assert len(payload) == count and stream.tell() == length and not stream.read(1)
        return data, payload


def linear(rgb):
    srgb=np.array(rgb,dtype=float)/255.
    return np.where(srgb<.04045,srgb/12.92,((srgb+.055)/1.055)**2.4)


def continuity(q):
    q=np.asarray(q,dtype=float)
    q=q/np.linalg.norm(q,axis=1,keepdims=True)
    q[1:]*=np.cumprod(np.where((q[1:]*q[:-1]).sum(axis=1)<0,-1,1))[:,None]
    return q


class File:
    def __init__(self,name,credit=None):
        self.g={'asset':{'version':'2.0','generator':'Popback / Armory'},
                'scenes':[{'name':name,'nodes':[0]}],'scene':0,
                'nodes':[], 'meshes':[], 'accessors':[], 'bufferViews':[], 'materials':[]}
        if credit:
            self.g['asset']['copyright']=credit
        self.blob=bytearray()
        self.textures={}
        self.materials={}
        self.node(name)

    def add(self,k,v):
        store=self.g.setdefault(k,[])
        store.append(v)
        return len(store)-1

    def node(self,name,parent=None,**values):
        ix=self.add('nodes',dict(name=name,**values))
        if parent is not None:
            self.g['nodes'][parent].setdefault('children',[]).append(ix)
        return ix

    def view(self,data,target=None):
        offset=len(self.blob)
        self.blob.extend(data)
        self.blob.extend(bytes(-len(self.blob)%4))
        spec=dict(buffer=0,byteOffset=offset,byteLength=len(data))
        if target:
            spec['target']=target
        return self.add('bufferViews',spec)

    def write(self,dest):
        dest=Path(dest)
        dest.parent.mkdir(parents=True,exist_ok=True)
        self.g['buffers']=[{'byteLength':len(self.blob)}]
        header=json.dumps(self.g,separators=(',',':'),allow_nan=False).encode('utf-8')
        header+=b' '*(-len(header)%4)
        with dest.open('wb') as out:
            out.write(struct.pack('<4sIII4s',b'glTF',2,28+len(header)+len(self.blob),len(header),b'JSON'))
            out.write(header)
            out.write(struct.pack('<I4s',len(self.blob),b'BIN\0'))
            out.write(self.blob)

    def accessor(self,values,dtype='<f4',bounds=False,target=None,normalized=False):
        data=np.asarray(values,dtype=dtype)
        assert data.ndim<=2 and len(data)>0 and np.isfinite(data).all()
        cols=data.size//len(data)
        a=dict(bufferView=self.view(data.tobytes(),target),
               componentType={'<f4':5126,'u1':5121,'<u2':5123,'<u4':5125}[dtype],
               count=len(data),type={1:'SCALAR',2:'VEC2',3:'VEC3',4:'VEC4',16:'MAT4'}[cols])
        if normalized:a['normalized']=True
        if bounds:
            a['min']=data.reshape(-1,cols).min(axis=0).tolist()
            a['max']=data.reshape(-1,cols).max(axis=0).tolist()
        return self.add('accessors',a)

    def texture(self,path):
        if path not in self.textures:
            f=Path(path)
            ix=self.add('images',dict(name=f.stem,bufferView=self.view(f.read_bytes()),
                                      mimeType='image/png' if f.suffix=='.png' else 'image/jpeg'))
            self.textures[path]=self.add('textures',dict(source=ix))
        return dict(index=self.textures[path])

    def material(self,name,rgb,metal,rough,texture=None,normal=None,glow=False,alpha=1,sided=False):
        if name not in self.materials:
            base=dict(baseColorFactor=list(rgb)+[alpha],metallicFactor=metal,roughnessFactor=rough)
            if texture:base['baseColorTexture']=self.texture(texture)
            mat=dict(name=name,pbrMetallicRoughness=base,doubleSided=sided)
            if normal:mat['normalTexture']=dict(scale=.75,**self.texture(normal))
            if glow:mat['emissiveFactor']=list(rgb)
            if alpha<1:mat['alphaMode']='BLEND'
            self.materials[name]=self.add('materials',mat)
        return self.materials[name]

    def primitive(self,v,n,faces,material,uv=None,color=None,tangent=None,joints=None,weight=None):
        tri=np.array(faces).reshape(-1,3)
        assert tri.min()>=0 and tri.max()<len(v)
        keep=np.all(tri!=np.roll(tri,1,axis=1),axis=1)
        tri=tri[keep]
        n=np.array(n,dtype=float)
        n[np.linalg.norm(n,axis=1)<.0001]=(0,1,0)
        n/=np.linalg.norm(n,axis=1,keepdims=True)
        def attribute(a,dt='<f4',normalized=False,bounds=False):
            assert len(a)==len(v)
            return self.accessor(a,dt,target=34962,normalized=normalized,bounds=bounds)
        attr=dict(POSITION=attribute(v,bounds=True),NORMAL=attribute(n))
        if uv is not None:attr['TEXCOORD_0']=attribute(uv)
        if color is not None:
            rgba=np.column_stack((color,np.ones(len(v)))) if color.shape[1]==3 else color
            attr['COLOR_0']=attribute(np.rint(np.clip(rgba,0,1)*255),'u1',True)
        if tangent is not None:
            tangent=tangent.copy()
            tangent[:,:3]/=np.linalg.norm(tangent[:,:3],axis=1,keepdims=True)
            attr['TANGENT']=attribute(tangent)
        if joints is not None:
            weight=weight.copy()
            weight[weight<1e-7]=0
            weight/=weight.sum(axis=1,keepdims=True)
            attr['JOINTS_0']=attribute(np.where(weight==0,0,joints),'u1')
            attr['WEIGHTS_0']=attribute(weight)
        return dict(attributes=attr,indices=self.accessor(tri.ravel(),'<u2' if len(v)<65536 else '<u4',
                                                          target=34963),material=material)

    def mesh(self,name,primitives,parent=0,**values):
        mesh=self.add('meshes',dict(name=name,primitives=primitives))
        return self.node(name,parent,mesh=mesh,**values)

    def take(self,name,times):
        self.times=self.accessor(times,bounds=True)
        self.animation=dict(name=name,samplers=[],channels=[])
        self.add('animations',self.animation)

    def track(self,node,path,values,interpolation='LINEAR'):
        if path=='rotation':values=continuity(values)
        out=self.accessor(values)
        assert self.g['accessors'][out]['count']==self.g['accessors'][self.times]['count']
        s=self.animation['samplers']
        self.animation['channels'].append(dict(sampler=len(s),target=dict(node=node,path=path)))
        s.append(dict(input=self.times,output=out,interpolation=interpolation))

    def move(self,node,translation=None,angle=None):
        if translation is not None:self.track(node,'translation',translation)
        if angle is not None:self.track(node,'rotation',Rotation.from_euler('xyz',angle).as_quat())
