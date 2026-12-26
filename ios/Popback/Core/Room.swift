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

// All callbacks and API calls are on the main queue. TLS binds the connection to the scanned QR.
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
    private var lastRead: TimeInterval = 0
    private var nextPing: TimeInterval = 0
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
        if recovering && listener == nil {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak self, weak link] in
                guard let self, let link, self.peer === link, !self.online else { return }
                self.lost()
            }
        }
        link.stateUpdateHandler = { [weak self, weak link] state in
            guard let self, let link, self.peer === link else { return }
            switch state {
            case .ready:
                guard !self.online else { return }
                self.online = true
                self.deadline = nil
                self.lastRead = self.clock
                self.lastLoadout = nil
                self.warmUntil = self.clock + 12
                self.nextPing = 0
                self.browser?.cancel()
                self.browser = nil
                // Keep the original Bonjour service for a short, authenticated reconnect.
                self.read(link)
                if self.recovering {
                    self.recovering = false
                    self.restored()
                } else { self.connected() }
            case .failed, .cancelled:
                self.lost()
            default: break
            }
        }
        link.start(queue: .main)
    }

    private func read(_ link: NWConnection) {
        link.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self, weak link] bytes, _, eof, error in
            guard let self, let link, self.peer === link else { return }
            if let bytes {
                do {
                    for packet in try self.input.append(bytes) {
                        guard self.peer === link else { return }
                        self.lastRead = self.clock
                        if packet == .leave { self.fail("เพื่อนออกจากห้องแล้ว"); return }
                        self.observeLoadout(packet)
                        if packet != .ping { self.received(packet) }
                    }
                } catch { self.fail("ข้อมูลไม่ตรงกัน กรุณาใช้แอปรุ่นเดียวกัน"); return }
            }
            guard self.peer === link else { return }
            if eof || error != nil { self.lost() } else { self.read(link) }
        }
    }

    // Both ends observe the same authoritative swap. A cold SceneKit upload
    // can block main-queue ping handling. Never extend hit or grip validity.
    private func observeLoadout(_ packet: Packet) {
        guard case .state(let state) = packet else { return }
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
            guard let self, let link, self.peer === link, error != nil else { return }
            self.lost()
        })
    }

    private func monitor() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        watchdog = timer
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        var lastCheck=clock
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now=self.clock
            defer { lastCheck=now }
            // After a local render stall, let queued network reads run first.
            if self.online && now-lastCheck>1 { return }
            if let deadline = self.deadline, self.clock > deadline {
                if self.recovering { self.fail("เชื่อมต่อใหม่ไม่สำเร็จ กรุณาสแกนอีกครั้ง") }
                else { self.lost() }
            } else if self.online {
                // Cold 3D and camera startup can delay the peer's first UI ticks.
                // EOF and explicit disconnects still recover immediately.
                let idleLimit:Double = now < self.warmUntil ? 8 : 2.4
                if now - self.lastRead > idleLimit { self.lost() }
                else if self.clock >= self.nextPing {
                    self.nextPing = self.clock + 0.5
                    self.send(.ping)
                }
            }
        }
        timer.resume()
    }

    private func lost() {
        let live = online
        online = false
        peer?.cancel()
        peer = nil
        if live {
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
        nextPing = 0
        online = false
    }
}
