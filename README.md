# WusDev TFT Coach

Moblin hoặc ScreenStream chia sẻ màn hình iPhone qua RTMP. Ubuntu nhận video bằng MediaMTX, lấy frame bằng FFmpeg, đọc HUD bằng OpenCV/Tesseract và hỏi Ollama về kinh tế. WusDev chỉ nhận kết quả qua HTTPS và hiển thị PiP. Người dùng tự bắt đầu chia sẻ và tự thao tác trong TFT.

## 1. Nhận video trên Ubuntu

Cần `mediamtx`, `ffmpeg`, `tesseract`, Python 3.10+ và Ollama. MediaMTX có thể chạy từ binary giải nén trong thư mục người dùng. Tải đúng bản Linux từ [MediaMTX](https://mediamtx.org/docs/kickoff/install).

```bash
cp deploy/mediamtx.yml deploy/mediamtx.local.yml
```

Thay `REPLACE_WITH_RANDOM_PASSWORD` bằng mật khẩu dài, ngẫu nhiên trong bản local. Giới hạn TCP 1935 ở mạng riêng. Đổi `rtmpAddress` từ `127.0.0.1:1935` sang `<IP-riêng-Ubuntu>:1935` để chỉ lắng nghe trên địa chỉ muốn dùng, ví dụ IP Tailscale. RTSP đọc nội bộ qua loopback.

```bash
mediamtx deploy/mediamtx.local.yml
```

Trong Moblin dùng nguồn **Screen Capture**, H.264 và Custom RTMP. Nếu ứng dụng có ô Server URL và stream key, nhập server `rtmp://<IP-riêng>:1935` và key `tft?user=publisher&pass=<mật-khẩu>`. Nếu ứng dụng nhận một URL đầy đủ, nhập `rtmp://<IP-riêng>:1935/tft?user=publisher&pass=<mật-khẩu>`. Dùng mật khẩu URL-safe. Thử nguồn hình thay đổi khi đã vào TFT. Nếu Moblin đứng hình, dùng ScreenStream làm đối chứng. [Xác thực MediaMTX](https://mediamtx.org/docs/features/authentication)

Qua Internet, dùng IP mạng riêng của Ubuntu qua Cloudflare One Client với private route, hoặc IP Tailscale khi hai thiết bị ở cùng tailnet. Giữ hostname HTTPS qua Cloudflare Tunnel cho API FastAPI, không dùng hostname HTTPS đó trong ô Custom RTMP. Không cần port forward trên router.

## 2. Hiệu chỉnh OCR

Khi nhận được luồng, chụp một frame mẫu có đủ HUD. Lệnh chỉ lưu một ảnh khi bạn chủ động chạy để hiệu chỉnh:

```bash
ffmpeg -rtsp_transport tcp -i rtsp://127.0.0.1:8554/tft \
  -vf scale=960:540 -frames:v 1 /tmp/wusdev-calibration.png
```

Mở ảnh, lấy tọa độ pixel `[x, y, width, height]` của bốn vùng: vòng đấu, vàng, máu **của bạn** và cấp. Tạo `backend/roi.local.json` với các khóa `round`, `gold`, `hp`, `level` và giá trị là mảng tọa độ tương ứng. Vùng phải nằm trong ảnh 960×540. Chọn vùng chỉ chứa chữ số cần đọc và giữ PiP tránh che HUD. Không có tọa độ mặc định vì chúng phụ thuộc kích thước, UI và bố cục luồng. Xoá ảnh mẫu khi đã hiệu chỉnh xong.

## 3. Chạy backend

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r backend/requirements-vision.txt
export TFT_RTSP_URL=rtsp://127.0.0.1:8554/tft
export TFT_ROI_FILE=backend/roi.local.json
export TFT_OLLAMA_MODEL=tft-qwen3:latest
read -rsp 'TFT API token: ' TFT_API_TOKEN
export TFT_API_TOKEN
printf '\n'
.venv/bin/python -m uvicorn backend.main:app --host 127.0.0.1 --port 8796
```

Nếu chỉ thử luồng video, có thể bỏ `TFT_ROI_FILE`. Backend vẫn báo đã nhận video và chờ hiệu chỉnh OCR. Chỉ đặt `TFT_GAME_PATCH=19.1` nếu xác minh được trận thuộc bản mà model hỗ trợ. Model tham chiếu được huấn luyện cho TFT Set 19 patch 19.1. Backend giữ lời tư vấn tắt khi chưa xác nhận patch. OCR hiện thử nghiệm đọc bốn số liệu HUD và chỉ cung cấp lời khuyên kinh tế `save`, `level` hoặc `roll`. [Tài liệu model](https://github.com/34306/LLM_TFT#prompt-format)

```bash
curl --fail http://127.0.0.1:8796/health
curl --fail -H "Authorization: Bearer $TFT_API_TOKEN" \
  http://127.0.0.1:8796/api/live/advice
```

Giữ hostname Cloudflare HTTPS hiện có trỏ tới `http://127.0.0.1:8796`. Backend và Ollama chạy một worker trên loopback, API chỉ trả kết quả mới nhất từ một luồng `tft`.

## 4. Build, ký và thử trên iPhone

Chạy workflow **Build unsigned iOS IPA** rồi tải artifact `WusDev-TFT-Coach-unsigned`. App dùng Bundle ID `app.river3191.autumn57` và chỉ có một target. Ký bằng profile Ad Hoc tương ứng, giữ nguyên Bundle ID và kiểm tra UDID của iPhone có trong profile. Không cần upload chứng chỉ hay profile lên GitHub.

Trong WusDev, nhập URL HTTPS gốc và token rồi bấm **Kết nối**. Thử mở PiP trước, sau đó bật broadcast từ app livestream và vào TFT. Kiểm tra video đầu vào và đồng hồ PiP cùng thay đổi, sau đó kiểm tra lời tư vấn cập nhật khi chuyển vòng. Lặp lại qua 4G/5G. Kết quả cập nhật PiP khi app xuống nền phụ thuộc iOS và còn cần xác minh trên thiết bị thật.

Xem [trạng thái kiểm thử](IMPLEMENTATION_STATUS.md) và [tài liệu dự án ban đầu](docs/PROJECT_BRIEF.md).
