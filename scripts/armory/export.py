"""Package the actual 3D inventory for inspection outside the game.

Each item has a full third-person model and a first-person take with the
game's grips, optical axis and a camera. Stockless FPS meshes are deliberate.
"""
import argparse
from collections import defaultdict
import gzip
import math
import shutil
import struct
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation
import arsenal
from catalog import GUNS, HERE, IOS, MOBILE, ROOT
import effects
from geometry import PALETTE, rot, X, Y, Z
from glb import File, linear, read_glb
import minigun
import motion
import props

NAMES={0:'Body',1:'Slide',2:'Support',3:'Magazine',4:'Trigger',5:'Throwable',
       36:'Rotor',37:'Pump',38:'Hinge',39:'Cylinder'}
MEDIA=ROOT/'android/app/src/main/assets'
CREDIT="AnimatedPistol by JUST / CC BY 4.0 / https://sketchfab.com/3d-models/animatedpistol-d52bd01ee951440294a73c40c830a541 / Adapted for Popback"
ROTARY_CREDIT=('Minigun M-134 | First Person Animations by 1Matzh / CC BY 4.0 '
               'https://creativecommons.org/licenses/by/4.0/ / '
               'https://sketchfab.com/3d-models/minigun-m-134-first-person-animations-be0238198a6742faaac6055dd24ef90e '
               '/ Popback adaptation with baked poses, camera and counter')
DIGITS=[0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f]


def surface(file,key,data):
    v,n,faces,uv=data
    v,n=np.array(v),np.array(n)
    rgb,metal,rough,finish=PALETTE[key]
    if key=='gunmap':
        uv=np.array(uv)
        uv[:,1]=1-uv[:,1]
        mat=file.material('Graphite',[1]*3,metal,rough,MOBILE/'base4.jpg',sided=True)
        return file.primitive(v,n,faces,mat,uv=uv)
    base=linear(list(bytes.fromhex(rgb)))
    if finish in (3,8,9,10):
        mat=file.material(key,base,metal,rough,glow=True,alpha=.83 if finish in (8,10) else 1,sided=True)
        color=None
        if finish==10:
            r=np.minimum(1,np.linalg.norm(v[:,:2],axis=1)/.235)
            color=np.column_stack((np.ones((len(v),3)),.57*(1-r)**2))
        return file.primitive(v,n,faces,mat,color=color)
    # Baked finish variation and a narrow worn bevel. The grain is evaluated
    # at the shared corner position to avoid cracks between material islands.
    x,y,z=v.T
    patina=np.sin(x*48+y*31-z*13)+np.sin(x*9-y*40+z*22)
    wear=np.clip((np.sort(np.abs(n),axis=1)[:,1]-.31)*.62,0,.22)
    light=1+.079*patina
    if finish==7:
        light+=.27*np.sin(y*140+x*88+z*2+np.sin(z*11+x*9)*.81)
    color=base[None,:]*light[:,None]+(.34 if metal>.32 else .068)*wear[:,None]
    mat=file.material(key,[1]*3,metal,rough)
    return file.primitive(v,n,faces,mat,color=color)


def groups(file,model):
    blocks=defaultdict(list)
    for (joint,key),data in model.batches.items():
        blocks[joint].append(surface(file,key,data))
    return blocks


def still(name,model,dest):
    f=File(name)
    for index,mesh in groups(f,model).items():
        f.mesh(NAMES[index],mesh)
    f.write(dest/(name+'.glb'))


def packed(file,name,blocks,count,first=0):
    """Read one of the production sleeve, glove and sight assemblies."""
    with gzip.open(MEDIA/(name+'.mesh'),'rb') as stream:
        parts=struct.unpack('<I',stream.read(4))[0]
        for _ in range(parts):
            nv,nt=struct.unpack('<II',stream.read(8))
            data=np.frombuffer(stream.read(nv*18),'u1').reshape(-1,18)
            faces=np.frombuffer(stream.read(nt*2),'<u2').reshape(-1,3)
            group=data[faces[:,0],12:14]
            assert np.all(data[faces,12:14]==group[:,None,:])
            for joint,finish in np.unique(group,axis=0):
                joint=int(joint)
                tri=faces[(group==[joint,finish]).all(axis=1)]
                ix,indices=np.unique(tri.ravel(),return_inverse=True)
                rows=data[ix]
                rgb=linear(rows[:,9:12])
                uv=None
                if 6<=joint<=33:
                    off=joint-(6 if joint<20 else 20)
                    mask=DIGITS[count//10] | (DIGITS[count%10]<<7)
                    if not mask&(1<<off):continue
                    joint=1 if joint<20 else 0
                    rgb=None
                    mat=file.material('Display',[.05,1,.32],0,.27,glow=True)
                elif joint in (34,35):
                    continue
                elif finish in (1,2):
                    metal=finish==2
                    mat=file.material('Optic' if metal else 'Gloves',[1]*3,.62 if metal else .05,
                                      .41 if metal else .83,IOS/'Resources/FieldKit.png',sided=True)
                    uv=rows[:,14:].copy().view('<u2')/65535
                    rgb=None
                else:
                    mat=file.material('Grip'+str(finish),[1]*3,.11,.66,sided=True)
                xyz=rows[:,:6].copy().view('<i2')/16000.
                normals=rows[:,6:9].view('i1')/127.
                blocks[joint+first].append(file.primitive(xyz,normals,indices,mat,uv=uv,color=rgb))
        assert stream.read()==b''


def camera(file):
    lens=file.add('cameras',dict(name='Player',type='perspective',perspective=dict(
        yfov=math.radians(52),aspectRatio=16/9,znear=.04,zfar=40)))
    file.node('Eye',0,camera=lens)


def pose(item,hip):
    if item['action']=='rotary':
        return [.206+.358*hip,-.54-.088*hip,-1.095-.21*hip],[.22-.01*hip,.134+.198*hip,.022+.05*hip]
    if item['group']=='7':return [.29,-.24,-1.41],[0,.18,-.22]
    if item['group']=='0':
        if item['action']=='rig':
            return [.375*hip,-.19*hip,-1.10-.21*hip],[.115*hip,.30*hip,.11*hip]
        return [.302*hip,-.17-.03*hip,-1.36-.045*hip],[.077*hip,.337*hip,.055*hip]
    return [.45*hip,-.222-.051*hip,-1.60+.10*hip],[.074*hip,.265*hip,.049*hip]


def rack(f,item,fps):
    if fps:
        camera(f)
        pos,euler=pose(item,1)
        return f.node('Grip',0,translation=pos,rotation=Rotation.from_euler('xyz',euler).as_quat().tolist())
    return f.node('Grip',0)


def aim(f,item,mount,fps):
    times=np.linspace(0,.23,16)
    f.take('Aim' if item['group']!='7' else 'Ready',times)
    hip=[1-motion.smooth(t,.01,.19) for t in times]
    base=np.array(pose(item,0))
    stances=np.array([pose(item,t) for t in hip])
    if item['group']=='7':
        stances[:,0,1]-=np.array(hip)*.18
        stances[:,1,0]-=np.array(hip)*.21
    if not fps:stances-=base
    f.move(mount,stances[:,0],stances[:,1])


def rigid(f,item,fps):
    model=arsenal.build(item,mobile=fps)
    blocks=groups(f,model)
    mount=rack(f,item,fps)
    view=f.node('Motion',mount)
    lob=item['group']=='7'
    if fps:
        grip='throw' if lob else 'scope' if item['group']=='4' or item['swift']=='aug' else (
            'long' if item['group']!='0' else 'revolver' if item['action']=='wheel' else 'pistol')
        packed(f,'grip-'+grip,blocks,int(item['rounds']))
    nodes={j:f.mesh(NAMES[j],meshes,view) for j,meshes in blocks.items()}
    # Model viewers tend to play the first action immediately. Idle leaves
    # the whole weapon in frame while the user selects a different clip.
    labels=['Draw','Idle','Walk','Throw' if lob else 'Fire','Replenish' if lob else 'Reload']
    for index in (motion.IDLE,motion.DRAW,motion.WALK,motion.FIRE,motion.RELOAD):
        label=labels[index]
        length=motion.duration(item,index)
        times=np.linspace(0,length,round(length*60)+1)
        f.take(label,times)
        values=np.array([motion.sample(item,index,t) for t in times])
        if lob and index==motion.RELOAD:
            t=times/length
            lift=np.array([1-motion.smooth(k,.55,.95) for k in t])
            values[:]=0
            values[:,1]=-.65*lift
            values[:,3]=-.67*lift
            values[:,5]=.19*lift
        f.move(view,values[:,:3],values[:,3:6])
        zeros=np.zeros(len(times))
        def vec(*xyz):return np.column_stack(xyz)
        def shift(j,v=None,r=None):
            if j not in nodes:return
            if v is not None and not v.any():v=None
            if r is not None and not r.any():r=None
            f.move(nodes[j],v,r)
        shift(2,values[:,6:9],values[:,9:12])
        shift(3,values[:,12:15])
        shift(1,vec(zeros,zeros,values[:,15]),vec(zeros,zeros,values[:,20]))
        shift(4,values[:,16,None]*[-.005,-.006,.054])
        shift(37,vec(zeros,zeros,values[:,17]))
        pivot=-.002 if item['action']=='wheel' else -.102
        w=values[:,19]
        shift(39,vec(values[:,12]+pivot*np.sin(w),pivot*(1-np.cos(w)),zeros),vec(zeros,zeros,w))
        h=values[:,18]
        shift(38,vec(zeros,-.06*(1-np.cos(h))-.26*np.sin(h),-.26*(1-np.cos(h))+.06*np.sin(h)),
              vec(h,zeros,zeros))
        if index==motion.FIRE and 36 in nodes:
            shift(36,r=vec(zeros,zeros,17.4*times))
        if index==motion.FIRE and lob and 5 in nodes:
            # After release the projectile flies independently of wrist recoil.
            t=np.clip((times-.21)/.44,0,1)
            orientation=Rotation.from_euler('xyz',values[:,3:6])
            at=int(np.searchsorted(times,.21))
            center=np.array([0,-.08,.13])
            start=orientation[at].apply(center)+values[at,:3]
            flight=start+vec(-.24*t,2.7*t*(1-t),-5.4*t)
            twist=Rotation.from_euler('xyz',vec(10*t,3*t,2*t))
            spin=orientation.inv()*orientation[at]*twist
            move=orientation.inv().apply(flight-values[:,:3])-spin.apply(center)
            move[times<.21]=0
            q=spin.as_quat()
            q[times<.21]=[0,0,0,1]
            f.move(nodes[5],move)
            f.track(nodes[5],'rotation',q)
    aim(f,item,mount,fps)


def skinned(f,item,fps):
    # Each independent joint in the .rig stores an absolute orientation,
    # a transformed pivot and uniform scale. Translation-only inverse bind
    # matrices preserve the same pivots during interpolated glTF playback.
    mount=rack(f,item,fps)
    rotary=item['action']=='rotary'
    directory=minigun.DEST if rotary else MOBILE
    path=directory/('m134.rig' if rotary else 'pistol.rig')
    if rotary:
        labels=minigun.CLIPS
        durations=(199/60,.92,1.3,134/60,.32,16/60,.54,float(item['reload']),9.65,.54)
    else:
        labels=('Idle','Draw','StartWalk','Walk','StopWalk','Fire','Reload','Holster')
        durations=(1.,.5,.36,2.35,.42,.30,float(item['reload']),.42)
    with path.open('rb') as src:
        magic,nj,meshes,slide,frame=struct.unpack('<4s4I',src.read(20))
        assert magic==(b'PBR2' if rotary else b'PBR1')
        pivots=np.frombuffer(src.read(nj*12),'<f4').reshape(nj,3)
        chunks=[]
        for _ in range(meshes):
            key,n,ni=struct.unpack('<3I',src.read(12))
            raw=np.frombuffer(src.read(n*68),'u1').reshape(-1,68)
            faces=np.frombuffer(src.read(ni*2),'<u2')
            metal=key==(2 if rotary else 4)
            if not metal and not fps:continue
            vertex=raw[:,:48].copy().view('<f4')
            if metal and item['id']=='1':
                vertex[:,2]+=np.maximum(0,-vertex[:,2]-.255)*.18
            base=[.92,.96,1] if metal and item['id']=='1' else [1]*3
            m=f.material(('M134' if rotary else 'Sidearm') if metal else 'Fabric'+str(key),base,
                         .43 if metal else .04,.37 if metal else .82,
                         directory/f'base{key}.jpg',directory/f'normal{key}.jpg',sided=True)
            if rotary and metal:
                pbr=f.g['materials'][m]['pbrMetallicRoughness']
                pbr.update(metallicRoughnessTexture=f.texture(directory/'orm2.jpg'),
                           metallicFactor=1.,roughnessFactor=1.)
            chunks.append((vertex,faces,m,raw[:,48:52],raw[:,52:].copy().view('<f4')))
        clips=[]
        for _ in labels:
            frames=struct.unpack('<I',src.read(4))[0]
            clips.append(np.frombuffer(src.read(nj*frames*32),'<f4').reshape(frames,nj,8))
        assert not src.read(1)
    used=sorted({int(x) for _,_,_,j,w in chunks for x in np.unique(j[w>0])})
    lookup=np.zeros(nj,dtype='u1')
    lookup[used]=np.arange(len(used))
    nodes=[]
    for j in used:
        p=clips[0][0,j]
        names={slide:'Receiver', frame:'Barrels'} if rotary else {slide:'Slide', frame:'Body'}
        name=names.get(j,'Bone_%02d'%j)
        nodes.append(f.node(name,mount,rotation=p[:4].tolist(),translation=p[4:7].tolist(),
                            scale=[float(p[7])]*3))
    inverse=np.tile(np.eye(4),(len(nodes),1,1))
    inverse[:,3,:3]=-pivots[used]
    skin=f.add('skins',dict(name='M134' if rotary else 'AnimatedPistol',joints=nodes,skeleton=mount,
                           inverseBindMatrices=f.accessor(inverse.reshape(-1,16))))
    parts=[f.primitive(p[:,:3],p[:,3:6],indices,m,uv=p[:,10:12],tangent=p[:,6:10],
                       joints=lookup[j],weight=w) for p,indices,m,j,w in chunks]
    mesh=f.mesh('Skinned',parts,parent=None,skin=skin)
    f.g['scenes'][0]['nodes'].append(mesh)
    if fps:
        panel=defaultdict(list)
        packed(f,'panel',panel,int(item['rounds']))
        xyz=np.array([.171,.208,-.347] if rotary else [0,-.084,.003])
        rot=Rotation.from_euler('xyz',[-.52,-.11,0] if rotary else [0,0,0])
        f.mesh('Counter',panel[0],nodes[int(lookup[slide])],translation=(xyz-pivots[slide]).tolist(),
               rotation=rot.as_quat().tolist(),scale=[1.02 if rotary else 1.05]*3)
    for i,label in enumerate((*labels,'Aim')):
        aiming=label=='Aim'
        if aiming:
            raw=np.repeat(clips[0][:1],16,axis=0)
            times=np.linspace(0,.23,len(raw))
        else:
            raw=clips[i]
            times=np.linspace(0,durations[i],len(raw))
        f.take(label,times)
        for joint,node in zip(used,nodes):
            samples=raw[:,joint]
            f.track(node,'rotation',samples[:,:4])
            f.track(node,'translation',samples[:,4:7])
            f.track(node,'scale',np.repeat(samples[:,7:],3,axis=1))
        if fps or aiming:
            t=np.linspace(0,1,len(times))
            tracking=np.zeros((len(t),2,3))
            for k,s in enumerate(t):
                tracking[k]=pose(item,1-motion.smooth(s,.04,.79) if aiming else 1)
            if not fps:tracking-=np.array(pose(item,0))
            load=np.sin(t*np.pi) if label=='Reload' else np.zeros_like(t)
            if rotary:
                tracking[:,0,0]-=.307*load
                tracking[:,0,1]+=.012*load
                tracking[:,0,2]+=.32*load
                tracking[:,1,1]-=.135*load
            else:
                run=t if i==2 else np.ones_like(t) if i==3 else 1-t if i==4 else np.zeros_like(t)
                tracking[:,0,0]-=.34*run+.32*load
                tracking[:,0,1]+=.1*load
                tracking[:,0,2]-=.37*run+.44*load
                tracking[:,1,1]-=.26*run+.24*load
            f.move(mount,tracking[:,0],tracking[:,1])


def write_inventory(dest,ids,include_props=True):
    dest=Path(dest)
    for item in GUNS:
        ix=int(item['id'])
        if ids and ix not in ids:continue
        stem='%02d-%s'%(ix,item['name'].replace(' ','-'))
        print(stem,flush=True)
        for fps,folder in enumerate(('Models','First-person')):
            rotary=item['action']=='rotary'
            rig=item['action']=='rig'
            f=File(item['name'],ROTARY_CREDIT if rotary else CREDIT if rig else None)
            if rotary and not fps:
                f.g,f.blob=read_glb(minigun.STATIC)
            else:
                (skinned if rig or rotary else rigid)(f,item,fps)
            f.g['asset']['extras']={'id':ix,'category':int(item['group']),
                                    'capacity':int(item['rounds']),'intervalMS':int(item['ms']),
                                    'report':item['report'],'reload':item['handling']}
            f.write(dest/folder/(stem+'.glb'))
        (dest/'Previews').mkdir(exist_ok=True)
        shutil.copyfile(MOBILE/'Armory'/f'{ix}.png',dest/'Previews'/(stem+'.png'))
    if include_props:
        for name,model in props.kit():still(name,model,dest/'Props')
        for i in range(3):
            still(f'Flash_{i}',effects.flare(i),dest/'Effects')
            still(f'Casing_{i}',effects.brass(i),dest/'Effects')
        still('Tracer',effects.tracer(),dest/'Effects')
        for name in ['NOTICE.txt','SOUND_CREDITS.txt','range.jpg']:
            shutil.copyfile(MOBILE/name,dest/name)
        for name in ['README.md','weapons.csv']:
            shutil.copyfile(HERE/name,dest/name)
        (dest/'Sounds').mkdir(exist_ok=True)
        for file in (MOBILE/'Sounds').glob('*.wav'):
            shutil.copyfile(file,dest/'Sounds'/file.name)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('destination',type=Path)
    parser.add_argument('--ids',nargs='+',type=int)
    parser.add_argument('--no-props',action='store_true')
    cli=parser.parse_args()
    write_inventory(cli.destination,cli.ids,not cli.no_props)
