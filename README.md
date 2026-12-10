# WusDev TFT Coach cho Android

WusDev dùng MediaProjection nhận ảnh màn hình sau khi bạn xác nhận trong hộp thoại Android. App gửi JPEG qua HTTPS trực tiếp đến FastAPI và hiển thị kết quả trong cửa sổ nổi có thể kéo. Mỗi lượt gửi cách nhau tối thiểu 2 giây, ảnh có cạnh dài tối đa 960 px. App chỉ đọc màn hình, không gửi thao tác vào TFT.

## Cài và dùng app

- Yêu cầu Android 10 trở lên. APK thử nghiệm có chữ ký debug. GitHub Actions **Build Android APK** đóng gói `app-debug.apk`. Nếu build tại máy, dùng JDK 17, Gradle 8.9 và Android SDK 35, rồi chạy `gradle -p android :app:assembleDebug`.
- Nhập URL HTTPS gốc của FastAPI và API token. Cấp quyền **Cửa sổ nổi**, bấm **Bắt đầu chia sẻ màn hình**, rồi chọn **TFT** nếu máy hỗ trợ chia sẻ một ứng dụng trên Android 14 trở lên. Trên máy chỉ hỗ trợ chia sẻ toàn màn hình, chuyển sang TFT sau khi xác nhận.
- Kéo cửa sổ tư vấn tới vị trí không che vàng, máu, cấp và vòng đấu. Bấm **Dừng** trong thông báo của WusDev hoặc dùng nút dừng của Android. Nếu từ chối thông báo, quay lại app và bấm **Dừng chia sẻ**.
- App ghi nhớ địa chỉ máy chủ. Token giữ trong bộ nhớ của phiên, nên cần nhập lại khi mở lại app. Nếu Android chặn overlay trên màn hình cụ thể hoặc game chặn capture bằng cờ bảo mật, nền tảng sẽ quyết định hiển thị và nội dung capture.

## Chạy FastAPI trên Ubuntu

Android gửi trực tiếp tới FastAPI. MediaMTX, RTMP và FFmpeg chỉ dùng nếu chạy luồng iOS cũ. Trước khi chạy backend, bỏ biến `TFT_RTSP_URL` khỏi terminal để bật đường Android.

```bash
cd /home/meliodas/WusDev-TFT-Coach
python3 -m venv .venv
.venv/bin/python -m pip install -r backend/requirements-vision.txt
unset TFT_RTSP_URL
read -rsp 'TFT API token: ' TFT_API_TOKEN
export TFT_API_TOKEN
printf '\n'
.venv/bin/python -m uvicorn backend.main:app --host 127.0.0.1 --port 8796
```

Giữ Cloudflare Tunnel hiện có trỏ tới `http://127.0.0.1:8796`. Kiểm tra `https://<hostname>/health` trên điện thoại rồi dùng URL gốc trong app. Backend hỗ trợ một phiên capture Android hoạt động tại một thời điểm, trong một worker. Sau khoảng 12 giây không có frame, phiên mới có thể bắt đầu phân tích. Ảnh và kết quả phân tích chỉ ở trong bộ nhớ. API tư vấn yêu cầu cùng token và ID phiên của nguồn Android.

## Bật OCR và tư vấn

1. Chụp một màn hình TFT ngang để đo HUD. Nếu dùng ADB đã được người dùng cấp quyền, có thể lấy một ảnh mẫu bằng `adb exec-out screencap -p > /tmp/wusdev-tft.png`. Đổi kích thước ảnh thành **960×540** để đo cùng hệ tọa độ backend. Không lưu ảnh capture trong luồng chạy bình thường.
2. Tạo `backend/roi.local.json` với các khóa `round`, `gold`, `hp`, `level`. Giá trị mỗi khóa là `[x, y, width, height]` của vùng tương ứng trên ảnh 960×540. Chọn vùng chỉ chứa số cần đọc. Tesseract phải có trên `PATH`. 
3. Đặt `TFT_ROI_FILE=backend/roi.local.json` trong môi trường trước khi khởi động FastAPI. Khi chưa hiệu chỉnh, app vẫn báo đã nhận frame. Khi có ROI, backend hiển thị những trường đọc đạt ngưỡng OCR.
4. Ollama mặc định dùng `tft-qwen3:latest` qua `127.0.0.1:11434`. Chỉ đặt `TFT_GAME_PATCH=19.1` khi đã xác minh phiên bản game khớp model. Bản hiện tại chỉ tư vấn kinh tế khi đọc đủ bốn trường HUD. [Giới hạn model](https://github.com/34306/LLM_TFT#limitations)

[Xem trạng thái kiểm thử](IMPLEMENTATION_STATUS.md) · [Tài liệu bản iOS trước đây](docs/IOS_LIVESTREAM.md)
