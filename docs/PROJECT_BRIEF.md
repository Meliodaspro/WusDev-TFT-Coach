Bạn là Senior iOS Engineer, Python Backend Engineer và Computer Vision Engineer.

Hãy trực tiếp xây dựng project hoàn chỉnh có tên **WusDev TFT AI Coach**.

## 1. Mục tiêu

Phát triển ứng dụng iOS có khả năng đọc màn hình TFT Mobile theo thời gian thực, phân tích trạng thái trận đấu bằng AI và hiển thị lời tư vấn tiếng Việt thông qua cửa sổ nổi Picture-in-Picture (PiP).

Ứng dụng chỉ tư vấn, tuyệt đối không tự động thao tác trong game.

## 2. Môi trường hiện tại

- Thiết bị: iPhone 14 Pro Max.
- Hệ điều hành: iOS 26.
- Không có máy Mac.
- Môi trường phát triển: Ubuntu 24.04 LTS.
- CPU: Intel Core i7-8700.
- RAM: 32GB.
- AI chạy CPU-only.
- Đã cài Ollama tại `127.0.0.1:11434`.
- Model đã cài: `tft-qwen3:latest`.
- Domain: `wusdev.cloud`.
- Đã có Cloudflare Tunnel.
- Có chứng chỉ ký IPA và sử dụng ESign.
- Build iOS bằng GitHub Actions macOS Runner.

Model tham chiếu:

https://github.com/34306/LLM_TFT

Đọc kỹ README và cấu trúc prompt của model trước khi tích hợp. Không gửi hình ảnh trực tiếp vào model nếu model chỉ hỗ trợ văn bản.

## 3. Kiến trúc ứng dụng iOS

Sử dụng Swift, SwiftUI và API native của Apple.

- Tên ứng dụng: WusDev TFT Coach.
- Bundle ID: `cloud.wusdev.tftcoach`.
- Broadcast Extension ID: `cloud.wusdev.tftcoach.broadcast`.
- Hỗ trợ giao diện tiếng Việt.
- Hỗ trợ màn hình ngang.
- Không jailbreak.
- Không sử dụng private API.

Kiểm tra tài liệu Apple mới nhất để lựa chọn API screen capture tương thích iOS 26.

Ưu tiên ReplayKit Broadcast Upload Extension nếu vẫn hoạt động trên thiết bị mục tiêu.

Ứng dụng phải cho phép người dùng chủ động cấp quyền chia sẻ màn hình.

## 4. Đọc màn hình

- Nhận frame từ screen capture extension.
- Giảm độ phân giải ảnh phù hợp để tiết kiệm tài nguyên.
- Gửi ảnh về backend qua HTTPS.
- Mặc định xử lý một frame mỗi 2 giây.
- Cho phép thay đổi tần suất.
- Bỏ qua frame trùng lặp.
- Không lưu ảnh màn hình lâu dài.
- Có cơ chế reconnect khi mất mạng.
- Không làm ảnh hưởng đáng kể đến FPS của TFT.

## 5. Picture-in-Picture

Nghiên cứu và triển khai bằng:

- AVPictureInPictureController.
- AVSampleBufferDisplayLayer.
- CMSampleBuffer.
- CoreGraphics hoặc CoreVideo.

Render nội dung tư vấn AI thành video frame để hiển thị trong cửa sổ PiP.

Không sử dụng WebView giả lập overlay.

Giao diện PiP gồm:

- Trạng thái kết nối.
- Vòng đấu hiện tại.
- Level và kinh nghiệm.
- Vàng.
- Máu.
- Hành động đề xuất.
- Tướng cần mua.
- Tướng cần bán.
- Carry chính.
- Đề xuất trang bị.
- Độ trễ xử lý AI.

Thiết kế nền tối, chữ rõ ràng, tối ưu khả năng đọc khi chơi game.

Kiểm tra khả năng duy trì PiP và screen capture đồng thời khi ứng dụng chính chuyển sang background.

Không giả định iOS cho phép chạy nền vô hạn. Không sử dụng thủ thuật background trái với quy định hệ thống.

Nếu PiP không thể hoạt động ổn định, phải báo cáo nguyên nhân và đề xuất phương án thay thế bằng giọng nói.

## 6. Backend Ubuntu

Sử dụng:

- Python.
- FastAPI.
- OpenCV.
- Tesseract OCR.
- NumPy.
- Pillow.
- Ollama API.

Backend mặc định chạy tại `127.0.0.1:8796`.

Không expose trực tiếp Ollama ra Internet.

Xây dựng API:

- `GET /health`
- `POST /api/session`
- `POST /api/frame`
- `GET /api/advice`
- `GET /api/status`

Sử dụng session riêng cho từng thiết bị, xác thực API token, giới hạn request và tự động dọn session hết hạn.

Tích hợp Cloudflare Tunnel để iPhone có thể sử dụng AI từ bất kỳ mạng Internet nào.

## 7. Computer Vision

Xây dựng hệ thống nhận diện trạng thái TFT:

- Vòng đấu.
- Level.
- XP.
- HP.
- Gold.
- Shop.
- Tướng trên sân.
- Tướng dự bị.
- Trang bị.
- Tộc hệ.
- Lõi nâng cấp.

Sử dụng OCR cho văn bản và số liệu.

Sử dụng template matching hoặc phương pháp nhận diện hình ảnh phù hợp cho tướng và trang bị.

Tách riêng cấu hình ROI theo độ phân giải màn hình.

Không tự tạo dữ liệu giả khi không nhận diện được. Trả về null và confidence tương ứng.

Có chế độ debug để kiểm tra vùng nhận diện.

## 8. Tích hợp AI

Sử dụng model `tft-qwen3:latest` thông qua Ollama API.

- Tuân thủ cấu trúc prompt được mô tả trong repository LLM_TFT.
- Chuẩn hóa dữ liệu nhận diện thành game state.
- Ưu tiên structured JSON output.
- Kiểm tra tính hợp lệ của JSON.
- Xử lý timeout.
- Không gửi request trùng lặp.
- Không hiển thị nội dung thinking.
- Tất cả lời tư vấn bằng tiếng Việt.

Kiểm tra phiên bản TFT mà model được huấn luyện. Cảnh báo nếu phiên bản game hiện tại không tương thích.

## 9. GitHub Actions

Tạo workflow tự động:

- Sử dụng macOS Runner.
- Kiểm tra Xcode và iOS SDK tương thích.
- Tạo Xcode project bằng XcodeGen nếu phù hợp.
- Build ứng dụng chính.
- Build Broadcast Extension.
- Đóng gói thành IPA chưa ký.
- Giữ nguyên extension trong thư mục PlugIns.
- Upload IPA vào GitHub Actions Artifacts.

Tên file:

`WusDev-TFT-Coach-unsigned.ipa`

IPA phải được chuẩn bị để ký lại bằng ESign.

Không yêu cầu upload chứng chỉ, private key hoặc mật khẩu lên GitHub.

Kiểm tra và ghi rõ các yêu cầu entitlement và provisioning profile đối với ứng dụng chính và Broadcast Extension.

## 10. Thứ tự triển khai bắt buộc

### Phase 1 — Proof of Concept

- Tạo ứng dụng SwiftUI tối giản.
- Tạo screen capture extension.
- Gửi frame về Ubuntu.
- Hiển thị PiP với nội dung thử nghiệm cập nhật liên tục.
- Tạo GitHub Actions build IPA.
- Viết hướng dẫn ký IPA bằng ESign.
- Dừng tại checkpoint để người dùng kiểm thử trên iPhone thật.

### Phase 2 — Computer Vision

Chỉ thực hiện sau khi xác nhận Phase 1 hoạt động.

### Phase 3 — AI Integration

Tích hợp model TFT-Qwen3 và xử lý chiến thuật.

### Phase 4 — Production UI

Hoàn thiện giao diện, bảo mật, hiệu năng và độ ổn định.

## 11. Yêu cầu làm việc

- Trực tiếp tạo source code trong thư mục hiện tại.
- Không chỉ trả lời bằng hướng dẫn hoặc code minh họa.
- Kiểm tra môi trường trước khi cài đặt dependency.
- Không thay đổi hoặc làm gián đoạn các dịch vụ Ubuntu đang chạy.
- Không ghi đè cấu hình Nginx, Cloudflare Tunnel hoặc Ollama hiện tại.
- Tạo README.md và IMPLEMENTATION_STATUS.md.
- Ghi lại các lỗi và giới hạn kỹ thuật.
- Không tuyên bố thành công nếu chưa kiểm thử.
- Giao tiếp với tôi hoàn toàn bằng tiếng Việt.

Bắt đầu triển khai Phase 1 ngay bây giờ.