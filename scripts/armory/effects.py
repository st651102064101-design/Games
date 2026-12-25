"""Build tiny shared camera-space burst volumes and loose props.
The core, tips and corona are separate materials for alpha falloff in the app.
"""
import numpy as np
from math import sin,cos,pi
from geometry import PALETTE, Model, Z
from catalog import MOBILE

PALETTE.update({
    'flareTip': ('ff8526',0,.4,8),
    'flareHot': ('fffbc5',0,.4,9),
    'corona': ('ff9a32',0,.4,10)
})


def flare(style):
    m=Model()
    # Light leaves the muzzle along -Z. Tip the lobes slightly forward so
    # the flash still has a shape in both sighted and canted camera views.
    m.turn('flareHot',(0,0,.01),[(0,.016),(.032,.064),(.098,.041),(.213,.001)],(0,0,-1),n=12)
    angles=((14,131,202,294,342),(1,34,153,185,256,320),(54,80,108,246,288))[style]
    for j,deg in enumerate(angles):
        t=deg*pi/180
        length=(.127,.087,.175,.096,.155,.106)[j]*(1.43 if style==1 else 1.)
        if style==1 and j not in (0,3): length*=.52
        if style==2 and j==1:length*=2.6
        axis=(cos(t),sin(t),-.31-.19*sin(t*5))
        m.turn('flareTip',(0,0,-.052),[(.024,.031),(.077,.022),(length+.037,0)],axis,n=7)
        m.turn('flareHot',(0,0,-.047),[(.015,.028),(.062,.02),(length*.63+.025,0)],axis,n=7)
    # Concentric rings let both renderers interpolate the same soft falloff.
    m.turn('corona',(0,0,-.053),[(.0003*i,.235*(1-i/10)) for i in range(11)],n=24,closed=False)
    return m


def brass(style):
    m=Model()
    # The model is centered on its tumble axis.
    r,l=((.019,.042),(.016,.064),(.027,.074))[style]
    m.turn('brass' if style!=2 else 'red',(0,0,0),[(-l,r),(-l+.006,r),(-l+.009,r*.86),
        (-l+.014,r),(l*.58,r),(l*.82,r*(.68 if style==1 else 1.)),(l,r*(.68 if style==1 else 1.)),
        (l,r*(.55 if style==1 else .9)),(.69*l,r*.5)],n=16)
    m.cylinder('brass',(0,0,-l+.006),r*1.075,.017,n=16)
    m.cylinder('copper',(0,0,-l-.003),r*.47,.003,n=12)
    if style==2:m.cylinder('brass',(0,0,-l+.018),r*1.022,.031,n=18)
    return m


def tracer():
    m=Model()
    m.turn('copper',(0,0,0),[(-.064,.0005),(-.044,.011),(-.018,.017),(.031,.017),(.036,.013)],n=12)
    m.turn('flareHot',(0,0,0),[(.032,.011),(.042,.014),(.136,0)],n=9)
    return m


if __name__=='__main__':
    out=MOBILE/'Effects'
    out.mkdir(exist_ok=True)
    for i in range(3):
        flare(i).mobile_file(out/f'flare{i}.pbw')
        brass(i).mobile_file(out/f'case{i}.pbw')
    tracer().mobile_file(out/'tracer.pbw')
