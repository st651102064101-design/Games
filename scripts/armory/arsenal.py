"""Original articulated game models, in camera space. Co-locate the trigger pivot
and the support hand across the inventory so the two mobile clients can share
a single articulated pair of gloves. Stocks and accessories are full length in
the product views and omitted behind the camera in first person.
"""
from catalog import GUNS, MOBILE
from geometry import Model, X, Y, Z, cos, sin, pi, sqrt, np
import argparse

FRAME, SLIDE, SUPPORT, MAG, TRIGGER, THROW = range(6)
SPIN, PUMP, HINGE, WHEEL = 36,37,38,39
WOOD = ('walnut','rose','darkwood')


class Arms(Model):
    def __init__(self,item,mobile=False):
        super().__init__(item,mobile)
        self.action=item['action']
        self.key=item['swift']
        self.finish=item['finish']
        self.end=-float(item['muzzle'])
        self.group=int(item['group'])

    def grip(self,finish='carbon',auto=False,offset=0,slant=.102,short=False):
        # A backstrap with palm swell, inset side panels and heel cap.
        back=.265+offset
        front=.073+offset
        bottom=-.464 if short else -.569
        pts=[(front,-.114),(front+.002,-.201),(front-.013,-.217),
             (front+slant*.81,bottom+.083),(front+slant-.013,bottom+.026),
             (front+slant,bottom),(back+slant+.01,bottom+.01),
             (back+slant+.024,bottom+.042),(back+slant*.75,-.329),
             (back+.019,-.237),(back+.02,-.188),(back+.055,-.14),(back+.041,-.087)]
        self.profile('black' if auto else finish,pts,.135,b=.017)
        sides=[(front+.014,-.19),(back-.012,-.19),(back+.012,-.272),
               (back+slant-.001,bottom+.036),(front+slant+.014,bottom+.029)]
        for s in [-1,1]:
            self.profile(finish,sides,.014,x=s*.07,b=.004)
            for y,k in [(-.233,.12),(bottom+.073,.84)]:
                self.knob('steel',(s*.079,y,(back+front)/2+k*slant),.015,(s,0,0))
            steps=6 if self.mobile else 16
            for i in range(steps):
                t=(i+.5)/steps
                self.box('darkwood' if finish in WOOD else 'rubber',
                    (s*.078,-.259+(bottom+.378)*t,(back+front)/2+(.22+.65*t)*slant),
                    (.003,.0065,.138),.0006,rx=.067)
        if auto:
            self.box('steel',(0,bottom+.005,(front+back)/2+slant),(.13,.182,.16),.006,MAG,rx=-.241)
            self.box('black',(0,bottom-.025,(front+back)/2+slant),(.158,.041,.231),.009,MAG,rx=.045)

    def trigger(self,guard='black',dx=0):
        self.profile(guard,[(.105,-.246),(-.061,-.242),(-.118,-.214),(-.13,-.094),
            (-.092,-.097),(-.085,-.198),(-.054,-.212),(.074,-.219),(.10,-.203)],.049,b=.004)
        self.profile('steel',[(.025,-.086),(.014,-.116),(.019,-.148),(.044,-.179),
            (.065,-.19),(.052,-.195),(.017,-.184),(-.013,-.147),(-.015,-.086)],
            .027,x=dx,b=.003,j=TRIGGER)

    def rail(self,start,end,y=.111,width=.111,j=0,step=.043):
        self.box('black',(0,y-.012,(start+end)/2),(width*.68,.027,end-start),.004,j)
        count=max(2,round((end-start)/step))
        step=(end-start)/count
        for k in range(count):
            self.box('blue',(0,y,(k+.5)*step+start),(width,.015,step*.59),.003,j)

    def brake(self,r=.052,length=.149,j=0,ports=3,body='blue',axis=.03):
        tip=self.end
        self.turn(body,(0,axis,tip),[(0,r*.92),(.004,r),(.016,r),(.018,r*.92),
                  (length*.84,r*.92),(length*.86,r),(length-.004,r),(length,r*.85),
                  (length,r*.59),(0,r*.59),(0,r*.92)],n=36,j=j,closed=False)
        self.cylinder('void',(0,axis,tip+.041),r*.585,.004,n=28,j=j)
        for side in (-1,1):
            for i in range(ports):
                self.box('void',(side*r*.909,axis,tip+length*(.235+i*.478/max(1,ports-1))),
                         (r*.052,r*.58,.016),.002,j,rx=-.15)

    def sporter(self,mat,rear):
        # Traditional curved wrist. The trigger, support hand and sightline
        # stay at the same anchors as the synthetic competition stocks.
        wood=mat in WOOD
        outline=[(.062,-.124,.058,.024),(.091,-.126,.075,.046),
            (.16,-.111,.082,.095),(.228,-.118,.087,.122),
            (.295,-.132,.089,.157),(.352,-.123,.088,.178),
            (.395,-.139,.079,.175),(.43,-.142,.074,.153),
            (.466,-.117,.069,.101),(.493,-.101,.067,.077),
            (.529,-.093,.069,.068),(.562,-.087,.071,.071),
            (.605,-.074,.075,.088),(.66,-.062,.079,.117),
            (.702,-.054,.082,.136),(rear-.199,-.091,.088,.157),
            (rear-.038,-.109,.085,.183),(rear-.005,-.11,.081,.181)]
        self.loft(mat,outline[:8] if self.mobile else outline,.76)
        if self.mobile:return
        # Curved butt pad, line spacer, inset checkering and sling eye.
        self.loft('steel',[(rear-.008,-.11,.083,.182),(rear+.002,-.11,.083,.182)])
        self.loft('rubber',[(rear,-.11,.084,.183),(rear+.018,-.11,.086,.186),
            (rear+.045,-.11,.084,.185),(rear+.057,-.11,.077,.175)])
        for s in [-1,1]:
            self.profile('darkwood' if wood else 'army',
                [(.249,-.109),(.361,-.045),(.441,-.104),(.376,-.209),(.312,-.193)],
                .007,x=s*.081,b=.002)
            self.knob('black',(s*.085,-.121,.333),.014,(s,0,0))
            if wood:
                for i in range(9):
                    self.box('walnut',(s*.086,-.139,.307+i*.009),(.002,.061,.003),.0004,rx=.55)
        self.ring('steel',(0,-.261,rear-.138),.024,.004,X)

    def stock(self,style='full',mat='carbon',rear=1.15,base=.303):
        if self.mobile:return
        if style=='wire':
            for s in [-1,1]:
                for y in [-.11,.046]:
                    self.tube('steel',(s*.052,y,base),(s*.047,y-.024,rear-.02),.012)
                self.beam('blue',(s*.047,.022,rear-.02),(s*.047,-.134,rear-.02),.041,.031)
            self.box('rubber',(0,-.073,rear),(.139,.301,.039),.009)
        elif style=='buffer':
            self.cylinder('blue',(0,.018,(base+rear)/2),.048,rear-base)
            for i in range(4):
                self.cylinder('black',(0,.018,base+i*.042),.053,.024)
            self.profile(mat,[(rear-.436,.081),(rear-.37,.099),(rear-.019,.099),
                (rear,.043),(rear-.011,-.193),(rear-.04,-.223),(rear-.114,-.215),
                (rear-.207,-.119),(rear-.38,-.061),(rear-.442,-.053)],.149,b=.013)
            for s in [-1,1]:
                self.box('polymer',(s*.072,.033,rear-.232),(.035,.081,.39),.015)
                self.knob('steel',(s*.074,-.093,rear-.16),.019,(s,0,0))
                self.beam('black',(s*.075,-.053,rear-.364),(s*.075,-.139,rear-.099),.018,.017)
            self.box('rubber',(0,-.066,rear+.006),(.158,.318,.054),.013,rx=.047)
        elif style=='skeleton':
            self.beam(mat,(0,.044,base),(0,.018,rear),.128,.082)
            self.beam(mat,(0,-.09,base+.034),(0,-.201,rear),.069,.042)
            self.beam('rubber',(0,.079,rear),(0,-.258,rear-.011),.118,.067)
            self.box('black',(0,-.037,base+.016),(.142,.205,.066),.007)
            self.box('carbon',(0,.086,rear-.24),(.157,.083,.293),.017)
        else:
            self.profile(mat,[(base,-.091),(base,.078),(base+.12,.066),
                (rear-.281,.063),(rear-.104,.078),(rear,.081),
                (rear+.009,-.206),(rear-.024,-.248),(rear-.105,-.26),
                (rear-.362,-.143),(base+.146,-.125)],.165,b=.021)
            for side in [-1,1]:
                self.profile('darkwood' if mat in WOOD else 'black',
                    [(base+.159,-.061),(rear-.086,-.098),(rear-.062,-.073),(rear-.083,-.057)],
                    .003,x=side*.082,b=.001)
                self.knob('steel',(side*.083,-.015,base+.125),.012,(side,0,0))
            self.box('rubber',(0,-.084,rear+.009),(.172,.349,.037),.011,rx=.069)
        self.box('black',(0,-.008,base+.018),(.17,.187,.055),.006)

    def optic(self,scope=False,pistol=False):
        # The reticle and the counter are supplied by the app. The scope is
        # hollow across its entire length to keep the camera sightline clear.
        y=.17 if pistol else .222
        j=SLIDE if pistol and self.action!='wheel' else FRAME
        if scope:
            a=-.544 if self.key!='aug' else -.317
            b=.225
            self.turn('blue',(0,y,0),[(a,.106),(a+.014,.112),(a+.122,.108),
                (a+.216,.071),(b-.245,.071),(b-.189,.089),(b-.015,.089),(b,.086),
                (b,.06),(a,.06),(a,.106)],n=48,closed=False)
            for z,r,h in [(a+.023,.114,.025),(a+.104,.113,.018),(b-.12,.093,.06),
                          (b-.034,.096,.062),(b,.089,.014),(-.041,.080,.068)]:
                self.cylinder('black',(0,y,z),r,h,n=44,b=.003,hole=r*.785 if r>=.086 else .065)
            for z in [-.148 if a<-.4 else -.098,.006]:
                self.box('black',(0,.123,z),(.14,.044,.073),.005)
                self.cylinder('steel',(0,y,z),.081,.043,n=36,hole=.066)
                for s in [-1,1]:
                    self.knob('rim',(s*.075,.134,z),.013,(s,0,0))
            for axis in [X,Y,(-1,0,0)]:
                self.cylinder('blue',np.array((0,y,-.046))+np.array(axis)*.098,.041,.049,axis)
                self.cylinder('black',np.array((0,y,-.046))+np.array(axis)*.126,.045,.021,axis)
            for i in range(6):
                self.cylinder('steel',(0,y,b-.021-i*.014),.097,.005,n=40,hole=.087)
            if not self.mobile:
                self.cylinder('lens',(0,y,a+.026),.08,.004,n=48)
        elif not self.mobile:
            z=.294 if pistol else .033
            w=.082 if pistol else .101
            self.box('black',(0,y-.068,z),(.152,.049,.12),.012,j)
            for s in [-1,1]:
                self.box('blue',(s*(w-.009),y,z),(.018,.101,.075),.006,j)
                self.knob('rim',(s*(w+.001),y-.026,z),.011,(s,0,0),j=j)
            self.box('blue',(0,y+.052,z),(2*w,.014,.072),.005,j)
            self.box('lens',(0,y,z),((w-.017)*2,.095,.004),.001,j)
        elif not pistol:
            self.box('black',(0,.123,.03),(.117,.031,.119),.003)

    def magazine(self,z=-.221,depth=.195,length=.399,bend=.023,mat='blue',ribs=3,top=-.084):
        # Arc built with consistent side grooves, base plate and follower.
        def center(t):
            return z-bend*t*t-.022*t,top-length*t
        pts=[(center(t)[0]+s*depth*.5,center(t)[1]) for s in (-1,1)
             for t in ([0,.36,.66,1] if s==-1 else [1,.66,.36,0])]
        self.profile(mat,pts,.118,b=.006,j=MAG)
        base,y=center(1)
        self.box('black',(0,y-.006,base),(.132,.033,depth+.024),.005,MAG,rx=.044-bend*.214)
        for s in [-1,1]:
            for i in range(ribs):
                dz=(i-(ribs-1)*.5)*depth/(ribs+1)
                for t1,t2 in [(.144,.42),(.42,.69),(.69,.938)]:
                    a,b=center(t1),center(t2)
                    self.beam('black',(s*.059,a[1],a[0]+dz),(s*.059,b[1],b[0]+dz),.007,.012,.001,MAG)
        self.box('black',(0,top-.024,z),(.139,.049,depth+.015),.005,MAG)

    def drum(self,z=-.237,r=.193,mat='black'):
        self.box('steel',(0,-.166,z),(.142,.20,.138),.006,MAG)
        for side in [-1,1]:
            self.cylinder(mat,(0,-.319,z+side*.054),r,.115,n=52,j=MAG,b=.009)
            self.cylinder('blue',(0,-.319,z+side*.108),r*1.027,.021,n=52,j=MAG)
            self.cylinder('black',(0,-.319,z+side*.121),r*.44,.022,n=44,j=MAG)
            self.knob('steel',(0,-.319,z+side*.132),.026,(0,0,side),j=MAG)
        for k in range(12):
            a=k*pi/6
            self.box('blue',(r*sin(a),-.319+r*cos(a),z),(.018,.009,.192),.002,MAG,rz=-a)

    def controls(self,z=.06,half=.094):
        for sign in (-1,1):
            x=sign*half
            for p,h,r in [(z+.166,-.042,.015),(z-.167,-.063,.014),(z-.077,.026,.011)]:
                self.knob('rim',(x,h,p),r,(sign,0,0))
            self.cylinder('black',(x,-.049,z+.023),.027,.018,X,24)
            self.box('steel',(x+sign*.011,-.05,z-.012),(.024,.019,.083),.005,rx=.132)
            self.box('red',(x+sign*.003,-.018,z+.039),(.004,.009,.014),.001)
            self.box('white',(x+sign*.003,-.018,z+.015),(.004,.007,.009),.001)
            self.box('void',(x,.031,z-.177),(.008,.053,.231),.007)
            self.box('steel',(x+sign*.003,.031,z-.131),(.009,.043,.137),.005,SLIDE)
            self.box('black',(x+sign*.015,.017,z-.062),(.041,.054,.053),.006,SLIDE)
            self.box('blue',(x+sign*.045,.017,z-.066),(.041,.034,.067),.005,SLIDE)

    def long_body(self,mat,front=-.322,top=.101):
        self.profile(mat,[(front,-.106),(front+.017,-.129),(-.117,-.126),(-.072,-.098),
            (.057,-.101),(.114,-.143),(.248,-.141),(.263,-.105),(.341,-.093),
            (.36,-.069),(.36,top-.021),(.336,top),(front+.026,top),(front,top-.023)],
            .183,b=.011)
        self.box('black',(0,-.113,-.204),(.188,.058,.213),.01)
        self.box('black',(0,.008,.361),(.183,.174,.054),.012)
        self.box('steel',(0,.004,.386),(.186,.155,.014),.004)
        self.box('rubber',(0,-.101,.312),(.161,.079,.122),.017)
        self.trigger()
        self.controls()
        for side in (-1,1):
            self.box('black',(side*.092,.073,.029),(.008,.009,.565),.001)
            self.box('black',(side*.092,-.01,.177),(.008,.032,.13),.004)
            if not self.mobile:
                for i in range(3):
                    self.box('rim',(side*.096,.003-.006*i,.183),(.001,.002,.057-i*.009),.0002)

    def handguard(self,start,end,mat='polymer',height=.207,style='vent',j=0):
        z=(start+end)/2
        length=end-start
        self.box(mat,(0,-.005,z),(.19,height,length),.022,j)
        self.box('black',(0,-.004,start+.009),(.198,height+.005,.033),.007,j)
        self.box('black',(0,-.004,end-.009),(.198,height+.005,.028),.007,j)
        if style=='flute':
            for i in range(1,round(length/.044)):
                t=start+i*length/round(length/.044)
                self.box(mat,(0,-.009,t),(.197,height+.01,.021),.004,j)
        if style=='rail':
            self.rail(start,end,j=j)
        for s in [-1,1]:
            if style=='rail':
                self.box('black',(s*.098,-.009,z),(.012,.059,length-.065),.004,j)
                for t in np.arange(start+.055,end-.045,.046):
                    self.box('steel',(s*.111,-.009,t),(.021,.069,.024),.003,j)
            elif style!='flute':
                slots=max(2,round((length-.045)/.112))
                rows=[.041,-.047] if style=='vent' else [.047]
                for y in rows:
                    for i in range(slots):
                        t=start+.024+(length-.048)*(i+.5)/slots
                        self.box('void',(s*.095,y,t),(.006,.027,(length-.048)/slots*.76),.009,j)
            self.knob('rim',(s*.101,-.011,end-.023),.012,(s,0,0),j=j)

    def barrel(self,base=-.67,radius=.037,brake=.145,mat='blue'):
        self.cylinder(mat,(0,.03,(self.end+.022+base)/2),radius,base-self.end-.022,n=32)
        self.cylinder('black',(0,.03,base-.025),radius*1.22,.053,n=32)
        if brake:
            self.brake(max(.049,radius*1.24),brake,body='blue')
        else:
            self.cylinder('black',(0,.03,self.end+.023),radius*1.055,.049,hole=radius*.79)
            self.cylinder('void',(0,.03,self.end+.005),radius*.79,.004)

    def front_sight(self,z,h=.139):
        self.cylinder('black',(0,.03,z),.059,.071)
        self.beam('blue',(0,.065,z-.023),(0,h,z),.045,.03)
        self.beam('blue',(0,.058,z+.082),(0,h,z+.01),.031,.026)
        for side in [-1,1]:
            self.box('black',(side*.021,h,z),(.011,.041,.013),.001)
        self.box('rim',(0,h-.008,z),(.008,.032,.009),.001)

    def assault(self):
        key,act,mat=self.key,self.action,self.finish
        tube=self.end
        body='blue' if act in ('ak','g3') or mat in WOOD else mat
        self.grip(mat if act in ('scar','ak') else 'carbon')
        self.long_body(body)
        if act=='ak':
            if key!='rifle': self.stock('skeleton','steel')
            elif not self.mobile:
                self.loft(mat,[(.319,-.011,.079,.092),(.395,-.013,.082,.099),
                    (.519,-.024,.073,.082),(.56,-.031,.072,.076),
                    (.615,-.034,.071,.086),(.692,-.032,.078,.112),
                    (.79,-.043,.084,.141),(1.115,-.091,.089,.171),
                    (1.157,-.093,.084,.171)],.65)
                self.loft('black',[(1.152,-.093,.085,.172),(1.173,-.093,.085,.17),
                   (1.181,-.093,.08,.16)],.65)
                for s in (-1,1):
                    self.knob('black',(s*.08,-.026,.403),.013,(s,0,0))
                    self.ring('steel',(s*.086,-.047,1.042),.028,.004,X)
                    self.knob('blue',(s*.085,-.05,1.05),.021,(s,0,0))
            self.magazine(z=-.219,depth=.18,length=.438,bend=.145,mat='blue',ribs=4)
            self.cylinder('black',(0,.046,.003),.072,.73,n=32)
            for side in (-1,1):
                self.box('steel',(side*.094,-.029,.192),(.009,.023,.184),.004,rx=.035)
                self.box('black',(side*.095,-.064,-.223),(.01,.038,.10),.006)
                for i in range(4):self.knob('steel',(side*.092,-.073,.142+i*.041),.008,(side,0,0))
            self.rail(-.237,.182,.126)
            z=-.956 if key=='rifle' else -.791
            self.barrel(z+.079,radius=.031,brake=.14)
            self.box('black',(0,-.016,-.341),(.192,.188,.084),.009)
            self.loft(mat,[(z,-.048,.078,.054),(z+.057,-.055,.094,.068),
                (z+.127,-.062,.103,.069),(-.55,-.059,.098,.063),
                (-.436,-.057,.094,.061),(-.367,-.044,.079,.049)],.55)
            self.loft(mat,[(z,.067,.045,.038),(z+.075,.068,.066,.054),
                (-.46,.067,.067,.056),(-.391,.061,.059,.049)],.7)
            self.cylinder('blue',(0,.008,(z-.373)/2),.032,-.373-z,n=24)
            for t in [z+.023,-.406]:
                self.loft('black',[(t-.017,.002,.091,.106),(t-.012,.002,.096,.112),
                    (t+.01,.002,.096,.112),(t+.018,.002,.092,.106)],.61)
            for s in (-1,1):
                self.knob('steel',(s*.096,.005,-.401),.012,(s,0,0))
                for i in range(3):
                    self.box('void',(s*.079,.005,z+.109+i*.09),(.024,.022,.056),.005)
                self.box('darkwood',(s*.097,-.071,(z-.377)/2),(.002,.013,-z-.548),.005)
            # An angled shroud joining the top rib to the muzzle band.
            self.cylinder('black',(0,.08,z-.087),.029,.144)
            self.cylinder('blue',(0,.086,z-.067),.033,.153)
            self.beam('blue',(0,.092,z-.137),(0,.023,z-.183),.054,.062)
            self.front_sight(tube+.201,.14)
        elif act=='ar':
            self.magazine(length=.416,depth=.184,bend=.073,mat='steel',ribs=4)
            self.stock('full' if key=='m16' else 'buffer','carbon',1.225 if key=='m16' else 1.059)
            self.rail(-.353,.338,.113)
            z=-1.155 if key=='m16' else -.926
            if key=='m16':
                # Circular cap, tapered guard with raised ribs and twin vents.
                self.turn('carbon',(0,.013,0),[(z,.073),(z+.034,.079),
                    (-.391,.104),(-.346,.107),(-.318,.097)],n=38,smooth=True)
                for t in np.linspace(z+.056,-.39,16):
                    r=.081+.026*(t-z)/.797
                    self.cylinder('polymer',(0,.013,t),r+.004,.022,n=32,b=.004)
                    self.box('void',(0,.013+r+.003,t),(.036,.006,.016),.002)
                self.cylinder('black',(0,.013,z+.009),.083,.03,n=36)
                self.turn('black',(0,.013,0),[(-.372,.113),(-.35,.113),(-.311,.105),
                        (-.299,.098)],n=36)
                for s in [-1,1]:
                    self.box('black',(s*.085,.016,-.727),(.009,.012,.756),.003,ry=s*.033)
                # Bridge is split around the glass so ADS stays unobstructed.
                self.beam('blue',(0,.091,-.29),(0,.157,-.195),.072,.038)
                self.beam('blue',(0,.101,.288),(0,.155,.246),.091,.042)
                self.box('blue',(0,.151,.024),(.075,.023,.458),.005)
                for t in [-.234,.202]:
                    self.knob('black',(-.084,.075,t),.023,(-1,0,0))
            else:
                self.handguard(z,-.317,'blue',.215,'rail')
            self.barrel(z+.05,.028)
            self.front_sight(z-.039,.143)
            self.cylinder('black',(0,.03,tube+.223),.038,.048)
            self.box('blue',(0,.061,.275),(.224,.042,.063),.013,SLIDE)
            for side in [-1,1]:
                self.tube('blue',(side*.082,-.056,-.113),(side*.082,-.014,-.289),.013)
                for k in range(5):
                    self.box('black',(side*.094,-.073,-.249+k*.021),(.012,.051,.01),.002,rx=.17)
        elif act=='bull':
            self.stock('full',mat,.819)
            self.magazine(.271,.158,.46,-.035,'earth' if key=='aug' else 'blue')
            self.box(mat,(0,-.065,.26),(.211,.151,.263),.028)
            self.handguard(-.886 if key=='aug' else -.955,-.309,mat,.187,'plain')
            self.barrel(-.844,.032,.184)
            if key=='famas':
                self.beam('black',(0,.08,-.793),(0,.15,-.676),.083,.059)
                self.beam('black',(0,.08,.301),(0,.147,.205),.088,.058)
                self.box('blue',(0,.139,-.241),(.081,.031,.906),.005)
                for s in [-1,1]:
                    self.tube('black',(s*.11,.075,-.911),(s*.115,-.012,-.292),.013)
                self.front_sight(-1.066)
            else:
                self.cylinder('olive',(0,-.197,-.563),.062,.275,Y,j=0)
                self.box('olive',(0,-.216,-.069),(.075,.033,.383),.016)
                self.beam('olive',(0,-.217,-.213),(0,-.084,-.302),.067,.051)
                self.rail(-.43,.207)
        else:
            self.stock('full' if act=='g3' else 'buffer',mat,1.2)
            self.magazine(length=.345,depth=.222,bend=.017,mat='steel' if act=='g3' else 'earth',ribs=2)
            z=-1.087 if act=='g3' else -1.096
            self.handguard(z,-.322,mat,.193,'plain' if act=='g3' else 'rail')
            self.barrel(z+.04,.032,.174)
            self.front_sight(z-.073,.135)
            self.rail(-.373,.33)
            if act=='g3':
                self.cylinder('blue',(0,.083,-.671),.036,.888)
                self.cylinder('black',(-.077,.09,-.874),.025,.161,X,j=SLIDE)
                self.box('blue',(-.146,.09,-.874),(.049,.046,.092),.006,SLIDE)
            else:
                for s in [-1,1]:
                    self.box('earth',(s*.093,.033,.171),(.008,.04,.278),.003)
                    for k in range(5):self.knob('steel',(s*.097,.029,.065+.05*k),.007,(s,0,0))
        self.optic(key=='aug')

    def submachine(self):
        key=self.key
        a=self.action
        mat=self.finish
        self.long_body('blue' if mat in WOOD else mat,-.352,.093)
        self.grip('walnut' if a=='drum' else 'carbon',slant=.053)
        if a=='drum':
            self.drum(r=.212)
            self.stock('full',mat,1.079)
            self.barrel(-.651,.032,.114)
            self.handguard(-.877,-.353,mat,.18,'plain')
            for t in np.linspace(-1.21,-.899,18):
                self.cylinder('black',(0,.03,t),.044,.009,n=18)
            self.front_sight(-1.268,.102)
            self.rail(-.211,.158)
        elif a=='mp':
            self.stock('wire')
            self.magazine(z=-.183,depth=.129,length=.463,bend=.101,mat='blue')
            self.barrel(-.834,.032,.074)
            self.cylinder('blue',(0,.036,-.316),.072,1.256)
            self.cylinder('black',(0,.079,-.635),.034,.593)
            self.tube('blue',(-.071,.074,-.753),(-.169,.074,-.753),.023,j=SLIDE)
            self.box('black',(-.151,.074,-.745),(.053,.043,.113),.011,SLIDE)
            self.profile('carbon',[(-.897,-.083),(-.846,-.123),(-.364,-.119),(-.321,-.064),
                (-.329,.015),(-.883,.033)],.196,b=.013)
            self.front_sight(-.948,.093)
            self.ring('black',(0,.116,-.945),.046,.009)
            self.rail(-.199,.185)
            for side in [-1,1]:
                self.box('polymer',(side*.101,-.04,-.613),(.009,.036,.441),.008)
                for t in np.linspace(-.81,-.4,7): self.box('black',(side*.105,-.067,t),(.006,.056,.011),.002)
        elif a in ('mac','uzi','mp7'):
            self.stock('wire' if a!='mp7' else 'skeleton','carbon',.917 if a=='uzi' else .895)
            self.magazine(z=.168,depth=.154,length=.611,bend=-.039,mat='black',ribs=2)
            self.handguard(-.699 if a=='uzi' else -.675,-.321,'black' if a!='mp7' else 'earth',.196,
                           'flute' if a=='uzi' else 'vent')
            self.barrel(-.621,.041,.115 if a!='mac' else 0)
            if a=='mac':
                self.cylinder('blue',(0,.03,-.812),.051,.162)
                for t in np.arange(-.902,-.829,.013):
                    self.cylinder('black',(0,.03,t),.054,.006)
                self.cylinder('black',(0,.112,-.167),.037,.045,Y,j=SLIDE)
                self.rail(-.091,.192)
            else:
                self.rail(-.675,.291)
                self.front_sight(-.736,.118)
                if a=='mp7':
                    self.box('carbon',(0,-.184,-.519),(.079,.246,.103),.019,rx=-.17)
                    self.box('earth',(0,-.098,-.551),(.137,.064,.138),.008)
            if a=='uzi':
                for side in [-1,1]:
                    self.box('blue',(side*.097,.037,-.007),(.012,.027,.617),.004)
        else:
            self.stock('skeleton','carbon',1.023)
            self.profile('ivory',[(-.489,-.423),(-.489,-.075),(-.211,-.078),(-.05,-.145),
                (-.033,-.276),(-.079,-.406),(-.147,-.433)],.175,b=.012)
            self.magazine(z=-.145,depth=.128,length=.589,bend=-.022,mat='carbon',ribs=1)
            self.handguard(-.794,-.337,'black',.177,'rail')
            self.barrel(-.747,.042,.21)
            self.rail(-.329,.285)
            for s in [-1,1]:
                self.box('black',(s*.089,-.234,-.227),(.016,.206,.123),.007,rx=-.54)
                for i in range(6): self.box('steel',(s*.1,-.169-i*.027,-.267+i*.015),(.005,.012,.078),.003)
        self.optic()

    def pistol(self):
        z=self.end
        mat=self.finish
        slide='blue' if mat in WOOD else mat
        self.grip(mat,auto=True,short=self.key=='m9')
        self.trigger()
        self.profile('blue' if mat in WOOD else 'black',[(z+.141,-.041),(z+.163,-.107),(-.089,-.128),
            (.041,-.097),(.191,-.181),(.311,-.166),(.348,-.08),(.317,-.009)],.157,b=.01)
        if self.key=='m9':
            # Recessed centre, exposed barrel, separate cheeks on each side.
            self.cylinder('blue',(0,.042,(z+.099)/2),.056,.099-z,n=32,hole=.03)
            for s in [-1,1]:
                self.profile('blue',[(z+.017,-.052),(z+.017,.049),(z+.05,.066),
                    (.041,.066),(.095,.094),(.296,.094),(.333,.062),(.332,-.046)],
                    .047,x=s*.063,b=.007,j=SLIDE)
                self.knob('steel',(s*.087,-.058,-.034),.023,(s,0,0))
            self.loft('blue',[(.053,.024,.062,.044),(.112,.026,.079,.077),
                       (.288,.026,.079,.077),(.316,.023,.068,.069)],.61,j=SLIDE)
            self.box('blue',(0,.044,z+.042),(.159,.08,.062),.01,SLIDE)
        elif self.key=='eagle':
            self.loft('titanium',[(z+.01,.019,.081,.069),(z+.058,.02,.094,.086),
                      (-.127,.018,.095,.089),(-.09,.019,.089,.085)],.39)
            self.profile('steel',[(-.113,-.054),(-.123,.029),(-.037,.101),
                (.187,.101),(.241,.088),(.32,.082),(.348,.012),(.32,-.053)],.182,b=.012,j=SLIDE)
            self.box('blue',(0,-.062,-.324),(.146,.077,.506),.008)
            self.rail(z+.052,-.112,.118,.078,step=.049)
        else:
            self.loft(slide,[(z+.014,.019,.079,.068),(z+.042,.021,.086,.078),
                (.296,.021,.086,.078),(.326,.014,.079,.07)],.46,j=SLIDE)
            self.cylinder('rim',(0,.043,z+.013),.055,.019,n=32,hole=.031)
            self.box('blue',(0,-.037,z+.049),(.124,.049,.063),.009,SLIDE)
        self.profile('blue',[(.25,.028),(.299,.103),(.368,.139),
            (.387,.119),(.343,.046),(.33,-.034)],.043,b=.005,j=SLIDE)
        self.cylinder('steel',(0,.042,z+.096),.046,.192,n=36,hole=.028)
        self.cylinder('void',(0,.042,z+.037),.028,.006,n=32)
        self.cylinder('black',(0,-.018,z+.066),.028,.107,n=24,j=SLIDE)
        self.cylinder('steel',(0,-.017,z+.009),.014,.008,n=20,j=SLIDE)
        self.box('black',(0,.089,z+.093),(.043,.031,.075),.003,SLIDE)
        self.box('red',(0,.104,z+.107),(.012,.008,.041),.001,SLIDE)
        self.box('black',(0,.099,.236),(.136,.038,.071),.005,SLIDE)
        for s in [-1,1]:
            for j in range(8 if self.key!='eagle' else 5):
                self.box('black',(s*.085,.018,.127+.021*j),(.005,.121,.011),.002,SLIDE,rx=.178)
            for h,p,r in [(-.086,.123,.015),(-.136,.134,.014),(-.083,.268,.011)]:
                self.knob('steel',(s*.079,h,p),r,(s,0,0))
            self.box('steel',(s*.088,-.074,.04),(.027,.023,.163),.005)
            self.box('black',(s*.101,-.077,.096),(.013,.032,.067),.006)
            if self.key=='eagle':
                for j in range(4):
                    self.box('void',(s*.094,.035,z+.083+j*.059),(.005,.068,.03),.003,rx=-.29)
            elif self.key=='m9':
                self.box('blue',(s*.082,.016,-.117),(.011,.029,.541),.004,SLIDE)
        if self.key=='colt':
            self.box('black',(0,.092,-.127),(.121,.019,.228),.006,SLIDE)
            self.box('rim',(0,.097,-.132),(.111,.019,.192),.006)
        elif self.key=='eagle':
            self.box('rim',(0,.094,.063),(.092,.018,.176),.006)
        self.optic(pistol=True)

    def revolver(self):
        mat=self.finish
        main='steel' if mat in WOOD else 'blue'
        z=self.end
        short=self.key=='snub'
        heel=-.459 if short else -.559
        outline=[(.075,-.119),(.103,-.175),(.113,-.225),(.138,-.29),
            (.188,heel+.094),(.201,heel+.044),(.222,heel+.015),
            (.267,heel),(.401,heel+.014),(.435,heel+.034),(.442,heel+.07),
            (.43,heel+.124),(.374,-.328),(.318,-.259),(.3,-.207),(.314,-.156),
            (.332,-.112),(.315,-.076),(.147,-.07)]
        self.profile('blue',outline,.132,b=.023)
        sides=[(.112,-.158),(.137,-.228),(.215,heel+.095),(.222,heel+.054),
               (.247,heel+.03),(.314,heel+.024),(.398,heel+.036),(.422,heel+.057),
               (.418,heel+.098),(.349,-.323),(.298,-.252),(.282,-.193),
               (.284,-.164),(.246,-.131),(.165,-.129)]
        for s in (-1,1):
            self.profile(mat,sides,.047,x=s*.077,b=.015)
            self.knob('brass' if not short else 'black',(s*.101,-.24,.224),.02,(s,0,0))
            for i in range(9):
                self.box('rubber' if short else 'darkwood',
                    (s*.101,heel+.079+i*.012,.313-i*.0065),(.003,.006,.126-i*.002),.001,rx=-.13)
        self.cylinder('black',(0,.022,z+.022),.067,.042,n=36,hole=.033)
        self.cylinder('rim',(0,.022,z+.003),.06,.006,n=36,hole=.034)
        self.trigger()
        self.profile(main,[(-.245,-.076),(-.201,-.123),(.116,-.121),(.16,-.189),(.315,-.154),
                           (.327,.019),(.258,.089),(-.248,.089)],.146,b=.014)
        self.cylinder('steel',(0,.022,(z-.219)/2),.062,-.219-z,n=40,hole=.033)
        self.cylinder('void',(0,.022,z+.043),.033,.005,n=32)
        self.box(main,(0,-.041,(z-.219)/2),(.088,.082,-z-.237),.018)
        self.box(main,(0,.081,(z+.238)/2),(.084,.042,.214-z),.008)
        for s in [-1,1]:
            for i in range(4 if self.key!='snub' else 1):
                self.box('black',(s*.043,.081,z+.065+.084*i),(.006,.017,.055),.002)
        self.box('black',(0,.113,z+.06),(.023,.034,.063),.002)
        self.box('orange',(0,.131,z+.073),(.011,.004,.027),.001)
        self.cylinder('blue',(0,-.002,-.075),.128,.274,n=48,j=WHEEL,b=.009)
        for t in (-.161,-.014,.018):
            self.cylinder('black',(0,-.002,t),.129,.005,n=48,j=WHEEL)
        self.beam('steel',(0,.117,-.246),(0,.122,.191),.08,.022)
        self.cylinder('steel',(0,-.058,(z-.233)/2),.019,-z-.243,n=24)
        self.cylinder('steel',(0,-.044,-.245),.037,.014,n=24)
        self.cylinder('steel',(0,-.002,-.207),.129,.021,n=44,j=WHEEL)
        self.cylinder('blue',(0,-.002,.058),.132,.022,n=44,j=WHEEL)
        for i in range(int(self.item['rounds'])):
            a=2*pi*i/int(self.item['rounds'])
            x,y=sin(a),cos(a)
            self.box('black',(x*.127,y*.127-.002,-.104),(.051,.008,.137),.006,WHEEL,rz=-a)
            self.box('steel',(x*.129,y*.129-.002,-.139),(.046,.006,.059),.004,WHEEL,rz=-a)
            self.box('black',(x*.128,y*.128-.002,.023),(.02,.007,.023),.002,WHEEL,rz=-a)
            self.cylinder('brass',(x*.078,y*.078-.002,.075),.026,.028,n=20,j=WHEEL)
            self.cylinder('copper',(x*.078,y*.078-.002,.091),.011,.004,n=14,j=WHEEL)
        self.profile('black',[(.213,.041),(.285,.11),(.369,.136),(.38,.115),(.332,.08),(.324,-.031)],
                     .054,b=.006,j=SLIDE)
        for s in (-1,1):
            self.box('steel',(s*.08,-.024,.162),(.022,.05,.074),.01)
            self.knob('black',(s*.09,-.064,.249),.016,(s,0,0))
        self.optic(pistol=True)

    def throwable(self):
        mat=self.finish
        z=.13
        if self.action=='can':
            self.cylinder(mat,(0,-.083,z),.123,.375,Y,44,THROW,.012)
            for h in (-.262,-.221,.055,.096):
                self.cylinder('steel',(0,h,z),.126,.012,Y,44,THROW)
            for h in [-.202,.034]:
                self.cylinder('white',(0,h,z),.124,.009,Y,44,THROW)
            if self.key=='impact':
                for i in range(10):
                    a=i*pi/5
                    self.box('void',(.122*sin(a),-.083,z+.122*cos(a)),(.041,.196,.005),.004,THROW,ry=a)
        else:
            count=18 if self.mobile else 32
            rings=[(.208*sin(t),.154*cos(t)) for t in np.linspace(-1.56,1.14,count)]
            self.turn(mat,(0,-.098,z),rings,Y,48,THROW,smooth=True)
            if self.action=='frag':
                for i in range(6):
                    y=(i-2.5)*.052
                    radius=.154*sqrt(1-y*y/.043)
                    for k in range(10):
                        a=k*pi/5
                        self.box('army',(radius*sin(a),-.098+y,z+radius*cos(a)),
                                 (radius*.64,.048,.021),.008,THROW,ry=a)
            else:
                self.cylinder('olive',(0,-.095,z),.157,.013,Y,48,THROW)
                self.cylinder('orange',(0,-.129,z),.154,.009,Y,48,THROW)
        self.cylinder('steel',(0,.105,z),.083,.049,Y,32,THROW)
        self.box('blue',(0,.149,z),(.109,.091,.123),.01,THROW)
        self.box('steel',(-.049,.199,z),(.232,.019,.106),.006,THROW)
        self.beam('steel',(-.147,.201,z),(-.173,.069,z),.024,.087,j=THROW)
        self.beam('steel',(-.173,.073,z),(-.151,-.108,z),.024,.087,j=THROW)
        self.cylinder('rim',(0,.154,z),.013,.184,Z,18,THROW)
        self.ring('titanium',(.067,.158,z-.103),.079,.006,Z,THROW)

    def shotgun(self):
        key,mat,z=self.key,self.finish,self.end
        body='steel' if key=='coach' else 'blue'
        if key in ('shotgun','coach'):
            self.sporter(mat,1.276 if key=='shotgun' else 1.21)
            self.loft(body,[(-.407,-.011,.084,.101),(-.391,-.012,.093,.112),
                (.206,-.011,.093,.111),(.288,-.022,.089,.094),
                (.319,-.027,.078,.078)],.38)
            self.trigger('blue')
            for s in (-1,1):
                for t in [.038,.173]:
                    self.knob('black',(s*.093,-.065,t),.012,(s,0,0))
                self.box('black',(s*.093,.026,-.194),(.007,.078,.341),.015)
                self.box('steel' if key=='shotgun' else 'rim',
                    (s*.097,.026,-.164),(.006,.062,.262),.013,SLIDE)
                self.box('blue',(s*.097,.06,-.182),(.008,.008,.285),.002)
                if key=='shotgun':
                    self.box('steel',(s*.069,-.079,-.44),(.014,.038,.571),.004,PUMP)
            self.box('black',(0,-.129,-.028),(.12,.023,.224),.007)
        else:
            self.long_body(body,-.417,.091)
            self.grip('black',slant=.081,short=key!='auto12')
            self.stock('wire' if key=='spas' else 'full','carbon',1.13)
        self.rail(-.267,.188)
        self.optic()
        if key=='coach':
            # Paired barrels and a bright hinge pin.
            for s in (-1,1):
                self.cylinder('blue',(s*.052,.021,(z-.35)*.5),.051,-z-.35,n=42,j=HINGE,b=.003,hole=.039)
                self.cylinder('void',(s*.052,.021,z+.079),.039,.004,n=28,j=HINGE)
                self.cylinder('black',(s*.052,.021,-.415),.054,.106,n=36,j=HINGE)
                self.knob('chrome',(s*.093,-.051,-.307),.041,(s,0,0))
                self.cylinder('brass',(s*.052,.021,-.344),.044,.15,n=36,j=MAG)
            self.box('rim',(0,.067,(z-.36)/2),(.035,.015,-z-.36),.003,HINGE)
            self.box('brass',(0,.086,z+.055),(.014,.02,.029),.003,HINGE)
            self.profile(mat,[(-1.099,-.039),(-1.03,-.112),(-.49,-.117),(-.405,-.095),
                             (-.405,.001),(-1.043,-.002)],.176,b=.012,j=HINGE)
            return
        if key=='auto12':
            self.handguard(-1.161,-.401,'black',.235,'rail')
            self.drum(r=.25,mat='polymer')
            self.barrel(-1.026,.048,.121)
            self.front_sight(-1.233,.124)
            self.rail(-.905,-.277,.129)
            return
        self.barrel(-.305,.044,0)
        self.cylinder('blue',(0,-.075,(z-.132)/2),.043,-z-.45,n=36)
        self.cylinder('black',(0,-.075,z+.147),.047,.055)
        for t in [-.398,z+.265]:
            self.box('black',(0,-.019,t),(.092,.149,.048),.021)
            for s in [-1,1]: self.knob('steel',(s*.047,-.027,t),.014,(s,0,0))
        if key=='spas':
            self.handguard(-1.173,-.41,'olive',.188,'vent')
            self.box('black',(0,-.114,-.787),(.185,.095,.573),.025,PUMP)
            for i in range(11):
                self.box('rubber',(0,-.122,-.56-i*.045),(.201,.105,.024),.006,PUMP)
            self.front_sight(-1.244)
        else:
            self.loft(mat,[(-1.084,-.073,.051,.047),(-1.058,-.076,.076,.069),
                (-1.011,-.077,.085,.075),(-.947,-.077,.091,.079),
                (-.54,-.078,.091,.08),(-.486,-.076,.087,.076),
                (-.461,-.074,.061,.062)],.73,j=PUMP)
            for t in np.linspace(-.977,-.536,17):
                self.loft('darkwood',[(t-.004,-.077,.092,.081),
                    (t+.004,-.077,.092,.081)],.73,n=24,j=PUMP)
            self.beam('steel',(0,.073,z+.049),(0,.073,-.397),.014,.007)
            self.box('brass',(0,.082,z+.075),(.015,.024,.036),.003)
        # A separate shell, visible on the support hand while loading.
        self.cylinder('red',(0,-.114,-.234),.033,.178,j=MAG)
        self.cylinder('brass',(0,-.114,-.141),.035,.022,j=MAG)

    def precision(self):
        key,mat,z=self.key,self.finish,self.end
        if key=='r700':
            self.sporter(mat,1.27)
            self.loft(mat,[(-.361,-.068,.084,.056),(-.277,-.063,.094,.067),
                (.11,-.066,.096,.07),(.235,-.061,.089,.062)],.66)
            self.cylinder('blue',(0,.031,-.025),.072,.705,n=36)
            self.cylinder('black',(0,.031,.237),.077,.082,n=32)
            self.cylinder('steel',(0,.031,.308),.064,.109,n=32,j=SLIDE)
            self.trigger('black')
            for s in (-1,1):
                self.box('black',(s*.071,.037,-.101),(.009,.057,.351),.007)
                self.box('steel',(s*.075,.037,-.069),(.006,.05,.24),.005,SLIDE)
                self.knob('steel',(s*.095,-.063,.046),.012,(s,0,0))
        else:
            self.long_body('black' if key!='m82' else 'blue')
            self.grip('carbon' if key!='svd' else 'walnut',slant=.118)
            self.stock('skeleton' if key in ('svd','m2010') else 'full',mat,1.29)
        self.magazine(depth=.231,bend=.051 if key=='svd' else .005,length=.307 if key in ('svd','m82') else .216,
                      mat='black',ribs=3 if key=='m82' else 2)
        self.rail(-.382,.234)
        self.optic(True)
        if key=='svd':
            self.handguard(-1.052,-.331,mat,.19,'vent')
            self.barrel(-.944,.022,.146)
            self.front_sight(z+.212)
            self.cylinder('blue',(0,.078,-1.12),.026,.252,n=24)
            self.box('black',(0,.036,-1.233),(.062,.111,.079),.008)
        elif key=='m82':
            self.handguard(-1.086,-.317,'blue',.235,'vent')
            self.rail(-1.047,-.352,.121)
            self.cylinder('steel',(0,.03,-1.437),.045,.913,n=40)
            self.box('black',(0,.032,z+.117),(.202,.167,.222),.026)
            self.cylinder('blue',(0,.034,z+.011),.065,.031,n=36,hole=.038)
            self.cylinder('void',(0,.034,z+.012),.039,.005,n=36)
            for s in [-1,1]:
                for t in [.071,.131,.188]:
                    self.box('void',(s*.101,.034,z+t),(.003,.087,.039),.007,rx=-.133)
        elif key=='m2010':
            self.handguard(-1.295,-.3,mat,.205,'rail')
            self.barrel(-1.129,.034,.313)
            self.cylinder('black',(0,.03,z+.166),.063,.316,n=36,hole=.043)
        else:
            self.profile('olive',[(-1.141,-.013),(-1.102,-.059),(-.453,-.14),(-.093,-.139),
                                  (-.066,-.081),(-.279,-.003),(-1.123,.017)],.172,b=.009)
            self.barrel(-.257,.029,0)
            self.cylinder('black',(0,.03,z+.192),.057,.378,n=40,hole=.034)
            for s in [-1,1]:
                for i in range(6):
                    self.box('army',(s*.087,-.058,-.584-.037*i),(.004,.027,.023),.004,rx=.285)
        if self.action=='bolt':
            self.tube('steel',(.007,.019,.129),(.182,-.076,.202),.019,j=SLIDE)
            self.cylinder('blue',(.18,-.078,.204),.036,.073,X,n=26,j=SLIDE)
        if key in ('m82','m2010'):
            # Folded in the mobile view to keep the lens clear.
            for s in [-1,1]:
                p=(s*.078,-.084,-.992)
                q=(s*.246,-.561,-1.032) if not self.mobile else (s*.12,-.131,-1.49)
                self.tube('blue',p,q,.023)
                self.cylinder('black',q,.034,.073,Y)
                self.knob('rim',p,.023,(s,0,0))

    def shell(self,p,axis=Z,j=MAG):
        self.turn('brass',p,[(-.046,.009),(-.036,.009),(-.018,.015),
            (.051,.016),(.054,.014),(.057,.016),(.061,.016)],axis,16,j)
        self.turn('copper',p,[(-.09,.0006),(-.077,.006),(-.058,.009),(-.038,.009)],axis,16,j)
        self.cylinder('steel',np.array(p)+np.array(axis)*.062,.008,.004,axis,n=10,j=j)

    def heavy(self):
        key,mat,z=self.key,self.finish,self.end
        self.long_body('blue',-.432,.109)
        self.grip('black' if key!='rpd' else 'walnut')
        self.stock('buffer' if key=='saw' else 'full','black' if key=='mini' else mat,1.185)
        self.rail(-.351,.254,.122)
        self.optic()
        if key=='rpd':
            self.drum(-.245,.238)
            self.handguard(-.862,-.441,'walnut',.214,'plain')
            self.barrel(-.739,.036,.12)
            self.cylinder('black',(0,-.063,-1.081),.029,.601)
            self.front_sight(-1.42)
            for t in [-1.372,-1.042]:
                self.box('steel',(0,-.018,t),(.089,.139,.04),.012)
            return
        self.box('canvas' if key=='saw' else 'black',(-.079,-.303,-.214),(.365,.372,.268),.033,MAG)
        self.box('army' if key=='saw' else 'blue',(-.079,-.152,-.214),(.385,.049,.29),.01,MAG)
        for inc in [-.248,.089]:
            self.box('polymer',(inc,-.322,-.214),(.036,.316,.276),.009,MAG)
        for i in range(10):
            a=i*pi/19
            x=-.067-.205*sin(a);y=-.174+.225*cos(a)
            self.shell((x,y,-.191),j=MAG)
            self.cylinder('blue',(x,y,-.184),.019,.041,n=14,j=MAG)
        if key=='mini':
            self.cylinder('steel',(0,-.034,-.412),.157,.42,n=42)
            self.box('blue',(0,-.137,-.415),(.271,.154,.39),.019)
            for t in [-.245,-.572]:
                self.cylinder('black',(0,-.034,t),.169,.063,n=48)
            for i in range(6):
                a=i*pi/3;x=.088*cos(a);y=.088*sin(a)
                self.cylinder('blue',(x,y,(z-.473)*.5),.033,-z-.476,n=26,j=SPIN,hole=.017)
                self.cylinder('black',(x,y,z+.088),.018,.007,n=20,j=SPIN)
                self.cylinder('steel',(x,y,z+.019),.036,.023,n=26,j=SPIN,hole=.026)
                self.cylinder('steel',(x,y,-.691),.037,.134,n=26,j=SPIN)
            self.cylinder('steel',(0,0,(z-.473)*.5),.025,-z-.501,n=24,j=SPIN)
            for t in [-.749,-1.158,z+.091]:
                self.cylinder('blue',(0,0,t),.139,.066,n=44,j=SPIN)
                self.cylinder('black',(0,0,t-.026),.144,.013,n=44,j=SPIN)
                for i in range(6):
                    a=i*pi/3
                    self.knob('rim',(.139*cos(a),.139*sin(a),t),.012,(cos(a),sin(a),0),n=10,j=SPIN)
            self.beam('black',(0,-.067,-.661),(0,-.114,-.315),.19,.153)
        else:
            self.handguard(-1.092 if key=='m60' else -.951,-.433,mat,.215,'vent')
            self.barrel(-.892,.038,.16)
            self.cylinder('blue',(0,-.062,-1.173),.038,.564)
            self.front_sight(z+.221,.138)
            for s in [-1,1]:
                a=(s*.083,-.063,-1.217)
                b=(s*.224,-.582,-1.338) if not self.mobile else (s*.12,-.132,-.702)
                self.tube('black',a,b,.021)
                self.knob('rim',a,.016,(s,0,0))
                self.cylinder('rubber',b,.028,.062,Y)
                for i in range(9):
                    self.box('rubber',(s*.099,-.039,-.512-.041*i),(.009,.108,.018),.003)

    def launcher(self):
        z,mat=self.end,self.finish
        self.grip('walnut' if self.key=='m203' else 'carbon')
        self.trigger()
        if self.action=='rocket':
            self.cylinder('blue',(0,.012,-.083),.083,1.03,n=40)
            if not self.mobile:
                self.cylinder(mat,(0,.012,.799),.101,.801,n=44)
                self.turn('black',(0,.012,0),[(1.164,.095),(1.307,.105),(1.513,.206),(1.555,.209),
                       (1.555,.175),(1.384,.068),(1.164,.068),(1.164,.095)],n=48,closed=False)
            self.box('blue',(0,-.082,.066),(.161,.107,.365),.011)
            self.box('walnut',(0,-.148,-.469),(.116,.209,.137),.017,rx=-.122)
            for t in [-.521,-.242,.201,.397]:
                self.cylinder('black',(0,.012,t),.091,.034,n=36)
            self.rail(-.147,.216)
            self.cylinder('black',(0,.012,-.736),.05,.357,n=32,j=MAG)
            self.turn('olive',(0,.012,z),[(0,.018),(.036,.024),(.153,.063),(.342,.105),
                (.484,.114),(.81,.064),(.948,.052),(.999,.052)],n=42,j=MAG,smooth=True)
            self.cylinder('steel',(0,.012,z+.036),.027,.066,j=MAG)
            self.cylinder('army',(0,.012,z+.446),.116,.019,j=MAG)
        else:
            self.stock('full' if self.key=='m203' else 'buffer',mat,1.028)
            self.box('blue',(0,-.018,.127),(.179,.237,.461),.019)
            self.controls()
            self.cylinder('blue',(0,.002,z/2),.113,-z-.015,n=42,j=HINGE,hole=.082)
            self.cylinder('void',(0,.002,z+.131),.083,.006,n=36,j=HINGE)
            self.cylinder('black',(0,.002,z+.035),.128,.064,n=44,j=HINGE,hole=.086)
            self.rail(-.317,.209,.118)
            if self.key=='m203':
                self.box(mat,(0,-.106,-.512),(.176,.108,.441),.021,HINGE)
                self.box('black',(0,.013,-.061),(.195,.197,.091),.015)
                self.knob('steel',(-.106,-.072,-.044),.029,(-1,0,0))
                self.cylinder('brass',(0,.01,-.11),.076,.166,j=MAG)
            else:
                self.cylinder('black',(0,-.102,-.352),.181,.513,n=42,j=WHEEL)
                for i in range(6):
                    a=i*pi/3
                    self.cylinder('steel',(.149*sin(a),-.102+.149*cos(a),-.354),.089,.493,n=30,j=WHEEL)
                for t in [-.605,-.096]:
                    self.cylinder('black',(0,-.102,t),.245,.041,n=48,j=WHEEL)
                self.handguard(-1.115,-.667,'carbon',.217,'rail')
                self.box('rubber',(0,-.172,-.768),(.087,.256,.105),.022)
        self.optic()


    def make(self):
        a=self.action
        if a=='rig': self.rig(self.key=='compact')
        elif a=='pistol': self.pistol()
        elif a=='wheel': self.revolver()
        elif self.group==1:self.submachine()
        elif self.group==2:self.assault()
        elif self.group==3:self.shotgun()
        elif self.group==4:self.precision()
        elif self.group==5:self.heavy()
        elif self.group==6:self.launcher()
        elif self.group==7:self.throwable()
        else:raise ValueError(a)
        return self


def build(item,mobile=False):
    return Arms(item,mobile).make()


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('--ids',type=int,nargs='+',default=list(range(2,len(GUNS))))
    args=cli.parse_args()
    out=MOBILE/'Armory'
    out.mkdir(parents=True,exist_ok=True)
    for ix in args.ids:
        if ix<2: continue
        item=GUNS[ix]
        gun=build(item,True)
        gun.mobile_file(out/f'{ix}.pbw')
        print(ix,item['name'],sum(len(v[2]) for v in gun.batches.values()),'triangles')
