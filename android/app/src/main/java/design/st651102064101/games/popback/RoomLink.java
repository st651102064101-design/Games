package design.st651102064101.games.popback;

import android.content.Context;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import org.bouncycastle.tls.CipherSuite;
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
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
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
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService writer = Executors.newSingleThreadExecutor();
    private final NsdManager nsd;
    private final WifiManager.MulticastLock multicast;
    private final Listener listener;
    private final Room room;
    private volatile boolean closed;
    private volatile Socket socket;
    private OutputStream output;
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

    void join() {
        main.postDelayed(() -> { if (revision == 0) fail(NOT_FOUND); }, 24000);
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

    private void connect(List<InetAddress> addresses, int port) {
        // A just-advertised service may be visible before the first connection succeeds.
        // Use the same ephemeral room, with a bounded retry under join()'s deadline.
        for (int i = 0; i < addresses.size() * 2; i++) {
            InetAddress address = addresses.get(i % addresses.size());
            if (closed) return;
            boolean connected = false;
            try (Socket tcp = new Socket()) {
                socket = tcp;
                if (closed) return;
                tcp.connect(new InetSocketAddress(address, port), 3500);
                tcp.setSoTimeout(8500);
                tcp.setTcpNoDelay(true);
                TlsClientProtocol tls = new TlsClientProtocol(tcp.getInputStream(), tcp.getOutputStream());
                tls.connect(new PSKTlsClient(new BcTlsCrypto(new SecureRandom()), room.identity(), room.secret) {
                    @Override protected ProtocolVersion[] getSupportedVersions() {
                        return ProtocolVersion.TLSv12.only();
                    }
                    @Override protected int[] getSupportedCipherSuites() {
                        return new int[]{ CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256 };
                    }
                });
                connected = true;
                OutputStream stream = tls.getOutputStream();
                main.post(() -> {
                    if (closed) return;
                    output = stream;
                    ping();
                });
                read(new BufferedInputStream(tls.getInputStream()));
                break;
            } catch (JSONException | RuntimeException malformed) {
                main.post(() -> fail("เชื่อมต่อไม่สำเร็จ ตรวจสอบรุ่นของ Popback ทั้งสองเครื่อง"));
                return;
            } catch (IOException e) {
                if (connected) break;
                if (!closed && i + 1 == addresses.size()) {
                    try { Thread.sleep(450); }
                    catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); break; }
                }
            }
        }
        main.post(() -> fail(revision == 0 ? NOT_FOUND : "เพื่อนออกจากห้องหรือสัญญาณขาด"));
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
            Game game = new Game(packet.getJSONObject("state").getJSONObject("_0"));
            double at = Game.clock();
            main.post(() -> {
                if (closed || game.revision <= revision) return;
                revision = game.revision;
                listener.update(game, at);
            });
        }
    }

    void send(Game game, Game.Action move, boolean locked) {
        if (!closed && output != null && game.revision == revision && move != null)
            write(game.input(++serial, move, locked));
    }

    private void ping() {
        if (closed) return;
        write("{\"ping\":{}}");
        main.postDelayed(this::ping, 2000);
    }

    private void write(String packet) {
        writer.execute(() -> {
            try {
                output.write((packet + "\n").getBytes(StandardCharsets.UTF_8));
                output.flush();
            } catch (IOException e) {
                main.post(() -> fail("ขาดการเชื่อมต่อกับเพื่อน"));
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
        writer.shutdownNow();
        Socket tcp = socket;
        if (tcp != null) try { tcp.close(); } catch (IOException ignored) {}
    }
}
