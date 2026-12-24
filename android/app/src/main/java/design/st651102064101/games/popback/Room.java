package design.st651102064101.games.popback;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Base64;

// Matches Room.swift. Only the derived service name is advertised on the LAN.
final class Room {
    static final String SERVICE = "_popback._tcp.";
    private static final String PREFIX = "popback/3/";
    private static final String DRILL = "popback/drill/1/";
    final boolean drill;
    private static final String HEX = "0123456789ABCDEF";
    final byte[] secret;
    final String name;

    static Room parse(String code) {
        if (code == null) return null;
        boolean drill = code.startsWith(DRILL);
        String prefix = drill ? DRILL : PREFIX;
        if (!code.startsWith(prefix) || code.length() != prefix.length() + 44) return null;
        try {
            byte[] bytes = Base64.getDecoder().decode(code.substring(prefix.length()));
            return bytes.length == 32 ? new Room(bytes, drill) : null;
        } catch (IllegalArgumentException invalid) {
            return null;
        }
    }

    private Room(byte[] bytes, boolean drill) {
        this.drill = drill;
        secret = bytes;
        name = identifier("PB-", "");
    }

    String badge(boolean host) {
        return identifier("PB", host ? "host" : "guest");
    }

    private String identifier(String prefix, String suffix) {
        try {
            MessageDigest sha = MessageDigest.getInstance("SHA-256");
            sha.update(secret);
            byte[] digest = sha.digest(suffix.getBytes(StandardCharsets.UTF_8));
            StringBuilder id = new StringBuilder(prefix);
            for (int i = 0; i < 5; i++) {
                id.append(HEX.charAt((digest[i] & 255) >> 4)).append(HEX.charAt(digest[i] & 15));
            }
            return id.toString();
        } catch (NoSuchAlgorithmException unavailable) {
            throw new AssertionError(unavailable);
        }
    }

    byte[] identity() {
        return name.getBytes(StandardCharsets.UTF_8);
    }
}
