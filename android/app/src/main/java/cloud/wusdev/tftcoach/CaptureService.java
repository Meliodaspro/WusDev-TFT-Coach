package cloud.wusdev.tftcoach;

import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.Image;
import android.media.ImageReader;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.WindowManager;
import android.widget.TextView;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class CaptureService extends Service {
    static volatile boolean running;
    static volatile String status = "Chưa chia sẻ màn hình.";
    private static final String STOP = "cloud.wusdev.tftcoach.STOP";
    private static final String CHANNEL = "screen_capture";
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService uploads = Executors.newSingleThreadExecutor();
    private MediaProjection projection;
    private VirtualDisplay display;
    private ImageReader reader;
    private WindowManager windows;
    private TextView overlay;
    private long nextFrame;
    private boolean uploading;
    private boolean destroyed;
    private AdviceClient backend;

    private final MediaProjection.Callback projectionCallback = new MediaProjection.Callback() {
        @Override public void onStop() {
            status = "Đã dừng chia sẻ màn hình.";
            stopSelf();
        }

        @Override public void onCapturedContentResize(int width, int height) {
            resizeCapture(width, height);
        }
    };

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) {
            status = "Đã dừng chia sẻ màn hình.";
            stopSelf();
            return START_NOT_STICKY;
        }
        if (running) return START_NOT_STICKY;
        Intent consent = Build.VERSION.SDK_INT >= 33
                ? intent.getParcelableExtra("consent", Intent.class) : intent.getParcelableExtra("consent");
        if (consent == null || !Settings.canDrawOverlays(this)) {
            status = "Thiếu quyền chia sẻ hoặc cửa sổ nổi.";
            stopSelf();
            return START_NOT_STICKY;
        }
        try {
            startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
            windows = getSystemService(WindowManager.class);
            backend = new AdviceClient(intent.getStringExtra("base"), intent.getStringExtra("token"));
            projection = getSystemService(MediaProjectionManager.class)
                    .getMediaProjection(Activity.RESULT_OK, consent);
            if (projection == null) throw new IllegalStateException("MediaProjection unavailable");
            projection.registerCallback(projectionCallback, main);
            Rect bounds = screenBounds();
            resizeCapture(bounds.width(), bounds.height());
            running = true;
            status = "Chờ frame đầu tiên…";
            showOverlay();
        } catch (IllegalArgumentException | IllegalStateException | SecurityException | WindowManager.BadTokenException error) {
            status = "Android chưa cho phép bắt đầu phiên chia sẻ.";
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    private Rect screenBounds() {
        if (Build.VERSION.SDK_INT >= 30) return windows.getMaximumWindowMetrics().getBounds();
        DisplayMetrics metrics = new DisplayMetrics();
        windows.getDefaultDisplay().getRealMetrics(metrics);
        return new Rect(0, 0, metrics.widthPixels, metrics.heightPixels);
    }

    @Override public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        if (display != null && Build.VERSION.SDK_INT < 34) {
            Rect bounds = screenBounds();
            resizeCapture(bounds.width(), bounds.height());
        }
    }

    private void resizeCapture(int width, int height) {
        if (destroyed || width <= 0 || height <= 0) return;
        float scale = Math.min(1f, 960f / Math.max(width, height));
        int scaledWidth = Math.max(1, Math.round(width * scale));
        int scaledHeight = Math.max(1, Math.round(height * scale));
        if (reader != null && reader.getWidth() == scaledWidth && reader.getHeight() == scaledHeight) return;
        ImageReader replacement = ImageReader.newInstance(scaledWidth, scaledHeight, PixelFormat.RGBA_8888, 2);
        int density = getResources().getDisplayMetrics().densityDpi;
        try {
            replacement.setOnImageAvailableListener(this::onImage, main);
            if (display == null) {
                display = projection.createVirtualDisplay("WusDev TFT", scaledWidth, scaledHeight, density,
                        DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, replacement.getSurface(), null, main);
                if (display == null) throw new IllegalStateException("Virtual display unavailable");
            } else {
                display.resize(scaledWidth, scaledHeight, density);
                display.setSurface(replacement.getSurface());
            }
        } catch (RuntimeException error) {
            replacement.close();
            if (reader == null) throw error;
            status = "Không đổi được kích thước vùng chia sẻ.";
            stopSelf();
            return;
        }
        if (reader != null) reader.close();
        reader = replacement;
    }

    private void onImage(ImageReader source) {
        if (destroyed || source != reader) return;
        try (Image image = source.acquireLatestImage()) {
            long now = SystemClock.elapsedRealtime();
            if (image == null || uploading || now < nextFrame) return;
            nextFrame = now + 2000;
            Image.Plane plane = image.getPlanes()[0];
            ByteBuffer buffer = plane.getBuffer();
            int width = image.getWidth();
            int height = image.getHeight();
            int stride = plane.getRowStride();
            int rowBytes = width * 4;
            byte[] pixels = new byte[rowBytes * height];
            for (int row = 0; row < height; row++) {
                buffer.position(row * stride);
                buffer.get(pixels, row * rowBytes, rowBytes);
            }
            uploading = true;
            uploads.execute(() -> upload(pixels, width, height));
        }
    }

    private void upload(byte[] pixels, int width, int height) {
        Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        String message;
        try {
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels));
            ByteArrayOutputStream jpeg = new ByteArrayOutputStream();
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 65, jpeg)) {
                throw new IllegalStateException("JPEG encoding failed");
            }
            message = backend.send(jpeg.toByteArray());
        } catch (Exception error) {
            message = error instanceof AdviceClient.ApiException ? error.getMessage()
                    : "Mất kết nối HTTPS · đang thử lại";
        } finally {
            bitmap.recycle();
        }
        String result = message;
        main.post(() -> {
            uploading = false;
            if (destroyed) return;
            status = result;
            if (overlay != null) overlay.setText(result);
        });
    }

    private Notification notification() {
        NotificationManager manager = getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, "Chia sẻ màn hình",
                NotificationManager.IMPORTANCE_LOW));
        PendingIntent stop = PendingIntent.getService(this, 1, new Intent(this, CaptureService.class).setAction(STOP),
                PendingIntent.FLAG_IMMUTABLE);
        PendingIntent open = PendingIntent.getActivity(this, 2, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this, CHANNEL)
                .setContentTitle("WusDev đang chia sẻ màn hình")
                .setContentText("Chỉ gửi ảnh màn hình tới backend đã cấu hình.")
                .setSmallIcon(android.R.drawable.ic_menu_camera)
                .setContentIntent(open)
                .setOngoing(true)
                .addAction(new Notification.Action.Builder(null, "Dừng", stop).build())
                .build();
    }

    private void showOverlay() {
        overlay = new TextView(this);
        overlay.setText(status);
        overlay.setTextColor(Color.WHITE);
        overlay.setTextSize(14);
        overlay.setPadding(dp(10), dp(7), dp(10), dp(7));
        overlay.setMaxWidth(dp(230));
        overlay.setMaxLines(4);
        GradientDrawable background = new GradientDrawable();
        background.setColor(Color.rgb(22, 29, 41));
        background.setCornerRadius(dp(8));
        overlay.setBackground(background);
        WindowManager.LayoutParams layout = new WindowManager.LayoutParams(-2, -2,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT);
        layout.gravity = Gravity.TOP | Gravity.LEFT;
        layout.x = dp(16);
        layout.y = dp(56);
        overlay.setOnTouchListener(new android.view.View.OnTouchListener() {
            private float x;
            private float y;

            @Override public boolean onTouch(android.view.View view, MotionEvent event) {
                switch (event.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        x = event.getRawX() - layout.x;
                        y = event.getRawY() - layout.y;
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        Rect bounds = screenBounds();
                        layout.x = Math.max(0, Math.min(bounds.width() - view.getWidth(),
                                Math.round(event.getRawX() - x)));
                        layout.y = Math.max(0, Math.min(bounds.height() - view.getHeight(),
                                Math.round(event.getRawY() - y)));
                        windows.updateViewLayout(view, layout);
                        return true;
                    case MotionEvent.ACTION_UP:
                        view.performClick();
                        return true;
                    default:
                        return true;
                }
            }
        });
        windows.addView(overlay, layout);
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }

    @Override public void onDestroy() {
        destroyed = true;
        boolean wasRunning = running;
        running = false;
        if (overlay != null && overlay.isAttachedToWindow()) windows.removeView(overlay);
        if (display != null) display.release();
        if (reader != null) reader.close();
        if (projection != null) {
            projection.unregisterCallback(projectionCallback);
            projection.stop();
        }
        uploads.shutdownNow();
        if (backend != null) backend.close();
        stopForeground(STOP_FOREGROUND_REMOVE);
        if (wasRunning) status = "Đã dừng chia sẻ màn hình.";
        super.onDestroy();
    }
}
