package cloud.wusdev.tftcoach;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Insets;
import android.media.projection.MediaProjectionManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.text.InputType;
import android.view.View;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.net.URI;

public final class MainActivity extends Activity {
    private static final int CAPTURE = 1;
    private EditText address;
    private EditText token;
    private TextView status;
    private Button start;
    private final Runnable refresh = new Runnable() {
        @Override public void run() {
            status.setText(CaptureService.status);
            start.setEnabled(!CaptureService.running);
            status.postDelayed(this, 750);
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        content.setPadding(padding, padding, padding, padding);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(content);
        scroll.setOnApplyWindowInsetsListener((view, insets) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                Insets bars = insets.getInsets(WindowInsets.Type.systemBars());
                view.setPadding(bars.left, bars.top, bars.right, bars.bottom);
            }
            return insets;
        });
        setContentView(scroll);
        TextView title = new TextView(this);
        title.setText("WusDev TFT Coach");
        title.setTextSize(25);
        content.addView(title);
        address = new EditText(this);
        address.setId(1001);
        address.setSingleLine();
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        address.setHint("URL HTTPS gốc của backend");
        address.setText(getPreferences(MODE_PRIVATE).getString("backend_url", ""));
        content.addView(address);
        token = new EditText(this);
        token.setId(1002);
        token.setSaveEnabled(false);
        token.setSingleLine();
        token.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        token.setHint("API token");
        content.addView(token);
        button(content, "Cấp quyền cửa sổ nổi", view -> startActivity(new Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + getPackageName()))));
        start = button(content, "Bắt đầu chia sẻ màn hình", view -> requestCapture());
        button(content, "Dừng chia sẻ", view -> stopService(new Intent(this, CaptureService.class)));
        status = new TextView(this);
        status.setTextSize(16);
        content.addView(status);
    }

    @Override protected void onResume() {
        super.onResume();
        refresh.run();
    }

    @Override protected void onPause() {
        status.removeCallbacks(refresh);
        super.onPause();
    }

    private Button button(LinearLayout content, String label, View.OnClickListener action) {
        Button button = new Button(this);
        button.setText(label);
        button.setOnClickListener(action);
        content.addView(button);
        return button;
    }

    private void requestCapture() {
        if (!Settings.canDrawOverlays(this)) {
            CaptureService.status = "Cấp quyền cửa sổ nổi trước khi bắt đầu.";
            return;
        }
        if (!validAddress() || token.getText().toString().trim().isEmpty()) {
            CaptureService.status = "Nhập URL HTTPS gốc và API token.";
            return;
        }
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED && !getPreferences(MODE_PRIVATE).getBoolean("asked_notifications", false)) {
            getPreferences(MODE_PRIVATE).edit().putBoolean("asked_notifications", true).apply();
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 2);
            return;
        }
        MediaProjectionManager manager = getSystemService(MediaProjectionManager.class);
        startActivityForResult(manager.createScreenCaptureIntent(), CAPTURE);
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        if (requestCode == 2) requestCapture();
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != CAPTURE || resultCode != RESULT_OK || data == null) return;
        String credential = token.getText().toString().trim();
        if (!validAddress() || credential.isEmpty()) {
            CaptureService.status = "Nhập lại cấu hình rồi xác nhận chia sẻ.";
            return;
        }
        String url = address.getText().toString().trim();
        getPreferences(MODE_PRIVATE).edit().putString("backend_url", url).apply();
        Intent service = new Intent(this, CaptureService.class)
                .putExtra("consent", data).putExtra("base", url).putExtra("token", credential);
        startForegroundService(service);
    }

    private boolean validAddress() {
        try {
            URI uri = URI.create(address.getText().toString().trim());
            return "https".equalsIgnoreCase(uri.getScheme()) && uri.getHost() != null &&
                    uri.getRawUserInfo() == null && uri.getRawQuery() == null && uri.getRawFragment() == null &&
                    (uri.getPath().isEmpty() || "/".equals(uri.getPath()));
        } catch (IllegalArgumentException error) {
            return false;
        }
    }
}
