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
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

// One instance per scan. Discovery, cancellation and callbacks run on the main thread.
// The socket reader and ordered writes run independently so a blocked read cannot delay a shot.
final class RoomLink implements AutoCloseable {
    interface Listener {
        void update(Game game, double receivedAt);
        void failed(String reason);
        default void position(RoomSpace.Point p,double at) {}
        default void connection(boolean recovering) {}
        default void invite(Room invite,int seat) {}
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ScheduledExecutorService writer = Executors.newSingleThreadScheduledExecutor();
    private final NsdManager nsd;
    private final WifiManager.MulticastLock multicast;
    private final Listener listener;
    private final Room room;
    private volatile boolean closed, showingResults;
    private volatile Socket socket, attachedSocket;
    private volatile OutputStream output;
    private volatile ServerSocket server;
    private Referee judge;
    private Squad squad;
    private int seat;
    private RoomLink[] seats;
    private RoomLink owner;
    private final Context context;
    private boolean first=true;

    void hostTeam(int size) {
        squad=new Squad(size);
        seats=new RoomLink[size];
        seats[1]=this;
        seat=1;
        owner=this;
        host();
    }

    private void inviteNext() {
        for(int i=2;i<seats.length;i++) if(seats[i]==null) {
            Room invite=Room.create();
            RoomLink channel=new RoomLink(context,invite,listener);
            seats[i]=channel;
            channel.seat=i;
            channel.owner=this;
            listener.invite(invite,i);
            channel.host();
            return;
        }
        listener.invite(null,0);
    }

    private void broadcast() throws JSONException {
        if(closed) return;
        double now=Game.clock();
        var states=squad.frames(now);
        for(int i=1;i<seats.length;i++) {
            RoomLink channel=seats[i];
            if(channel!=null && !channel.recovering && channel.output!=null)
                channel.write(new JSONObject().put("state",new JSONObject().put("_0",states[i])).toString());
        }
        listener.update(new Game(states[0],true),now);
    }

    private boolean recovering, registered, resumeAfterLoss;
    void keepPaused() { resumeAfterLoss=false; }
    private final Runnable timeout = () -> fail("เชื่อมต่อใหม่ไม่สำเร็จ กรุณาสแกนอีกครั้ง");
    private boolean hosting() { return owner!=null || judge != null; }
    private final NsdManager.RegistrationListener registration = new NsdManager.RegistrationListener() {
        public void onServiceRegistered(NsdServiceInfo info) {}
        public void onRegistrationFailed(NsdServiceInfo info,int error) { main.post(() -> fail("เปิดห้องไม่ได้ ตรวจ Wi-Fi")); }
        public void onServiceUnregistered(NsdServiceInfo info) {}
        public void onUnregistrationFailed(NsdServiceInfo info,int error) {}
    };

    void host() {
        // The owner referees the game. On mixed devices the iPhone always listens.
        if(owner==null) judge = new Referee();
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
                        attach(tcp,tls.getOutputStream());
                        read(tcp,new BufferedInputStream(tls.getInputStream()));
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

    private void attach(Socket transport,OutputStream stream) {
        main.post(() -> {
            if (closed) return;
            attachedSocket=transport;
            output = stream;
            if (!hosting()) return; // Guests wait for a fresh authoritative snapshot.
            connected();
            if(owner!=null) {
                revision=1;
                owner.squad.connect(seat,true,Game.clock());
                if(first) { first=false; owner.inviteNext(); }
                boolean interrupted=false;
                for (RoomLink channel:owner.seats) {
                    if (channel!=null && channel.recovering) interrupted=true;
                }
                listener.connection(interrupted);
                try { owner.broadcast(); } catch(JSONException e) { fail("สถานะทีมไม่ถูกต้อง"); }
                return;
            }
            try {
                publish(judge.snapshot(Game.clock()));
                if (resumeAfterLoss) publish(judge.apply(true,Game.Action.RESUME,Game.Zone.MISS,Game.clock()));
                resumeAfterLoss=false;
            }
            catch (JSONException e) { fail("เปิดห้องไม่สำเร็จ"); }
        });
    }

    private void publish(JSONObject state) throws JSONException {
        if (state == null || closed) return;
        Game game = new Game(state,true);
        showingResults=game.phase==Game.Phase.FINISHED;
        revision = game.revision;
        if (output != null) write(new JSONObject().put("state",new JSONObject().put("_0",state)).toString());
        listener.update(game,Game.clock());
    }

    void tick() {
        if(closed) return;
        if(squad!=null) {
            try { if(squad.tick(Game.clock())) broadcast(); }
            catch(JSONException e) { fail("สถานะทีมไม่ถูกต้อง"); }
            return;
        }
        if (judge == null || revision == 0 || recovering) return;
        try { publish(judge.tick(Game.clock())); }
        catch (JSONException invalid) { fail("สถานะห้องไม่ถูกต้อง"); }
    }

    private void connected() {
        main.removeCallbacks(timeout);
        recovering = false;
        if(owner==null) listener.connection(false);

    }

    private void lost() {
        if (closed || output == null) return;
        if (revision == 0) { fail(NOT_FOUND); return; }
        output = null;
        if (recovering) return;
        recovering = true;

        main.postDelayed(timeout,20000);
        listener.connection(true);
        if(owner!=null) {
            owner.squad.connect(seat,false,Game.clock());
            try { owner.broadcast(); } catch(JSONException e) { fail("สถานะทีมไม่ถูกต้อง"); }
            return;
        }
        if (hosting()) {
            try {
                JSONObject paused=judge.apply(true,Game.Action.PAUSE,Game.Zone.MISS,Game.clock());
                resumeAfterLoss=paused!=null && paused.getJSONObject("duel").optBoolean("paused");
                publish(paused);
            }
            catch (JSONException e) { fail("เชื่อมต่อใหม่ไม่สำเร็จ"); }
        }
    }


    private boolean searching, resolving;
    private int revision, serial;
    int nextInputSerial() { return hosting()?-1:serial+1; }
    private static final String NOT_FOUND = "ไม่พบห้อง ลองต่อ Wi-Fi เดียวกันแล้วสร้างห้องใหม่";

    RoomLink(Context context, Room room, Listener listener) {
        this.context=context;
        nsd = context.getSystemService(NsdManager.class);
        multicast = context.getApplicationContext().getSystemService(WifiManager.class)
                .createMulticastLock("Popback");
        this.room = room;
        this.listener = listener;
        // Pings must continue when GL uploads or camera callbacks block the UI.
        // A fixed delay on the existing writer cannot queue a burst of pings.
        writer.scheduleWithFixedDelay(() -> {
            OutputStream stream=output;
            if (!closed && stream!=null) sendLine(stream,"{\"ping\":{}}");
        },500,500,TimeUnit.MILLISECONDS);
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
                tcp.connect(new InetSocketAddress(address,port),1500);
                tcp.setSoTimeout(8500);
                tcp.setTcpNoDelay(true);
                TlsClientProtocol tls = new TlsClientProtocol(tcp.getInputStream(),tcp.getOutputStream());
                tls.connect(new PSKTlsClient(new BcTlsCrypto(new SecureRandom()),room.identity(),room.secret.clone()) {
                    @Override protected ProtocolVersion[] getSupportedVersions() { return ProtocolVersion.TLSv12.only(); }
                    @Override protected int[] getSupportedCipherSuites() { return new int[]{CipherSuite.TLS_PSK_WITH_AES_128_GCM_SHA256}; }
                });
                linked = true;
                attach(tcp,tls.getOutputStream());
                read(tcp,new BufferedInputStream(tls.getInputStream()));
            } catch (JSONException | RuntimeException invalid) {
                main.post(() -> fail("ใช้ Popback รุ่นเดียวกันทั้งคู่"));
                return;
            } catch (IOException interrupted) {
                if (closed) return;
            }
            if (linked) main.post(this::lost);
            try { Thread.sleep(150); }
            catch (InterruptedException stop) { Thread.currentThread().interrupt(); return; }
        }
    }

    private void read(Socket transport,InputStream input) throws IOException, JSONException {
        // Keep the initial timeout while the other device loads camera and 3D.
        // A closed connection still raises EOF without waiting for this timer.
        double warmUntil=Game.clock()+12;
        Game.Weapon remoteWeapon=null;
        boolean extended=true;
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
            // Result screens and rematch uploads may block the peer's rendering.
            // Keep reading pings. EOF still triggers immediate recovery.
            boolean grace=showingResults || Game.clock()<warmUntil;
            if (extended!=grace) {
                transport.setSoTimeout(grace ? 8500:2600);
                extended=grace;
            }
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
                // The guest may load its model before the next ping. Keep the
                // grace window local to this connection, never to hit timing.
                if (request.getJSONObject("move").has("equip")) {
                    warmUntil=Math.max(warmUntil,Game.clock()+10);
                    extended=true;
                    transport.setSoTimeout(8500);
                }
                main.post(() -> {
                    if (closed || recovering) return;
                    try {
                        if(owner!=null) {
                            if(owner.squad.receive(seat,request,Game.clock())) owner.broadcast();
                        } else publish(judge.receive(request,Game.clock()));
                    }
                    catch (JSONException invalid) { fail("ข้อมูลห้องไม่ถูกต้อง"); }
                });
                continue;
            }
            Game game = new Game(packet.getJSONObject("state").getJSONObject("_0"));
            if (remoteWeapon!=null && remoteWeapon!=game.friend.weapon()) {
                warmUntil=Math.max(warmUntil,Game.clock()+10);
                extended=true;
                transport.setSoTimeout(8500);
            }
            showingResults=game.phase==Game.Phase.FINISHED;
            remoteWeapon=game.friend.weapon();
            double at = Game.clock();
            main.post(() -> {
                if (closed || game.revision <= revision) return;
                if (revision == 0 || recovering) connected();
                revision = game.revision;
                listener.update(game, at);
            });
        }
    }

    void send(Game game, Game.Action move, Game.Zone zone) { send(game,move,zone,-1); }
    void send(Game game, Game.Action move, Game.Zone zone,int arg) {
        if(squad!=null && !closed && !recovering && move!=null) {
            try { if(squad.apply(0,move,zone,arg,Game.clock())) broadcast(); }
            catch(JSONException e) { fail("สถานะทีมไม่ถูกต้อง"); }
            return;
        }
        if (closed || recovering || output == null || game.revision != revision || move == null) return;
        if (hosting()) {
            try { publish(move==Game.Action.EQUIP ? judge.equip(true,arg,Game.clock()) : judge.cameraFire(true,move,zone,Game.clock())); }
            catch (JSONException e) { fail("สถานะห้องไม่ถูกต้อง"); }
        } else write(game.input(++serial,move,zone,arg));
    }

    void position(RoomSpace.Point point) {
        if (closed || recovering || output==null || !point.valid()) return;
        try { write(point.packet()); }
        catch (JSONException impossible) { throw new AssertionError(impossible); }
    }

    private void write(String packet) {
        OutputStream stream = output;
        if (stream == null || closed) return;
        writer.execute(() -> sendLine(stream,packet));
    }

    private void sendLine(OutputStream stream,String packet) {
        if (stream!=output) return;
        try {
            stream.write((packet + "\n").getBytes(StandardCharsets.UTF_8));
            stream.flush();
        } catch (IOException e) {
            // Never close a new socket because a write to its predecessor failed.
            Socket peer=attachedSocket;
            if (stream==output && peer!=null) try { peer.close(); } catch (IOException ignored) {}
        }
    }

    private void fail(String reason) {
        if (closed) return;
        close();
        listener.failed(reason);
    }

    @Override public void close() {
        if (closed) return;
        closed = true;
        if(seats!=null) for(RoomLink c:seats) if(c!=null && c!=this) c.close();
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
