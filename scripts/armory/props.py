"""Small, original, non-interactive set dressing for the armory and the GLB kit.
All scales match the camera-space models. Y up. The chest faces -X.
"""
from math import cos, sin, pi
from arsenal import Arms
from geometry import X, Y, Z, Model
from catalog import GUNS


def crate(opened=True):
    m=Model(GUNS[2])
    # Double-wall folded case, pressed ribs, rubber lining and bright corner wear.
    m.box('army',(0,.03,0),(.86,.059,1.64),.023)
    m.box('void',(0,.067,0),(.80,.038,1.57),.012)
    for s in (-1,1):
        m.box('olive',(s*.412,.329,0),(.032,.628,1.59),.01)
        m.box('army',(0,.329,s*.798),(.84,.63,.041),.011)
        for z in (-.69,-.405,.405,.69):
            m.box('army',(s*.428,.308,z),(.038,.519,.064),.012)
        m.box('steel',(0,.435,s*.827),(.416,.123,.02),.008)
        m.tube('black',(-.194,.367,s*.862),(.194,.367,s*.862),.027)
        m.tube('rubber',(-.138,.367,s*.862),(.138,.367,s*.862),.033)
        for x in (-.18,.18):
            m.tube('steel',(x,.367,s*.862),(x,.446,s*.826),.019)
            m.knob('rim',(x,.476,s*.84),.013,(0,0,s))
        m.box('black',(s*.407,.624,0),(.062,.032,1.632),.011)
        m.box('black',(0,.624,s*.796),(.843,.032,.043),.009)
        for z in (-.575,.575):
            m.box('black',(s*.442,.532,z),(.023,.17,.111),.007)
            m.box('steel',(s*.459,.537,z),(.022,.135,.077),.006)
            m.cylinder('rim',(s*.46,.502,z),.012,.099,Z,18)
            m.knob('black',(s*.475,.584,z),.014,(s,0,0))
    # Recessed identification plate. Three cut slashes are the field kit mark.
    m.box('army',(-.438,.349,0),(.017,.19,.528),.004)
    for z in [-.114,-.013,.088]:
        m.box('ivory',(-.449,.349,z),(.006,.104,.043),.002,rx=.41)
    for s in [-1,1]:
        m.knob('rim',(-.45,.349,s*.219),.011,(-1,0,0))
        m.cylinder('blue',(.426,.644,s*.547),.034,.193,Z)
    # Put the lid on its own pivot in the stock scene, and two rows of
    # padded cartridges in the open version.
    angle=1.23 if opened else 0
    def lid(mat,x,y,z,dims,b):
        c,s=cos(angle),sin(angle)
        m.box(mat,(.427+c*x+s*y,.64-s*x+c*y,z),dims,b,rz=-angle)
    lid('army',-.427,.045,0,(.894,.089,1.686),.024)
    lid('olive',-.427,.095,0,(.773,.032,1.573),.01)
    lid('black',-.427,-.012,0,(.746,.031,1.526),.01)
    lid('army',-.427,-.032,0,(.618,.023,1.439),.009)
    for z in (-.61,-.37,.37,.61):
        lid('olive',-.427,-.05,z,(.563,.024,.065),.009)
    if opened:
        for i in range(6):
            for j in range(2):
                z=(i-2.5)*.247
                x=(j-.5)*.382
                y=.379+.028*((i+j*3)%4)
                m.box('carbon' if j==0 else 'canvas',(x,y,z),(.343,.521,.218),.014)
                m.box('rubber',(x,y+.233,z),(.362,.044,.23),.004)
                m.box('earth' if i%3 else 'red',(x,y+.265,z),(.122,.008,.153),.001)
    return m


def carton():
    m=Model(GUNS[5])
    m.box('earth',(0,.086,0),(.328,.17,.466),.009)
    m.box('black',(0,.164,0),(.315,.008,.453),.003)
    m.box('army',(-.167,.083,0),(.009,.113,.442),.003)
    for i in range(4):
        for k in range(6):
            p=((i-1.5)*.072,.138,(k-2.5)*.072)
            m.cylinder('red',p,.031,.15,Y,n=22)
            m.cylinder('brass',(p[0],.201,p[2]),.032,.034,Y,n=24)
            m.cylinder('brass',(p[0],.219,p[2]),.034,.006,Y,n=24)
            m.cylinder('steel',(p[0],.222,p[2]),.012,.003,Y,n=14)
    return m


def beacon():
    m=Model(GUNS[30])
    for z in (-.162,0,.162):
        m.box('canvas',(0,.082,z),(.321,.156,.158),.039)
    for x in (-.107,.107):
        m.box('army',(x,.084,0),(.038,.172,.482),.012)
    m.box('black',(0,.174,0),(.234,.039,.317),.016)
    m.box('steel',(0,.192,0),(.204,.025,.282),.01)
    m.box('void',(.016,.207,.019),(.142,.012,.204),.004)
    m.box('lens',(.016,.214,.019),(.129,.007,.19),.002)
    for z in (-.073,-.039,-.005):
        m.box('amber',(-.076,.212,z),(.023,.019,.018),.004)
    m.box('orange',(-.076,.212,.076),(.027,.019,.071),.005)
    return m


def puck():
    m=Model(GUNS[17])
    m.turn('olive',(0,0,0),[(0,.219),(.018,.237),(.082,.237),
                           (.1,.217),(.103,.174),(.114,.17),(.114,.091),(.122,.088)],Y,56)
    m.cylinder('black',(0,.126,0),.066,.009,Y,36)
    m.cylinder('lens',(0,.131,0),.052,.009,Y,36)
    for k in range(8):
        a=k*pi/4
        m.knob('steel',(.193*sin(a),.102,.193*cos(a)),.011,Y)
    m.ring('amber',(0,.132,0),.057,.0025,Y)
    return m


def marker():
    m=Model(GUNS[2])
    for s in (-1,1):
        for d in (-1,1):
            m.tube('steel',(d*.142,0,s*.248),(0,.285,s*.216),.009)
            m.box('rubber',(d*.142,.008,s*.248),(.036,.014,.034),.004)
    for k in range(-2,3):
        m.box('olive',(.013*k*k,.31,k*.142),(.046,.287,.145),.01,ry=.177*k)
    for z in (-.059,.02,.099):
        m.box('ivory',(-.026,.314,z),(.009,.096,.034),.002,rx=.41)
    return m


def kit():
    yield 'Field_case_open',crate()
    yield 'Field_case',crate(False)
    yield 'Shell_carton',carton()
    yield 'Team_beacon',beacon()
    yield 'Capture_disc',puck()
    yield 'Team_marker',marker()
    for name,key in [('Long_optic',26),('Short_optic',22),('Reflex',7)]:
        m=Arms(GUNS[key])
        m.optic(scope=key!=7,pistol=key==7)
        yield name,m
    for name,bend in [('Straight_mag',.018),('Curved_mag',.152)]:
        m=Arms(GUNS[2])
        m.magazine(z=0,bend=bend,top=-.017)
        m.shell((0,-.014,0))
        yield name,m
    m=Arms(GUNS[30])
    for i in range(9):
        m.shell((0,i*.034,0))
        m.cylinder('steel',(0,i*.034,.007),.018,.029,Z,16)
    yield 'Belt',m
    m=Arms(GUNS[2])
    m.shell((0,0,0))
    yield 'Loose_round',m
