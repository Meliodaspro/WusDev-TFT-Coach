# Trạng thái bản Android

- App Android native dùng MediaProjection, foreground service và cửa sổ nổi kéo được. Android yêu cầu người dùng xác nhận từng phiên chia sẻ.
- Backend giữ API hiện có và xử lý JPEG của Android trực tiếp. Kết quả gắn với session đang gửi frame. Một worker xử lý một nguồn Android hoạt động.
- OCR bốn vùng HUD và lời khuyên kinh tế dùng pipeline có sẵn. Chưa hiệu chỉnh vùng OCR trên thiết bị Android thật hoặc đo độ trễ.
- Chưa xác nhận TFT cho capture, overlay hiển thị đúng và hệ thống tiếp tục capture khi thay đổi orientation trên điện thoại thực.
- Source iOS được giữ lại để tham chiếu. Workflow iOS chuyển sang chạy thủ công. Cấu hình hệ thống, Ollama và Cloudflare Tunnel vẫn giữ nguyên.
