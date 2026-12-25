"""Author the non-skinned portion of Popback's first-person motion library.

Y up, looking along -Z. Float keyframes in seconds are shared by both clients,
and by the glTF export. They are relative to the grip, not to the camera.
"""
import struct
from math import cos, sin, pi
import numpy as np
from catalog import GUNS, MOBILE
from geometry import X, Y, Z, rot

CHANNELS = 21
RATE = 60
DRAW, IDLE, WALK, FIRE, RELOAD = range(5)


def smooth(t, lo, hi):
    f = max(0., min(1., (t-lo)/(hi-lo)))
    return f*f*(3-2*f)


def duration(item, clip):
    if clip == RELOAD: return float(item["reload"])
    if clip == FIRE:
        return dict(pump=.61,spas=.35,bolt=.87,anti=.48,wheel=.32,cylinder=.44,rocket=.51,
                    frag=.95,ball=.95,can=.95).get(item["action"],.29)
    return (.46, 3.6, .84)[clip]


def sample(item, clip, seconds):
    """Base xyz, base Euler, support xyz, support Euler, magazine xyz,
    slide Z, trigger pressure, pump Z, barrel pitch, cylinder roll, bolt roll.
    Rotating barrels are driven by a flywheel, independent of the trigger clip.
    """
    p = np.zeros(CHANNELS,dtype=np.float32)
    a = item['action']
    group = int(item['group'])
    long = 1 <= group < 7
    big = group in (4,5,6)
    drum = a in ('drum','drum12','rpd')
    belt = a in ('belt','rotary')
    pump = a in ('pump','spas')
    wheel = a in ('wheel','cylinder')
    hinge = a in ('coach','tube')
    recoil = float(item['recoil'])
    length = duration(item,clip)
    t = min(length,max(0.,seconds))
    def s(x,y): return smooth(t,x,y)
    def pulse(x,y,z,w): return s(x,y)-s(z,w)

    if clip == DRAW:
        ready = 1-s(0,.36)+.05*pulse(.18,.26,.26,.46)
        overshoot = pulse(.22,.35,.35,.46)
        p[:3] = (.16*ready,-.64*ready+.025*overshoot,.18*ready)
        p[3:6] = (-.46*ready+.048*overshoot,.19*ready,-.395*ready)
    elif clip == IDLE:
        phase=2*pi*t/length
        p[:3]=(.0037*sin(phase),.007*sin(phase-.45),.003*cos(phase))
        p[3:6]=(.0038*sin(phase-.88),.0025*sin(phase-.35),-.002*cos(phase+.16))
    elif clip == WALK:
        phase=2*pi*t/length
        weight=.75 if big else 1.
        p[:3]=(-.024+weight*.042*sin(phase),.037-.023*cos(phase*2-.38),.045+.031*sin(phase*2))
        p[3:6]=(.151+weight*.029*sin(phase*2-.33),-.099+.035*sin(phase+.65),
                -.128+weight*.052*sin(phase-.47))
    elif clip == FIRE:
        if group==7:
            wind=pulse(0,.13,.13,.25)
            reach=pulse(.13,.265,.31,.78)
            fall=pulse(.33,.74,.78,.95)
            p[:3]=(.14*wind-.23*reach,.24*reach-.12*wind-.53*fall,-.68*reach)
            p[3:6]=(.36*wind-.46*reach-.22*fall,.09*wind,-.22*reach)
            return p
        cycle=min(.058,int(item['ms'])*.28/1000)
        kick=recoil*(pulse(0,cycle,cycle,3*cycle)-.125*pulse(1.4*cycle,3*cycle,3*cycle,5*cycle))
        trigger=pulse(0,cycle*.7,cycle,cycle*2.48)
        p[:3]=(-.003*kick,.016*kick,.067*kick)
        p[3:6]=(.108*kick,.013*kick,.022*kick)
        p[15]=.088*trigger
        p[16]=trigger
        if a=='bolt':
            lift=pulse(.17,.30,.63,.78)
            p[15]=.156*pulse(.28,.44,.51,.67)
            p[20]=.57*lift
            p[5]-=.072*lift
            p[4]+=.038*lift
        elif wheel:
            p[19]=2*pi/int(item['rounds'])*s(.006,.082 if a=='wheel' else .208)
            p[15]=.033*trigger
        elif pump:
            if a=='pump':
                p[17]=.196*pulse(.128,.301,.345,.545)
                p[15]=.65*p[17]
                p[3]-=.038*pulse(.12,.298,.32,.61)
                p[8]=p[17]
            else:
                p[17]=.033*trigger
                p[8]=p[17]
        elif a=='rotary':
            p[15]=0
    else:
        # Reload trajectories are specified as fractions to match each
        # magazine timer, including automatic reload on the final shot.
        t/=length
        lean=pulse(0,.252,.664,1)
        insert=pulse(.63,.695,.695,.79)
        hand=pulse(.028,.227,.733,.941)
        drop=pulse(.214,.425,.48,.689)
        lift=pulse(.142,.28,.71,.873)
        curl=pulse(.068,.192,.77,.934)
        p[:3]=((.102 if long else .074)*lean,(.169 if long else .237)*lean+.023*insert,-.177*lean)
        p[3:6]=(.065*lean-.032*insert,(.43 if long else .57)*lean,.27*lean-.029*insert)
        # Target palm pivot and travel of the box or shell. Grip-space
        # translation compensates for the offset of the glove from its pivot.
        palm=np.array((-.085,-.126,-.467) if long else (-.129,-.193,.086))
        target=np.array((-.077,-.323,-.251))
        angle=np.array((-.27,-.052,-.144))*hand
        travel=np.array((-.04,-.335,.077))*drop
        if a in ('pistol','rig'):
            target=np.array((-.096,-.458,.271))
            travel=np.array((-.019,-.213,.077))*drop
            angle=np.array((-.09,-.018,.193))*hand
            p[15]=.084*pulse(.72,.807,.807,.874)
        elif a in ('mac','uzi','mp7'):
            target[1:]=(-.494,.173)
            travel=np.array((-.065,-.256,.056))*drop
        elif a=='bull':
            target[2]=.255
            angle[1]=-.37*hand
        elif a=='ak':
            target[2]=-.298
            travel[2]=-.095*drop
        elif a in ('mp','vector'):
            target[2]=-.194
        elif drum or belt:
            target[0]=-.221 if belt else -.187
            target[1]=-.365
            target[2]=-.223
            travel=np.array((-.182,-.335,.042))*drop
            angle[2]=-.41*hand
        elif wheel:
            travel=np.zeros(3)
            p[19]=2*pi*s(.289,.645)
            target=np.array((-.251,-.189,-.325) if long else (-.227,-.168,-.084))
            angle=np.array((.064,-.765,.19))*hand
            p[3]=-.228*lean+.117*insert
            p[4]=.54*lean
            p[5]=-.064*lean
            p[12]=(-.226 if long else -.154)*lift
            hand*=.94+.06*sin(4*pi*t)
        elif pump:
            load=pulse(.192,.33,.34,.497)+pulse(.501,.598,.608,.75)
            travel=np.array((-.047,-.172,.129))*load
            target=np.array((-.079,-.169,-.227))
            p[17]=.146*pulse(.774,.835,.84,.936)
            p[5]=.67*lean
            p[15]=.72*p[17]
        elif hinge:
            p[18]=-.587*lift
            travel=np.array((-.023,.185,.272))*drop
            target=np.array((-.095,.016,-.306 if a=='coach' else -.121))
            angle=np.array((.19,.011,-.28))*hand
            p[3]=.18*lean
            p[5]=.31*lean
        elif a=='rocket':
            target=np.array((-.134,.014,-.984))
            # The previous projectile has left the launcher. The new round
            # approaches from the outside, then moves into the front cradle.
            drop=1-s(.476,.712)
            travel=np.array((-.15,-.207,-.754))*drop
            p[4]=.724*lean
            p[5]=.17*lean
        elif group==4:
            target[1]=-.256
        if not wheel:
            p[12:15]=travel
        # Clear the front grip before meeting the next attachment point.
        outward=(pulse(.018,.138,.138,.243)+pulse(.734,.837,.837,.966))
        orient=rot(Z,angle[2]) @ rot(Y,angle[1]) @ rot(X,angle[0])
        p[6:9]=palm-orient@palm+(target-palm)*hand+travel*hand+np.array((-.132,-.091,0))*outward
        p[8]+=p[17]*(1-hand)
        p[9:12]=angle
        if a in ('ak','ar','g3','scar','mp','anti','svd','belt','bolt'):
            p[15]=.102*pulse(.727,.802,.81,.869)
        if a=='bolt':
            p[20]=.51*pulse(.688,.759,.851,.935)
    return p


def library(path):
    # Header magic, channel count, then 5 length-prefixed clips per wire ID.
    with path.open('wb') as output:
        output.write(struct.pack('<4sIII',b'PBA1',CHANNELS,len(GUNS),5))
        for item in GUNS:
            for clip in range(5):
                seconds=duration(item,clip)
                times=np.linspace(0,seconds,round(RATE*seconds)+1)
                keys=np.asarray([sample(item,clip,x) for x in times],dtype='<f4')
                assert np.isfinite(keys).all()
                output.write(struct.pack('<If',len(keys),seconds))
                output.write(keys.tobytes())


if __name__=='__main__':
    library(MOBILE/'motion.pba')
