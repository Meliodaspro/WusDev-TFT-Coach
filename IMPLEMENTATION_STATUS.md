# Trạng thái bản livestream ngoài

- App SwiftUI một target dùng Bundle ID `app.river3191.autumn57`. Đọc API qua HTTPS, lưu token bằng Keychain cục bộ, hiển thị trạng thái và tư vấn trong AVKit PiP.
- MediaMTX nhận RTMP có xác thực. FFmpeg lấy frame từ RTSP loopback. OCR hỗ trợ ROI hiệu chỉnh trên ảnh 960×540.
- Ollama nhận dữ liệu HUD đã xác thực, có giới hạn thời gian và chỉ chạy mô hình Set 19 khi người vận hành xác nhận patch 19.1. Backend giữ API Phase 1 để tương thích.
- Chưa hiệu chỉnh OCR trên ảnh TFT thật, chưa chạy luồng RTMP tới Ubuntu trong phiên Codex và chưa kiểm tra ký/cài IPA hoặc chạy song song livestream và PiP trên iOS 26.
- Chưa thay đổi Cloudflare Tunnel, Tailscale, Ollama hoặc cấu hình hệ thống.
