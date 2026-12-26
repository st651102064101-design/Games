import Foundation
import Network
import CryptoKit
import Security

struct Room: Equatable {
    static let service = "_popback._tcp"
    let key: Data
    let drill: Bool
    private static let androidPrefix = "popback/android/3/"
    let androidOwner: Bool

    init(drill: Bool = false) {
        androidOwner = false
        self.drill = drill
        key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    init?(code: String) {
        drill = code.hasPrefix("popback/drill/3/")
        androidOwner = code.hasPrefix(Self.androidPrefix)
        let prefix = drill ? "popback/drill/3/" : androidOwner ? Self.androidPrefix : "popback/5/"
        guard code.hasPrefix(prefix), code.utf8.count < 80,
              let bytes = Data(base64Encoded: String(code.dropFirst(prefix.count))), bytes.count == 32 else { return nil }
        key = bytes
    }

    var code: String { (drill ? "popback/drill/3/" : androidOwner ? Self.androidPrefix : "popback/5/") + key.base64EncodedString() }
    var name: String {
        "PB-" + SHA256.hash(data: key).prefix(5).map { String(format: "%02X", $0) }.joined()
    }
    var parameters: NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let identity = Data(name.utf8)
        key.withUnsafeBytes { secret in
            identity.withUnsafeBytes { id in
                sec_protocol_options_add_pre_shared_key(options,
                    DispatchData(bytes: secret) as __DispatchData,
                    DispatchData(bytes: id) as __DispatchData)
            }
        }
        // Use Apple's TLS-PSK transport with a fresh 256-bit room secret.
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_append_tls_ciphersuite(options,
            tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let settings = NWParameters(tls: tls, tcp: tcp)
        settings.includePeerToPeer = true
        return settings
    }
}

// Game callbacks and API calls are on the main queue. TLS binds the connection to the scanned QR.
final class RoomLink {
    var interrupted: () -> Void = {}
    var restored: () -> Void = {}
    private var room: Room?
    private var recovering = false
    var connected: () -> Void = {}
    var received: (Packet) -> Void = { _ in }
    var failed: (String) -> Void = { _ in }
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var peer: NWConnection?
    private var input = PacketBuffer()
    private var watchdog: DispatchSourceTimer?
    // A result-screen render may block main for seconds while the peer is
    // still sending heartbeats. Track arrival on the transport queue itself.
    private final class Activity {
        private let lock=NSLock()
        private var time=GameClock.now
        // Bound queued deliveries while the renderer is blocked.
        let slots=DispatchSemaphore(value:64)
        func mark() { lock.lock(); time=GameClock.now; lock.unlock() }
        var idle:Double { lock.lock(); defer {lock.unlock()}; return GameClock.now-time }
    }
    private var activity=Activity()
    private var showingResults=false
    private static let pingBytes=Data("{\"ping\":{}}\n".utf8)
    // Keep transport liveness independent of SceneKit and camera callbacks.
    // The timer owns no game state and can only send a ping on its own socket.
    private let transport=DispatchQueue(label:"popback.transport",qos:.userInitiated)
    private var heartbeat: DispatchSourceTimer?
    private func makeHeartbeat(_ link:NWConnection) -> DispatchSourceTimer {
        let timer=DispatchSource.makeTimerSource(queue:transport)
        let ping=Self.pingBytes
        timer.schedule(deadline:.now(),repeating:0.5,leeway:.milliseconds(50))
        timer.setEventHandler { [weak link] in
            guard let link, case .ready = link.state else { return }
            link.send(content:ping,completion:.idempotent)
        }
        timer.resume()
        return timer
    }
    private var warmUntil: TimeInterval = 0
    private var lastLoadout: (Weapon, Weapon)?
    private var deadline: TimeInterval?
    private(set) var online = false
    private var clock: TimeInterval { GameClock.now }

    func host(_ room: Room) { listen(room) }

    private func listen(_ room: Room) {
        stop()
        self.room = room
        do {
            let server = try NWListener(using: room.parameters)
            listener = server
            server.service = .init(name: room.name, type: Room.service)
            server.stateUpdateHandler = { [weak self, weak server] state in
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .failed, .waiting(.dns(Int32(kDNSServiceErr_PolicyDenied))):
                    self.fail("เปิดห้องไม่ได้ โปรดตรวจสอบสิทธิ์เครือข่ายภายใน")
                default: break
                }
            }
            server.newConnectionHandler = { [weak self, weak server] connection in
                guard let self, let server, self.listener === server, self.peer == nil else {
                    connection.cancel()
                    return
                }
                self.attach(connection)
            }
            server.start(queue: .main)
            monitor()
        } catch { fail("เปิดห้องไม่ได้ ลองเชื่อมต่อ Wi-Fi อีกครั้ง") }
    }

    func join(_ room: Room) {
        // Network direction is independent of who owns the referee and shows the QR.
        if room.androidOwner {
            listen(room)
            deadline = clock + 24
            return
        }
        stop()
        self.room = room
        deadline = clock + 24
        search(room)
        monitor()
    }

    private func search(_ room: Room) {
        let config = NWParameters.tcp
        config.includePeerToPeer = true
        let search = NWBrowser(for: .bonjour(type: Room.service, domain: nil), using: config)
        browser = search
        search.stateUpdateHandler = { [weak self, weak search] state in
            guard let self, let search, self.browser === search else { return }
            switch state {
            case .waiting(.dns(Int32(kDNSServiceErr_PolicyDenied))):
                self.fail("เปิดสิทธิ์เครือข่ายภายในของ Popback แล้วสแกนใหม่")
            case .failed:
                self.browser = nil
                if self.peer == nil {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.75) { [weak self] in
                        guard let self, self.room == room, self.browser == nil, self.peer == nil else { return }
                        self.search(room)
                    }
                }
            default: break
            }
        }
        search.browseResultsChangedHandler = { [weak self, weak search] results, _ in
            guard let self, let search, self.browser === search, self.peer == nil else { return }
            for result in results {
                if case let .service(name, _, _, _) = result.endpoint, name == room.name {
                    self.attach(NWConnection(to: result.endpoint, using: room.parameters))
                    return
                }
            }
        }
        search.start(queue: .main)
    }

    private func attach(_ link: NWConnection) {
        peer = link
        input = PacketBuffer()
        if !recovering && listener != nil && room?.androidOwner != true { deadline = clock + 12 }
        // Retry a stalled reconnect without waiting for the full room deadline.
        if recovering {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak self, weak link] in
                guard let self, let link, self.peer === link, !self.online else { return }
                // Under render pressure the ready callback can be queued
                // behind a frame even though TLS has already completed.
                if case .ready = link.state { return }
                self.lost()
            }
        }
        // NWConnection also schedules its own work on its start queue. A timer
        // on a worker queue alone cannot keep a main-queue transport moving.
        heartbeat=makeHeartbeat(link)
        link.stateUpdateHandler = { [weak self, weak link] state in
            DispatchQueue.main.async { [weak self, weak link] in
                guard let self, let link, self.peer === link else { return }
                self.changed(state,on:link)
            }
        }
        link.start(queue:transport)
    }

    private func changed(_ state:NWConnection.State,on link:NWConnection) {
        switch state {
        case .ready:
            guard !self.online else { return }
            self.online = true
            if !recovering { deadline=nil }
            activity=Activity()
            self.lastLoadout = nil
            self.warmUntil = self.clock + 12
            self.browser?.cancel()
            self.browser = nil
            // Keep the original Bonjour service for a short, authenticated reconnect.
            self.read(link,activity:activity)
            if recovering { send(.ping) }
            else { connected() }
        case .failed, .cancelled:
            self.lost()
        default: break
        }
    }

    private func read(_ link: NWConnection,activity:Activity) {
        link.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self, weak link] bytes, _, eof, error in
            guard let link else { return }
            if let bytes, !bytes.isEmpty { activity.mark() }
            guard activity.slots.wait(timeout:.now()) == .success else {
                link.cancel()
                return
            }
            // Re-arm on the transport queue. Waiting for main here would stop
            // observing pings for the entire duration of a cold SceneKit load.
            if !eof && error == nil { self?.read(link,activity:activity) }
            DispatchQueue.main.async { [weak self, weak link] in
                defer { activity.slots.signal() }
                guard let self, let link, self.peer === link else { return }
                if let bytes {
                    do {
                        for packet in try self.input.append(bytes) {
                            guard self.peer === link else { return }
                            if packet == .leave { self.fail("เพื่อนออกจากห้องแล้ว"); return }
                            // A replacement socket can reach .ready just as
                            // its other end retries. Require a valid peer packet
                            // before unpausing or resetting the recovery budget.
                            if self.recovering {
                                self.deadline=nil
                                self.recovering=false
                                self.restored()
                                guard self.peer === link else { return }
                            }
                            self.observeLoadout(packet)
                            if packet != .ping { self.received(packet) }
                        }
                    } catch { self.fail("ข้อมูลไม่ตรงกัน กรุณาใช้แอปรุ่นเดียวกัน"); return }
                }
                guard self.peer === link else { return }
                if eof || error != nil { self.lost() }
            }
        }
    }

    // Both ends observe the same authoritative swap. A cold SceneKit upload
    // can block main-queue ping handling. Never extend hit or grip validity.
    private func observeLoadout(_ packet: Packet) {
        guard case .state(let state) = packet else { return }
        showingResults=state.duel.phase == .finished
        let current = (state.duel[.host].weapon, state.duel[.guest].weapon)
        if let previous = lastLoadout, previous != current {
            warmUntil = max(warmUntil, clock + 10)
        }
        lastLoadout = current
    }

    func send(_ packet: Packet) {
        guard let link = peer, online, var bytes = try? JSONEncoder().encode(packet) else { return }
        observeLoadout(packet)
        bytes.append(10)
        link.send(content: bytes, completion: .contentProcessed { [weak self, weak link] error in
            guard error != nil else { return }
            DispatchQueue.main.async { [weak self, weak link] in
                guard let self, let link, self.peer === link else { return }
                self.lost()
            }
        })
    }

    private func monitor() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        watchdog = timer
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        var lastCheck=clock
        var deferredCheck=false
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now=self.clock
            defer { lastCheck=now }
            // After a local render stall, let queued network reads run first.
            // Defer at most once so sustained overload cannot hide a dead peer.
            if now-lastCheck>1 && !deferredCheck { deferredCheck=true; return }
            deferredCheck=false
            if let deadline = self.deadline, self.clock > deadline {
                if self.recovering { self.fail("เชื่อมต่อใหม่ไม่สำเร็จ กรุณาสแกนอีกครั้ง") }
                else { self.lost() }
            } else if self.online {
                // Cold 3D and camera startup can delay the peer's first UI ticks.
                // EOF and explicit disconnects still recover immediately.
                let idleLimit:Double = self.showingResults || now < self.warmUntil ? 8 : 2.4
                if self.activity.idle > idleLimit { self.lost() }
            }
        }
        timer.resume()
    }

    private func lost() {
        heartbeat?.cancel()
        heartbeat=nil
        let live = online
        online = false
        peer?.cancel()
        peer = nil
        if live && !recovering {
            recovering = true
            deadline = clock + 20
            interrupted()
        }
        if listener != nil {
            if !recovering {
                if room?.androidOwner != true { deadline = nil }
                else if (deadline ?? 0) <= clock { fail("ไม่พบห้อง ตรวจสอบ Wi-Fi แล้วสแกนอีกครั้ง") }
            }
            return
        }
        guard let room, recovering || (deadline ?? 0) > clock else {
            fail("ไม่พบห้อง ตรวจสอบ Wi-Fi และสิทธิ์เครือข่ายภายในทั้งสองเครื่อง")
            return
        }
        browser?.cancel()
        browser = nil
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in
            guard let self, self.room == room, self.peer == nil, self.browser == nil else { return }
            self.search(room)
        }
    }

    private func fail(_ message: String) {
        stop()
        failed(message)
    }

    func stop() {
        if online, let link = peer {
            peer = nil
            link.send(content:Data("{\"leave\":{}}\n".utf8),completion:.contentProcessed { _ in link.cancel() })
        }
        showingResults=false
        room = nil
        recovering = false
        watchdog?.cancel()
        watchdog = nil
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        peer?.cancel()
        peer = nil
        deadline = nil
        heartbeat?.cancel()
        heartbeat=nil
        online = false
    }
}
