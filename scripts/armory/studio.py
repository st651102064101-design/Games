"""Render transparent catalogue plates using the actual model surfaces in Cycles.
Run in a Python environment with bpy 5.2 or Blender's Python.
"""
import argparse
import os
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
import bpy
from mathutils import Vector, Matrix
from geometry import PALETTE, Model, MOBILE, np
from catalog import GUNS, HERE


def linear(rgb):
    v=np.array(tuple(bytes.fromhex(rgb)))/255.
    return (*np.where(v < .04045, v / 12.92, ((v+.055)/1.055)**2.4),1.)


def material(key, seed=0):
    if key in bpy.data.materials: return bpy.data.materials[key]
    code,metal,rough,finish=PALETTE[key]
    rgba=linear(code)
    m=bpy.data.materials.new(key)
    m.diffuse_color=rgba
    m.metallic=metal
    m.roughness=rough
    m.use_nodes=True
    links=m.node_tree.links
    nodes=m.node_tree.nodes
    create=nodes.new
    bs=nodes.get("Principled BSDF")
    def setinput(node,name,value):
        target=node.inputs[name]
        if isinstance(value,bpy.types.NodeSocket):links.new(value,target)
        else:target.default_value=value

    def math(operation,x,y):
        op=create("ShaderNodeMath"); op.operation=operation
        setinput(op,0,x);setinput(op,1,y)
        return op.outputs[0]

    def mix(fac,a,b):
        node=create('ShaderNodeMixRGB')
        setinput(node,0,fac);setinput(node,1,a);setinput(node,2,b)
        return node.outputs[0]

    def noise(coord,scale,detail=3,rough=.65,dist=0):
        node=create("ShaderNodeTexNoise")
        for k,x in [('Vector',coord),('Scale',scale),('Detail',detail),('Roughness',rough),('Distortion',dist)]:setinput(node,k,x)
        return node.outputs["Fac"]

    def gradient(v,lo,hi):
        ramp=create("ShaderNodeValToRGB")
        ramp.color_ramp.elements[0].position=lo
        ramp.color_ramp.elements[1].position=hi
        setinput(ramp,0,v)
        return ramp.outputs['Color']

    def stretch(coords,values):
        a=create('ShaderNodeVectorMath');a.operation='MULTIPLY'
        setinput(a,0,coords);setinput(a,1,values)
        return a.outputs[0]

    setinput(bs,'Metallic',metal)
    setinput(bs,'Roughness',rough)
    if key=='gunmap':
        for name in ('base4','normal4'):
            image=create('ShaderNodeTexImage')
            image.image=bpy.data.images.load(str(MOBILE/(name+'.jpg')),check_existing=True)
            if name.startswith('base'):
                col=image.outputs[0]
                if seed==1:col=mix(.19,col,linear('879197'))
                setinput(bs,'Base Color',col)
            else:
                image.image.colorspace_settings.name='Non-Color'
                norm=create('ShaderNodeNormalMap')
                setinput(norm,'Color',image.outputs[0]);setinput(norm,'Strength',.71)
                setinput(bs,'Normal',norm.outputs[0])
        return m
    if finish==3:
        setinput(bs,'Emission Color',rgba)
        setinput(bs,'Emission Strength',2.5)
        return m
    coord=create('ShaderNodeTexCoord').outputs['Object']
    grain=noise(coord,294,2,.62)
    patina=noise(coord,12,5,.72,.22)
    if finish==7:
        varnish=noise(stretch(coord,(10,14,1.05)),6,4,.68,1.2)
        dark=tuple(c*.38 for c in rgba[:3])+(1,)
        gold=tuple(c*1.38 for c in rgba[:3])+(1,)
        body=mix(gradient(varnish,.26,.72),dark,gold)
        setinput(bs,"Coat Weight",.18)
        setinput(bs,"Coat Roughness",.41)
        relief=math('ADD',varnish,math('MULTIPLY',grain,.45))
    else:
        base=tuple(c*.67 for c in rgba[:3])+(1,)
        light=tuple(c*1.23 for c in rgba[:3])+(1,)
        body=mix(gradient(patina,.23,.79),base,light)
        relief=grain
    if finish==5 and key not in ('lens','void'):
        # Tangential streaks and sparse bright wear across the high ridges.
        streak=noise(stretch(coord,(7,14,.47)),36,2,.5,.05)
        worn=gradient(streak,.714,.823)
        relief=math('ADD',relief,math('MULTIPLY',worn,.54))
        body=mix(math('MULTIPLY',worn,.31),body,linear('b8b4aa'))
        layer=create("ShaderNodeLayerWeight")
        edge=math('POWER',layer.outputs['Facing'],5.2)
        body=mix(math('MULTIPLY',edge,math('MULTIPLY',patina,.25)),body,linear('b1b0ad'))
        edge_mask=create('ShaderNodeVertexColor')
        edge_mask.layer_name='Wear'
        chips=gradient(math('ADD',patina,math('MULTIPLY',grain,.58)),.71,.99)
        body=mix(math('MULTIPLY',chips,edge_mask.outputs[0]),body,linear('a19888'))
    variation=math('ADD',math('MULTIPLY',patina,.31),math('MULTIPLY',grain,.16))
    setinput(bs,'Roughness',math('ADD',rough-.217,variation))
    bump=create("ShaderNodeBump")
    setinput(bump,"Distance",.00078 if finish==5 else .00125)
    setinput(bump,"Strength",.34 if finish==5 else .46)
    setinput(bump,"Height",relief)
    setinput(bs,'Normal',bump.outputs[0])
    setinput(bs,'Base Color',body)
    return m


def obj(name,data):
    o=bpy.data.objects.new(name,data)
    bpy.context.scene.collection.objects.link(o)
    return o


def assemble(model):
    result=[]
    for (joint,key),(v,n,faces,uv) in model.batches.items():
        geometry=bpy.data.meshes.new(key)
        geometry.from_pydata(np.asarray(v).tolist(),[],np.asarray(faces).tolist())
        geometry.update()
        if uv:
            tex=geometry.uv_layers.new(name='UV')
            coords=np.array(uv)[np.array(faces).ravel()]
            tex.uv.foreach_set('vector',coords.astype('f4').ravel())
        if key!='gunmap':
            wear=geometry.color_attributes.new(name='Wear',type='FLOAT_COLOR',domain='POINT')
            vectors=np.sort(np.abs(np.asarray(n)),axis=1)
            amount=np.clip((vectors[:,1]-.38)*1.6,0,.48)
            wear.data.foreach_set('color',np.column_stack((amount,amount,amount,np.ones(len(n)))).astype('f4').ravel())
        geometry.shade_smooth()
        geometry.normals_split_custom_set_from_vertices(np.asarray(n).tolist())
        geo=obj('joint_%02d_%s'%(joint,key),geometry)
        geo.data.materials.append(material(key,int(model.item['id'])))
        geo["joint"]=joint
        result.append(geo)
    return result


def camera(where,target,scale):
    scene=bpy.context.scene
    cam=bpy.data.cameras.new('Product')
    lens=obj('Product',cam)
    cam.type='ORTHO'
    lens.location=where
    back=(Vector(where)-Vector(target)).normalized()
    right=Vector((0,1,0)).cross(back).normalized()
    lens.rotation_euler=Matrix((right,back.cross(right),back)).transposed().to_euler()
    cam.ortho_scale=scale
    scene.camera=lens
    return lens


def light(where,target,strength,size,wide,color):
    data=bpy.data.lights.new('Softbox','AREA')
    data.energy=strength
    data.color=color
    data.shape='RECTANGLE'
    data.size=size
    data.size_y=wide
    box=obj('Softbox',data)
    box.location=where
    box.rotation_euler=(Vector(target)-Vector(where)).to_track_quat('-Z','Y').to_euler()
    return box


def setup(samples,gpu,res,alpha=True):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc=bpy.context.scene
    sc.render.engine='CYCLES'
    if gpu:
        p=bpy.context.preferences.addons['cycles'].preferences
        p.compute_device_type=gpu
        p.get_devices()
        for device in p.devices:device.use=device.type==gpu
        if any(d.use for d in p.devices):sc.cycles.device='GPU'
    sc.cycles.samples=samples
    sc.cycles.max_bounces=4
    sc.cycles.diffuse_bounces=2
    sc.cycles.use_denoising=True
    sc.cycles.use_adaptive_sampling=True
    sc.cycles.adaptive_threshold=.022
    sc.cycles.use_light_tree=True
    sc.render.resolution_x,sc.render.resolution_y=res
    sc.render.resolution_percentage=100
    sc.render.film_transparent=alpha
    sc.render.image_settings.file_format='PNG'
    sc.render.image_settings.color_mode='RGBA' if alpha else 'RGB'
    sc.render.image_settings.compression=80
    sc.render.filter_size=1.15
    sc.view_settings.view_transform='AgX'
    sc.view_settings.look='AgX - Medium High Contrast'
    sc.view_settings.exposure=.33
    sc.world=bpy.data.worlds.new('Studio')
    sc.world.use_nodes=True
    bg=sc.world.node_tree.nodes['Background']
    bg.inputs[0].default_value=(.29,.35,.44,1)
    bg.inputs[1].default_value=.56
    return sc


def portrait(model,dest,samples=16,gpu=None,res=(760,328)):
    sc=setup(samples,gpu,res)
    objects=assemble(model)
    if model.item["action"]!="rig": sc.view_settings.exposure=-.28
    allv=np.vstack([batch[0] for batch in model.batches.values()])
    frame_product(sc,allv,model.item,dest,res)


def minigun(dest,samples=16,gpu=None,res=(760,328)):
    sc=setup(samples,gpu,res)
    bpy.ops.import_scene.gltf(filepath=str(HERE/'M134.glb'),import_scene_as_collection=False)
    # Blender imports Y-up glTFs as Z-up. Restore the studio axes.
    turn=Matrix.Rotation(-np.pi/2,4,'X')
    for obj in sc.objects:
        if obj.parent is None: obj.matrix_world=turn@obj.matrix_world
    bpy.context.view_layer.update()
    vertices=np.array([obj.matrix_world@v.co for obj in sc.objects if obj.type=='MESH'
                       for v in obj.data.vertices])
    frame_product(sc,vertices,GUNS[33],dest,res)


def frame_product(sc,allv,item,dest,res):
    # Camera on viewer's left. Muzzle left, buttstock right, stock at a
    # slight angle so the viewer sees the top rail, front and left flank.
    target=Vector((np.min(allv,axis=0)+np.max(allv,axis=0))*.5)
    direction=Vector((-1,.353,-.536)).normalized()
    if item['group']=='0': direction=Vector((-1,.284,-.49)).normalized()
    if item['group']=='7': direction=Vector((-1,.33,-.46)).normalized()
    if item['swift']=='mini': direction=Vector((-1,.23,-.54)).normalized()
    lens=camera(target+direction*6,target,1)
    R=np.asarray(lens.rotation_euler.to_matrix())
    screen=(allv-np.asarray(target))@R
    mn=screen.min(0);mx=screen.max(0)
    center=(mn+mx)/2
    lens.location += Vector(R@np.array([center[0],center[1],0]))
    sc.camera.data.ortho_scale=max(mx[0]-mn[0],(mx[1]-mn[1])*res[0]/res[1])*1.095
    for at,power,size,wide,rgb in [
            ((-2.4,3.3,-1.5),335,4.6,1.72,(1,.93,.83)),
            ((1.72,2.05,1.9),317,4.5,1.3,(.69,.82,1)),
            ((-1.45,.42,2.8),87,2.3,.29,(.87,.9,1)),
            ((.1,-.46,-3),114,2,.39,(1,.68,.43)),
            ((-4.0,.3,-.3),47,2.4,2.1,(.68,.8,1)),
            ((-.8,-2.94,1.2),45,3,2,(.6,.71,.92))]:
        light(target+Vector(at),target,power,size,wide,rgb)
    sc.render.filepath=str(dest.resolve())
    bpy.ops.render.render(write_still=True)


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('--gpu',default=None)
    cli.add_argument('--samples',type=int,default=20)
    cli.add_argument('--directory',type=Path,default=MOBILE/'Armory')
    cli.add_argument('--ids',type=int,nargs='+',default=list(range(len(GUNS))))
    opts=cli.parse_args()
    opts.directory.mkdir(exist_ok=True,parents=True)
    for ix in opts.ids:
        item=GUNS[ix]
        if item['swift']=='mini':
            minigun(opts.directory/f'{ix}.png',opts.samples,opts.gpu)
            continue
        if ix<2:
            gun=Model(item)
            gun.rig(ix==1)
        else:
            from arsenal import build
            gun=build(item)
        print('Portrait',ix,item['name'],flush=True)
        portrait(gun,opts.directory/f'{ix}.png',opts.samples,opts.gpu)
