"""Tabletop portrait of the Popback meshes. No backplate or third-party scenery."""
import argparse
from math import pi, radians
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
import numpy as np

import arsenal
from catalog import GUNS
from geometry import Model, X, Y, Z, rot
import props
import studio


def stand(model, depth, right, yaw=0, side=False, height=0, pitch=0):
    # Use the same scale throughout. Seat even asymmetric objects on the bench.
    r=rot(Y,radians(yaw)) @ rot(X,radians(pitch)) @ rot(Z,-pi/2 if side else 0.)
    v=np.vstack([b[0] for b in model.batches.values()]) @ r.T
    lo,hi=v.min(axis=0),v.max(axis=0)
    mid=(lo+hi)/2
    shift=(depth-mid[0],height-lo[1],right-mid[2])
    orientation=Matrix(r.tolist()).to_euler()
    for obj in studio.assemble(model):
        obj.rotation_euler=orientation
        obj.location=shift


def layout():
    kit=dict(props.kit())
    # Blued steel tool bench with inset joints and a narrow edge strip.
    bench=Model(GUNS[2])
    bench.box('void',(0,-.21,0),(9,.27,9),.02)
    for x in (-3.2,0,3.2):
        for z in (-3.82,0,3.82):
            bench.box('carbon',(x,-.04,z),(3.19,.08,3.81),.009)
            for s in (-1,1):
                for t in (-1,1):
                    p=(x+s*1.495,0,z+t*1.81)
                    bench.cylinder('black',p,.027,.003,Y,24)
                    bench.knob('steel',p,.016,Y)
    studio.assemble(bench)
    stand(kit['Field_case_open'],1.24,-1.75,8)
    stand(kit['Shell_carton'],.79,1.49,-24)
    stand(kit['Team_beacon'],.89,.71,-14)
    stand(kit['Long_optic'],1.23,1.32,-7)
    stand(kit['Capture_disc'],-.04,2.11,12)
    stand(arsenal.build(GUNS[6]),.97,-.25,16)
    stand(arsenal.build(GUNS[39]),1.21,.12,-7)
    stand(arsenal.build(GUNS[2]),.088,.025,-20,True)
    stand(arsenal.build(GUNS[8]),-.785,-1.06,18,True)
    stand(kit['Curved_mag'],-.83,.67,-22,True)
    stand(kit['Curved_mag'],-.98,1.14,-28,True)
    stand(kit['Reflex'],-.27,-1.81,16)
    stand(kit['Belt'],-.27,1.66,30,True)
    for x,z,yaw in [(-1.18,-.36,-15),(-1.22,-.16,49),(-.81,.22,24),
                    (-1.07,.33,76),(-.63,-1.77,71),(-.48,-1.62,10),
                    (-1.27,1.56,-19),(-1.15,1.7,70)]:
        stand(kit['Loose_round'],x,z,yaw)
    for x,z in [(-.81,-.055),(-.79,.017),(-.737,-.02)]:
        stand(kit['Loose_round'],x,z,pitch=90)


def render(path,samples,gpu,width):
    sc=studio.setup(samples,gpu,(width,round(width*9/16)),alpha=False)
    sc.world.node_tree.nodes['Background'].inputs[1].default_value=.19
    sc.view_settings.exposure=.06
    layout()
    target=(0,.09,0)
    lens=studio.camera(Vector((-4.55,6.75,-.47)),target,4.48)
    lens.data.type='PERSP'
    lens.data.lens=58
    studio.light((-2.55,3.42,-2.55),(-.28,0,-.35),182,1.85,1.3,(1,.86,.72))
    studio.light((2.95,1.92,.75),target,171,2.7,.51,(.70,.83,1))
    studio.light((-.37,1.76,3.15),target,95,1.2,.15,(1,.84,.66))
    spot=bpy.data.lights.new('High window','SPOT')
    spot.energy=1290
    spot.spot_size=radians(49)
    spot.spot_blend=.37
    spot.shadow_soft_size=.04
    spot.color=(1,.9,.72)
    src=studio.obj('High window',spot)
    src.location=Vector((.58,2.88,-1.68))
    src.rotation_euler=(Vector((-.26,0,.05))-src.location).to_track_quat('-Z','Y').to_euler()
    if path.suffix.lower() in ('.jpg','.jpeg'):
        sc.render.image_settings.file_format='JPEG'
        sc.render.image_settings.quality=96
    sc.render.filepath=str(path.resolve())
    bpy.ops.render.render(write_still=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('output',type=Path)
    p.add_argument('--samples',type=int,default=64)
    p.add_argument('--gpu',default=None)
    p.add_argument('--width',type=int,default=1920)
    args=p.parse_args()
    render(args.output,args.samples,args.gpu,args.width)
