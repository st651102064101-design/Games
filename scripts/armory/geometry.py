"""Original Popback meshes. Right-handed camera coordinates: +Y up, -Z forward.
The same authored surfaces feed the offline portrait camera, the mobile rendering
paths and the optional glTF export. Units are relative to the viewmodel rig.
"""
from collections import defaultdict
from math import pi, sin, cos, sqrt
from pathlib import Path
import csv
import struct
import numpy as np
from catalog import MOBILE

# The grays deliberately differ in temperature. Values are display sRGB.
# name : base, metalness, roughness, material id used by the mobile shaders
PALETTE = {
    'void':      ('101419',.18,.66,5),
    'black':     ('262a2f',.63,.43,5),
    'rubber':    ('313439',.04,.77,6),
    'polymer':   ('383b41',.14,.64,6),
    'carbon':    ('303339',.24,.55,6),
    'blue':      ('32373b',.82,.37,5),
    'steel':     ('484a50',.82,.35,5),
    'rim':       ('818487',.91,.33,5),
    'titanium':  ('aaa9a3',.83,.34,5),
    'chrome':    ('c2bfb4',.94,.23,5),
    'brass':     ('c49d54',.84,.29,5),
    'copper':    ('9d5637',.79,.35,5),
    'walnut':    ('65301b',.03,.53,7),
    'rose':      ('884226',.04,.49,7),
    'darkwood':  ('562919',.03,.44,7),
    'ivory':     ('b5ae91',.15,.50,6),
    'sand':      ('a28a61',.23,.56,6),
    'earth':     ('70614b',.21,.63,6),
    'olive':     ('4d5239',.26,.55,6),
    'army':      ('404633',.10,.68,6),
    'canvas':    ('4b5343',.02,.85,6),
    'red':       ('a62c21',.28,.47,6),
    'white':     ('dcd4b9',.10,.73,6),
    'orange':    ('ec9434',.19,.48,6),
    'amber':     ('ffc260',.05,.31,3),
    'lens':      ('16313c',.83,.16,5),
    'gunmap':    ('55595f',.48,.39,5)
}
X,Y,Z = (1,0,0),(0,1,0),(0,0,1)


def unit(v):
    return v/np.linalg.norm(v)


def basis(axis):
    w = unit(np.asarray(axis,dtype=float))
    u = unit(np.cross(Y if abs(w[1])<.98 else Z,w))
    return np.array([u,np.cross(w,u),w]).T


def rot(axis,a):
    x,y,z = unit(np.asarray(axis,dtype=float))
    k = np.array([[0,-z,y],[z,0,-x],[-y,x,0]])
    return np.eye(3)+sin(a)*k+(1-cos(a))*k@k


class Model:
    """Flat triangles with explicit corner normals. A joint owns each surface."""
    def __init__(self, item=None, mobile=False):
        self.item=item
        self.mobile=mobile
        self.batches=defaultdict(lambda:[[],[],[],[]])

    def add(self, material, vertices, normals, faces, joint=0, uv=None):
        points,n,tri,t=self.batches[(joint,material)]
        start=len(points)
        points.extend(vertices)
        n.extend(normals)
        tri.extend(tuple(start+i for i in face) for face in faces)
        if uv is not None: t.extend(uv)

    def profile(self,mat,coords,width,x=0,b=.006,j=0,plane='side',transform=None):
        """Chamfered extrusion along x with local outline (z,y), or the top/front."""
        outline=np.array(coords,dtype=float)
        area=np.sum(outline[:,0]*np.roll(outline[:,1],-1)-outline[:,1]*np.roll(outline[:,0],-1))
        if area>0: outline=outline[::-1]
        segment=np.roll(outline,-1,axis=0)-outline
        lengths=np.linalg.norm(segment,axis=1)
        assert min(lengths)>0
        vectors=segment/lengths[:,None]
        outward=np.column_stack([-vectors[:,1],vectors[:,0]])
        adj=np.roll(outward,1,axis=0)
        bevel=min(b,width*.42,min(lengths)*.34)
        inset=outline-(outward+adj)*bevel/np.maximum(.32,1.+np.sum(outward*adj,axis=1,keepdims=True))
        verts=[]; norms=[]; faces=[]
        def face(points,n):
            start=len(verts)
            verts.extend(points)
            norms.extend([n]*len(points))
            for v in range(1,len(points)-1):
                faces.append((start,start+v,start+v+1))
        # Triangulate cap with ears for concave receiver and stock profiles.
        def ears(loop):
            indices=list(range(len(loop)))
            def det(a,b,c):
                return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
            while len(indices)>3:
                for k,m in enumerate(indices):
                    l=indices[k-1]; h=indices[(k+1)%len(indices)]
                    a0,b0,c0=loop[l],loop[m],loop[h]
                    if det(a0,b0,c0)>=-1e-12: continue
                    if any(det(a0,b0,loop[p])<0 and det(b0,c0,loop[p])<0 and det(c0,a0,loop[p])<0
                           for p in indices if p not in (l,m,h)):continue
                    yield (l,m,h)
                    indices.pop(k)
                    break
                else: raise ValueError(f"Crossing profile {coords}")
            yield tuple(indices)

        def vertex(side,point,d=0):
            return (x+side*(width/2-d),point[1],point[0])
        for s in (1,-1):
            base=len(verts)
            verts.extend([vertex(s,p) for p in inset])
            norms.extend([(s,0,0)]*len(inset))
            for tri in ears(inset):
                faces.append(tuple(base+i for i in (tri if s==1 else tri[::-1])))
        for i,(dz,dy) in enumerate(outward):
            k=(i+1)%len(outline)
            p,q=outline[i],outline[k]
            r,t=inset[i],inset[k]
            for start,end,n in [
                    ((1,r,t,0),(1,p,q,bevel),(.707,.707*dy,.707*dz)),
                    ((1,p,q,bevel),(-1,p,q,bevel),(0,dy,dz)),
                    ((-1,p,q,bevel),(-1,r,t,0),(-.707,.707*dy,.707*dz))]:
                if bevel==0 and n[0]:continue
                def pair(a):
                    return [vertex(a[0],a[1],a[3]),vertex(a[0],a[2],a[3])]
                face(pair(start)[::-1]+pair(end),n)
        v=np.asarray(verts); n=np.asarray(norms)
        if plane=='top':
            v=v[:,[1,0,2]];n=n[:,[1,0,2]]
            faces=[f[::-1] for f in faces]
        if plane=='front':
            v=v[:,[2,1,0]];n=n[:,[2,1,0]]
            faces=[f[::-1] for f in faces]
        if transform:
            matrix,offset=transform
            v=v@matrix.T+offset
            n=n@matrix.T
        self.add(mat,v,n,faces,j)

    def box(self,mat,p,size,b=.003,j=0,rx=0,rz=0,ry=0):
        x,y,z=size
        assert min(x,y,z)>0, size
        d=min(b*.86,y*.22,z*.22)
        y/=2; z/=2
        if d>0 and (not self.mobile or min(x,y,z)>.011):
            pts=[(-z+d,-y),(z-d,-y),(z,-y+d),(z,y-d),(z-d,y),(-z+d,y),(-z,y-d),(-z,-y+d)]
        else:pts=[(-z,-y),(z,-y),(z,y),(-z,y)]
        m=np.eye(3)
        if rx:m=rot(X,rx)
        if rz:m=rot(Z,rz)@m
        if ry:m=rot(Y,ry)@m
        self.profile(mat,pts,x,0,b,j,transform=(m,p))

    def beam(self,mat,a,b,width,height,bevel=.004,j=0):
        a=np.asarray(a);b=np.asarray(b)
        y=height/2;z=np.linalg.norm(a-b)/2
        self.profile(mat,[(-z,-y),(z,-y),(z,y),(-z,y)],width,0,bevel,j,transform=(basis(b-a),(a+b)*.5))

    def turn(self,mat,p,rings,axis=Z,n=28,j=0,closed=True,smooth=False,phase=0):
        """Turn (axial distance,radius) pairs, including the inner walls of optics."""
        if self.mobile and n>12:n=max(12,n//2)
        u=np.arange(n)*2*pi/n + phase
        normal=np.column_stack((np.cos(u),np.sin(u),np.zeros(n)))
        w=np.array(Z)
        matrix=basis(axis)
        verts=[]; normals=[]; faces=[]
        a=np.asarray(rings,dtype=float)
        segments=np.diff(a,axis=0)
        rad=segments/np.linalg.norm(segments,axis=1,keepdims=True)
        for t,((z1,r1),(z2,r2)) in enumerate(zip(rings,rings[1:])):
            base=len(verts)
            for h,(z,r) in enumerate(((z1,r1),(z2,r2))):
                v=normal*r+w*z
                direction=rad[t]
                if smooth and 0<t+h<len(rad):direction=unit(rad[t+h-1]+rad[t+h])
                g=normal*direction[0]-w*direction[1]
                verts.extend(v@matrix.T+p); normals.extend(g@matrix.T)
            for k in range(n):
                u0,v0=base+k,base+(k+1)%n
                if r1>0:faces.append((u0,v0,u0+n))
                if r2>0:faces.append((v0,v0+n,u0+n))
        if closed:
            for s,(z,r) in zip((-1,1),(rings[0],rings[-1])):
                if not r:continue
                base=len(verts)
                verts.extend((normal*r+w*z)@matrix.T+p)
                normals.extend([matrix[:,2]*s]*n)
                for k in range(1,n-1):
                    f=(base,base+k,base+k+1)
                    faces.append(f if s==1 else f[::-1])
        self.add(mat,verts,normals,faces,j)

    def loft(self,mat,stations,squareness=.68,n=32,j=0):
        """Rounded cross sections (Z, centre Y, half width, half height).
        Shape and normals vary along the length, including the palm and comb.
        """
        if self.mobile:n=max(12,n//2)
        a=np.arange(n)*2*pi/n
        def bend(t):
            return np.sign(t)*abs(t)**squareness
        x,y=bend(np.cos(a)),bend(np.sin(a))
        assert all(i[0]<k[0] for i,k in zip(stations,stations[1:]))
        pos=np.stack([np.column_stack((x*w,h+y*r,np.full(n,z))) for z,h,w,r in stations])
        tangent=np.roll(pos,-1,axis=1)-np.roll(pos,1,axis=1)
        axial=np.diff(pos,axis=0)
        axial/=np.linalg.norm(axial,axis=2,keepdims=True)
        direction=np.concatenate([axial[:1],axial[:-1]+axial[1:],axial[-1:]])
        normals=np.cross(tangent,direction)
        normals/=np.linalg.norm(normals,axis=2,keepdims=True)
        tri=[]
        for k in range(len(stations)-1):
            for i in range(n):
                p=k*n+i
                q=k*n+(i+1)%n
                tri.extend([(p,q,q+n),(p,q+n,p+n)])
        self.add(mat,pos.reshape(-1,3),normals.reshape(-1,3),tri,j)
        for s in (-1,1):
            cap=pos[0 if s<0 else -1]
            self.add(mat,cap,[(0,0,s)]*n,[(0,i,i+1) if s>0 else (0,i+1,i)
                     for i in range(1,n-1)],j)

    def cylinder(self,mat,p,r,h,axis=Z,n=24,j=0,b=.0017,hole=0):
        z=h/2;b=min(b,z*.45,(r-hole)*.6)
        assert z>0 and r>hole>=0,(r,h,hole)
        shape=[(-z,r-b),(-z+b,r),(z-b,r),(z,r-b)] if b and (not self.mobile or r>.013) else [(-z,r),(z,r)]
        if hole>0:shape += [(z,hole),(-z,hole),shape[0]]
        self.turn(mat,p,shape,axis,n,j,closed=not hole)

    def tube(self,mat,a,b,r,n=20,j=0):
        d=np.asarray(b)-a
        self.cylinder(mat,(np.asarray(b)+a)*.5,r,np.linalg.norm(d),d,n,j)

    def knob(self,mat,p,r,axis=X,n=16,j=0):
        self.cylinder(mat,p,r,r*.46,axis,n,j,.001)
        self.cylinder('void',np.asarray(p)+np.asarray(axis)*r*.24,r*.46,r*.04,axis,6,j,0)

    def ring(self,mat,p,r,section,axis=Z,j=0):
        n=8 if self.mobile else 16
        rings=[(section*sin(t*2*pi/n),r+section*cos(t*2*pi/n)) for t in range(n+1)]
        self.turn(mat,p,rings,axis,36,j,False,True)

    def mobile_file(self,dest):
        """PBW1 contains joint+finish batches of indexed packed 18-byte vertices.
        Keep each under 65536 vertices for old GL ES devices. The first word
        is the batch count for compatibility with the Android kit mesh reader.
        """
        rng=np.random.default_rng(49)
        with dest.open('wb') as fp:
            fp.write(struct.pack('<I',len(self.batches)))
            for (joint,mat),(p,n,f,_) in self.batches.items():
                rgb,_,_,finish=PALETTE[mat]
                n=np.asarray(n); p=np.asarray(p)
                assert len(p)<65536 and np.max(abs(p))<2.047 and np.isfinite(n).all(), (dest,mat,len(p),np.max(abs(p)))
                # A subtle baked sky occlusion and edge wear, in model space.
                col=np.frombuffer(bytes.fromhex(rgb),np.uint8).astype(float)
                factor=(1+.08*n[:,1]+.035*rng.normal(size=len(p)))[:,None]
                color=np.clip(col*factor,0,255).astype('u1')
                data=np.empty((len(p),18),dtype='u1')
                data[:,0:6]=np.rint(p*16000).astype('<i2').view('u1')
                data[:,6:9]=np.rint(n*127).astype('i1').view('u1')
                data[:,9:12]=color
                data[:,12]=joint;data[:,13]=finish
                data[:,14:18]=0
                fp.write(struct.pack('<II',len(p),3*len(f)))
                fp.write(data.tobytes())
                fp.write(np.asarray(f,dtype='<u2').tobytes())

    def rig(self,compact):
        """Use the supplied AnimatedPistol's three rigid gun meshes at bind pose."""
        with (MOBILE/'pistol.rig').open('rb') as file:
            magic,joints,meshes,_,_=struct.unpack('<4s4I',file.read(20))
            assert magic==b'PBR1'
            file.read(12*joints)
            for i in range(meshes):
                material,count,indices=struct.unpack('<3I',file.read(12))
                v=np.frombuffer(file.read(count*68),'<f4').reshape(count,17)
                faces=np.frombuffer(file.read(indices*2),'<u2').reshape(-1,3)
                if material!=4:continue
                points=v[:,:3].copy()
                if compact:points[:,2]+=np.maximum(0,-points[:,2]-.255)*.18
                uv=v[:,10:12].copy();uv[:,1]=1-uv[:,1]
                self.add('gunmap',points,v[:,3:6],faces,3 if i==4 else 1 if i==5 else 0,uv)
