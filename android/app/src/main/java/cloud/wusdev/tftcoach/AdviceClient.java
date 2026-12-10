package cloud.wusdev.tftcoach;

import java.io.IOException;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.io.OutputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import javax.net.ssl.HttpsURLConnection;
import org.json.JSONObject;

final class AdviceClient {
    private final String base;
    private final String token;
    private String session;
    private volatile boolean closed;
    private HttpsURLConnection active;

    AdviceClient(String base, String token) {
        this.base = base.endsWith("/") ? base.substring(0, base.length() - 1) : base;
        this.token = token;
    }

    String send(byte[] jpeg) throws Exception {
        if (session == null) {
            session = request("POST", "/api/session", null, 201).getString("session_id");
        }
        try {
            request("POST", "/api/frame", jpeg, 200);
            JSONObject advice = request("GET", "/api/advice", null, 200);
            String title = advice.isNull("advice") ? advice.getString("status") : advice.getString("advice");
            String summary = advice.isNull("summary") ? "" : advice.optString("summary");
            return summary.isEmpty() ? title : title + "\n" + summary;
        } catch (ApiException error) {
            if (error.code == 404) session = null;
            throw error;
        }
    }

    private JSONObject request(String method, String path, byte[] body, int expected) throws Exception {
        HttpsURLConnection connection = (HttpsURLConnection) new URL(base + path).openConnection();
        synchronized (this) {
            if (closed) throw new IOException("Capture stopped");
            active = connection;
        }
        try {
            connection.setConnectTimeout(5000);
            connection.setReadTimeout(6000);
            connection.setInstanceFollowRedirects(false);
            connection.setRequestMethod(method);
            connection.setRequestProperty("Authorization", "Bearer " + token);
            if (session != null) connection.setRequestProperty("X-Session-ID", session);
            if (body != null) {
                connection.setRequestProperty("X-TFT-Source", "android");
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", "image/jpeg");
                connection.setFixedLengthStreamingMode(body.length);
                try (OutputStream output = connection.getOutputStream()) { output.write(body); }
            }
            int code = connection.getResponseCode();
            if (code != expected) throw new ApiException(code);
            try (InputStream input = connection.getInputStream()) {
                ByteArrayOutputStream data = new ByteArrayOutputStream();
                byte[] chunk = new byte[1024];
                int count;
                while ((count = input.read(chunk)) != -1) {
                    if (data.size() + count > 16384) throw new IOException("Response too large");
                    data.write(chunk, 0, count);
                }
                return new JSONObject(data.toString(StandardCharsets.UTF_8.name()));
            }
        } finally {
            connection.disconnect();
            synchronized (this) { active = null; }
        }
    }

    synchronized void close() {
        closed = true;
        if (active != null) active.disconnect();
    }

    static final class ApiException extends IOException {
        final int code;

        ApiException(int code) {
            super(switch (code) {
                case 401 -> "Backend từ chối API token";
                case 404 -> "Phiên đã hết hạn · đang kết nối lại";
                case 409 -> "Ubuntu đang xử lý phiên khác hoặc chưa bật chế độ Android";
                default -> "Backend chưa nhận frame (HTTP " + code + ")";
            });
            this.code = code;
        }
    }
}
