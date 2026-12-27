from pathlib import Path
import os,base64,secrets,shutil
q=Path(os.environ['Q'])
d=q/'Popback'
shutil.copytree(os.environ['I'],d,dirs_exist_ok=True,ignore=shutil.ignore_patterns('build','xcuserdata'))
def patch(f,a,b):
 p=d/f;s=p.read_text();assert a in s,a;p.write_text(s.replace(a,b))
patch('App/Popback.swift','.statusBarHidden()','.statusBarHidden().onAppear { match.testPair() }')
patch('App/Match.swift','if !self.cameraReady { self.camera.start(.aim,singlePlayer:self.isDrillCamera) }','self.camera.onReady()')
patch('Core/Room.swift','NWListener(using: room.parameters)','NWListener(using: room.parameters,on: 41592)')
patch('Core/Room.swift','server.service = .init(name: room.name, type: Room.service)','')
# Both initial connection and retry use loopback in this isolated test.
patch('Core/Room.swift','        search(room)\n        monitor()', '        attach(NWConnection(host:"127.0.0.1",port:41592,using:room.parameters))\n        monitor()')
patch('Core/Room.swift','self.search(room)','self.attach(NWConnection(host:"127.0.0.1",port:41592,using:room.parameters))')
patch('App/Match.swift','    private var judge = Referee()', '''    private var judge = Referee()
    private var trial:Timer?
    private var stage=0
    private var peerDone=false
    private var captures=[CombatField.Flight]()
    private var stableSince:Double?
    private var lastSample = -100.0
    private var lostGripOnce=false
    private var lastAction = -100.0
    private var stress:Bool {ProcessInfo.processInfo.arguments.contains("stress")}
    private var lastRev = -1''')
with (d/'App/Match.swift').open('a') as f:f.write((Path(__file__).parent/"pair.swift").read_text().replace('ROOMKEY',base64.b64encode(secrets.token_bytes(32)).decode()))
patch('App/Match.swift','        guard let e = state.event else { return }','        guard let e = state.event else { return }\n        logTest("event \\(e)")')
patch('App/Match.swift','            feedback(e,source:state.sourceWeapon)','            logTest("received \\(String(describing:field.flights.last))")\n            feedback(e,source:state.sourceWeapon)')
with (d/'App/Match.swift').open('a') as f:f.write('\nextension Match {\n'+(Path(__file__).parent/"render.swift").read_text()+'\n}\n')
patch('App/Match.swift','            logTest("received ','''            if let f=field.flights.last, f.hit { captures.append(f) }
            logTest("received ''')
patch('App/Match.swift','            field.record(weapon,at:clock,remote:false,hit:zone != .miss)','''            field.record(weapon,at:clock,remote:false,hit:zone != .miss)
            if weapon.group>=6, let f=field.flights.last { captures.append(f) }''')
# Only the isolated simulator copy has a way to cut a live connection.
patch('Core/Room.swift','    private func attach(_ link: NWConnection) {','''    func disconnectForTest() { peer?.cancel() }
    private func attach(_ link: NWConnection) {''')
patch('App/Match.swift','    private var lastRev = -1','''    private var lastRev = -1
    private var didStall=false, didForce=false, didResume=false''')
patch('App/Match.swift','            self.recovering = true','''            self.logTest("interrupted")
            self.recovering = true''')
patch('App/Match.swift','        revision = state.revision','''        if game.paused && !state.duel.paused && state.duel.phase == .live {
            logTest("resumed")
            didResume=true
            stableSince=nil
        }
        revision = state.revision''')
patch('App/Match.swift','    func fail(_ message: String) {','''    func fail(_ message: String) {
        logTest("FAIL " + message)''')

# An isolated probe packet synchronizes the two captures before time expires.
patch('App/Match.swift','        case (.host, .input(let request)):', '''        case (.host, .input(let request)):
            if request.serial == -1 { peerDone=true; return }''')

patch('App/Match.swift','            if !isDrillCamera || zone != .miss {','            logTest("resolve zone=\\(zone) active=\\(game.active) grip=\\(grip.held(now)) lag=\\(now-lastAction)")\n            if !isDrillCamera || zone != .miss {')
