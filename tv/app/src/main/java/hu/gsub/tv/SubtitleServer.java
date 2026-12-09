package hu.gsub.tv;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

/**
 * Egyszerű helyi hálózati kiszolgáló: a telefon soronként egy JSON-üzenetet küld.
 * Első üzenet: {"type":"hello","code":"1234"} – a tévén látható párosító kód.
 * Utána: {"type":"state", ...}, {"type":"clear"} vagy {"type":"audio","data":"<mp3 base64>"} (felolvasás).
 */
final class SubtitleServer {
    static final int PORT = 8765;

    interface Listener {
        void onState(SubtitleState state);
        void onClientChanged(String client);
        void onAudio(String base64);
    }

    private final String code;
    private final Listener listener;
    private volatile boolean running;
    private ServerSocket server;

    SubtitleServer(String code, Listener listener) {
        this.code = code;
        this.listener = listener;
    }

    void start() {
        running = true;
        Thread t = new Thread(this::acceptLoop, "gsub-server");
        t.setDaemon(true);
        t.start();
    }

    void stop() {
        running = false;
        try { if (server != null) server.close(); } catch (Exception ignored) { }
    }

    private void acceptLoop() {
        while (running) {
            try (ServerSocket s = new ServerSocket(PORT)) {
                server = s;
                while (running) {
                    Socket client = s.accept();
                    Thread t = new Thread(() -> handle(client), "gsub-client");
                    t.setDaemon(true);
                    t.start();
                }
            } catch (Exception e) {
                if (!running) return;
                try { Thread.sleep(2000); } catch (InterruptedException ignored) { return; }
            }
        }
    }

    private void handle(Socket socket) {
        String who = socket.getInetAddress().getHostAddress();
        boolean authorized = false;
        try (Socket s = socket;
             BufferedReader in = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8))) {
            s.setTcpNoDelay(true);
            OutputStream out = s.getOutputStream();
            String line;
            while (running && (line = in.readLine()) != null) {
                if (line.length() > 4_000_000) break;
                JSONObject msg;
                try { msg = new JSONObject(line); } catch (Exception e) { continue; }
                String type = msg.optString("type");
                if (!authorized) {
                    if ("hello".equals(type) && code.equals(msg.optString("code"))) {
                        authorized = true;
                        out.write("{\"type\":\"ok\"}\n".getBytes(StandardCharsets.UTF_8));
                        out.flush();
                        listener.onClientChanged(who);
                    } else {
                        out.write("{\"type\":\"denied\"}\n".getBytes(StandardCharsets.UTF_8));
                        out.flush();
                        return;
                    }
                    continue;
                }
                if ("state".equals(type)) listener.onState(SubtitleState.parse(msg));
                else if ("clear".equals(type)) listener.onState(new SubtitleState());
                else if ("audio".equals(type)) listener.onAudio(msg.optString("data"));
                else if ("ping".equals(type)) {
                    out.write("{\"type\":\"pong\"}\n".getBytes(StandardCharsets.UTF_8));
                    out.flush();
                }
            }
        } catch (Exception ignored) {
        } finally {
            if (authorized) {
                listener.onState(new SubtitleState());
                listener.onClientChanged(null);
            }
        }
    }
}
