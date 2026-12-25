package design.st651102064101.games.popback;

import android.content.Context;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import org.bouncycastle.tls.CipherSuite;
import org.bouncycastle.tls.TlsServerProtocol;
import org.bouncycastle.tls.PSKTlsServer;
import org.bouncycastle.tls.TlsPSKIdentityManager;
import org.bouncycastle.tls.PSKTlsClient;
import org.bouncycastle.tls.ProtocolVersion;
import org.bouncycastle.tls.TlsClientProtocol;
import org.bouncycastle.tls.crypto.impl.bc.BcTlsCrypto;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;

// One instance per scan. Discovery, cancellation and callbacks run on the main thread.
// The socket reader and ordered writes run independently so a blocked read cannot delay a shot.
final class RoomLink implements AutoCloseable {
    interface Listener {
        void update(Game game, double receivedAt);
        void failed(String reason);
        default void position(RoomSpace.Point p,double at) {}
        default void connection(boolean recovering) {}
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private final NsdManager nsd;
    private final WifiManager.MulticastLock multicast;
    private final Listener listener;
    private final Room room;
    private volatile boolean closed;
    private volatile Socket socket;
    private volatile OutputStream output;
    private volatile ServerSocket server;
    private Referee judge;
    private boolean recovering, registered;
    private final Runnable timeout = () -> fail("เชื่อมต่อใหม่ไม่สำเร็จ กรุณาสแกนอีกครั้ง");
    private boolean hosting() { return judge != null; }
    private final NsdManager.RegistrationListener registration = new NsdManager.RegistrationListener() {
        public void onServiceRegistered(NsdServiceInfo info) {}
        public void onRegistrationFailed(NsdServiceInfo info,int error) { main.post(() -> fail("เปิดห้องไม่ได้ ตรวจ Wi-Fi")); }
        public void onServiceUnregistered(NsdServiceInfo info) {}
        public void onUnregistrationFailed(NsdServiceInfo info,int error) {}
    };

    void host() {
        // The owner referees the game. On mixed devices the iPhone always listens.
        judge = new Referee();
        discover();
    }

    void join() {
        main.postDelayed(() -> { if (revision == 0) fail(NOT_FOUND); }, 24000);
        if (room.androidOwner) listen();
        else discover();
    }

    private void listen() {
        new Thread(() -> {
            try (ServerSocket local = new ServerSocket(0)) {
                server = local;
                main.post(() -> {
                    if (closed) return;
                    NsdServiceInfo info = new NsdServiceInfo();
                    info.setServiceName(room.name);
                    info.setServiceType("_popback._tcp");
                    info.setPort(local.getLocalPort());
                    try {
                        multicast.acquire();
                        nsd.registerService(info,NsdManager.PROTOCOL_DNS_SD,registration);
                        registered = true;
                    } catch (RuntimeException error) { fail("เปิดห้องไม่ได้ ตรวจ Wi-Fi"); }
                });
                while (!closed) {
                    try (Socket tcp = local.accept()) {
                        socket = tcp;
                        if (closed) return;
                        tcp.setTcpNoDelay(true);
                        tcp.setSoTimeout(8500);
                        TlsServerProtocol tls = new TlsServerProtocol(tcp.getInputStream(),tcp.getOutputStream());
                        tls.accept(new PSKTlsServer(new BcTlsCrypto(new SecureRandom()),new TlsPSKIdentityManager() {
                            public byte[] getHint() { return null; }
                            public byte[] getPSK(byte[] id) {
                                return Arrays.equals(room.identity(),id) ? room.secret.clone() : null;
                            }
                        }) {
                            @Override protected ProtocolVersion[] getSupportedVersions() { return ProtocolVersion.TLSv12.only(); }
                            @Override protected int[] getSupportedCipherSuites() { return new int[]{CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256}; }
                        });
                        attach(tls.getOutputStream());
                        read(new BufferedInputStream(tls.getInputStream()));
                    } catch (JSONException invalid) {
                        main.post(() -> fail("ใช้ Popback รุ่นเดียวกันทั้งคู่"));
                        return;
                    } catch (IOException | RuntimeException interrupted) {
                        if (closed || local.isClosed()) return;
                    }
                    main.post(this::lost);
                }
            } catch (IOException e) { main.post(() -> fail("เปิดห้องไม่ได้ ตรวจ Wi-Fi")); }
        },"Popback host").start();
    }

    private void attach(OutputStream stream) {
        main.post(() -> {
            if (closed) return;
            output = stream;
            if (!hosting()) return; // Guests wait for a fresh authoritative snapshot.
            connected();
            try { publish(judge.snapshot(Game.clock())); }
            catch (JSONException e) { fail("เปิดห้องไม่สำเร็จ"); }
        });
    }

    private void publish(JSONObject state) throws JSONException {
        if (state == null || closed) return;
        Game game = new Game(state,true);
        revision = game.revision;
        if (output != null) write(new JSONObject().put("state",new JSONObject().put("_0",state)).toString());
        listener.update(game,Game.clock());
    }

    void tick() {
        if (closed || judge == null || revision == 0 || recovering) return;
        try { publish(judge.tick(Game.clock())); }
        catch (JSONException invalid) { fail("สถานะห้องไม่ถูกต้อง"); }
    }

    private void connected() {
        main.removeCallbacks(timeout);
        recovering = false;
        listener.connection(false);
        main.removeCallbacks(heartbeat);
        ping();
    }

    private void lost() {
        if (closed || output == null) return;
        if (revision == 0) { fail(NOT_FOUND); return; }
        output = null;
        if (recovering) return;
        recovering = true;
        main.removeCallbacks(heartbeat);
        main.postDelayed(timeout,20000);
        listener.connection(true);
        if (hosting()) {
            try { publish(judge.apply(true,Game.Action.PAUSE,Game.Zone.MISS,Game.clock())); }
            catch (JSONException e) { fail("เชื่อมต่อใหม่ไม่สำเร็จ"); }
        }
    }

    private final Runnable heartbeat = this::ping;
    private boolean searching, resolving;
    private int revision, serial;
    private static final String NOT_FOUND = "ไม่พบห้อง ลองต่อ Wi-Fi เดียวกันแล้วสร้างห้องใหม่";

    RoomLink(Context context, Room room, Listener listener) {
        nsd = context.getSystemService(NsdManager.class);
        multicast = context.getApplicationContext().getSystemService(WifiManager.class)
                .createMulticastLock("Popback");
        this.room = room;
        this.listener = listener;
    }

    private void discover() {
        try {
            multicast.acquire();
            nsd.discoverServices(Room.SERVICE, NsdManager.PROTOCOL_DNS_SD, discovery);
            searching = true;
        } catch (RuntimeException e) {
            fail("ค้นหาห้องไม่ได้ ตรวจสอบการเชื่อมต่อ Wi-Fi");
        }
    }

    private final NsdManager.DiscoveryListener discovery = new NsdManager.DiscoveryListener() {
        public void onDiscoveryStarted(String type) {}
        public void onDiscoveryStopped(String type) {}
        public void onStopDiscoveryFailed(String type, int error) {}
        public void onServiceLost(NsdServiceInfo service) {}
        public void onStartDiscoveryFailed(String type, int error) {
            main.post(() -> fail(NOT_FOUND));
        }
        public void onServiceFound(NsdServiceInfo service) {
            if (room.name.equals(service.getServiceName())) main.post(() -> resolve(service));
        }
    };

    @SuppressWarnings("deprecation")
    private void resolve(NsdServiceInfo service) {
        if (closed || resolving) return;
        resolving = true;
        try {
            nsd.resolveService(service, new NsdManager.ResolveListener() {
                public void onResolveFailed(NsdServiceInfo service, int error) {
                    main.postDelayed(() -> { resolving = false; resolve(service); }, 750);
                }
                public void onServiceResolved(NsdServiceInfo resolved) {
                    main.post(() -> {
                        if (closed) return;
                        stopDiscovery();
                        List<InetAddress> addresses = new ArrayList<>();
                        if (Build.VERSION.SDK_INT >= 34) addresses.addAll(resolved.getHostAddresses());
                        if (addresses.isEmpty() && resolved.getHost() != null) addresses.add(resolved.getHost());
                        addresses.sort(Comparator.comparingInt(a -> a instanceof Inet4Address ? 0 : 1));
                        new Thread(() -> connect(addresses, resolved.getPort()), "Popback reader").start();
                    });
                }
            });
        } catch (RuntimeException e) {
            fail(NOT_FOUND);
        }
    }

    private void stopDiscovery() {
        if (searching) {
            try { nsd.stopServiceDiscovery(discovery); } catch (IllegalArgumentException ignored) {}
            searching = false;
        }
        if (multicast.isHeld()) multicast.release();
    }

    void connect(List<InetAddress> addresses, int port) {
        if (addresses.isEmpty()) { main.post(() -> fail(NOT_FOUND)); return; }
        int i = 0;
        while (!closed) {
            InetAddress address = addresses.get(i++ % addresses.size());
            boolean linked = false;
            try (Socket tcp = new Socket()) {
                socket = tcp;
                if (closed) return;
                tcp.connect(new InetSocketAddress(address,port),3500);
                tcp.setSoTimeout(8500);
                tcp.setTcpNoDelay(true);
                TlsClientProtocol tls = new TlsClientProtocol(tcp.getInputStream(),tcp.getOutputStream());
                tls.connect(new PSKTlsClient(new BcTlsCrypto(new SecureRandom()),room.identity(),room.secret.clone()) {
                    @Override protected ProtocolVersion[] getSupportedVersions() { return ProtocolVersion.TLSv12.only(); }
                    @Override protected int[] getSupportedCipherSuites() { return new int[]{CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256}; }
                });
                linked = true;
                attach(tls.getOutputStream());
                read(new BufferedInputStream(tls.getInputStream()));
            } catch (JSONException | RuntimeException invalid) {
                main.post(() -> fail("ใช้ Popback รุ่นเดียวกันทั้งคู่"));
                return;
            } catch (IOException interrupted) {
                if (closed) return;
            }
            if (linked) main.post(this::lost);
            try { Thread.sleep(550); }
            catch (InterruptedException stop) { Thread.currentThread().interrupt(); return; }
        }
    }

    private void read(InputStream input) throws IOException, JSONException {
        byte[] line = new byte[8192];
        int size = 0;
        for (int c; !closed && (c = input.read()) != -1;) {
            if (c != '\n') {
                if (size == line.length) throw new IOException("Packet too large");
                line[size++] = (byte)c;
                continue;
            }
            JSONObject packet = new JSONObject(new String(line, 0, size, StandardCharsets.UTF_8));
            size = 0;
            if (packet.has("ping")) continue;
            if (packet.has("position")) {
                RoomSpace.Point p = RoomSpace.Point.parse(packet.getJSONObject("position").getJSONObject("_0"));
                double stamp = Game.clock();
                main.post(() -> { if (!closed && !recovering && p.valid()) listener.position(p,stamp); });
                continue;
            }
            if (packet.has("leave")) {
                main.post(() -> fail("เพื่อนออกจากห้องแล้ว"));
                return;
            }
            if (hosting()) {
                JSONObject request = packet.getJSONObject("input").getJSONObject("_0");
                main.post(() -> {
                    if (closed || recovering) return;
                    try { publish(judge.receive(request,Game.clock())); }
                    catch (JSONException invalid) { fail("ข้อมูลห้องไม่ถูกต้อง"); }
                });
                continue;
            }
            Game game = new Game(packet.getJSONObject("state").getJSONObject("_0"));
            double at = Game.clock();
            main.post(() -> {
                if (closed || game.revision <= revision) return;
                if (revision == 0 || recovering) connected();
                revision = game.revision;
                listener.update(game, at);
            });
        }
    }

    void send(Game game, Game.Action move, Game.Zone zone) {
        if (closed || recovering || output == null || game.revision != revision || move == null) return;
        if (hosting()) {
            try { publish(judge.apply(true,move,zone,Game.clock())); }
            catch (JSONException e) { fail("สถานะห้องไม่ถูกต้อง"); }
        } else write(game.input(++serial,move,zone));
    }

    void position(RoomSpace.Point point) {
        if (closed || recovering || output==null || !point.valid()) return;
        try { write(point.packet()); }
        catch (JSONException impossible) { throw new AssertionError(impossible); }
    }

    private void ping() {
        if (closed) return;
        write("{\"ping\":{}}");
        main.postDelayed(heartbeat, 2000);
    }

    private void write(String packet) {
        OutputStream stream = output;
        if (stream == null || closed) return;
        writer.execute(() -> {
            try {
                stream.write((packet + "\n").getBytes(StandardCharsets.UTF_8));
                stream.flush();
            } catch (IOException e) {
                Socket peer = socket;
                if (stream == output && peer != null) try { peer.close(); } catch (IOException ignored) {}
            }
        });
    }

    private void fail(String reason) {
        if (closed) return;
        close();
        listener.failed(reason);
    }

    @Override public void close() {
        if (closed) return;
        closed = true;
        main.removeCallbacksAndMessages(null);
        stopDiscovery();
        if (registered) try { nsd.unregisterService(registration); } catch (IllegalArgumentException ignored) {}
        ServerSocket local = server;
        if (local != null) try { local.close(); } catch (IOException ignored) {}
        Socket tcp = socket;
        OutputStream stream = output;
        writer.execute(() -> {
            if (stream != null) try {
                stream.write("{\"leave\":{}}\n".getBytes(StandardCharsets.UTF_8));
                stream.flush();
            } catch (IOException ignored) {}
            if (tcp != null) try { tcp.close(); } catch (IOException ignored) {}
        });
        writer.shutdown();
    }
}
