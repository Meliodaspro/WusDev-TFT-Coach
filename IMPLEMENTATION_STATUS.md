# Trạng thái triển khai Phase 1

| Hạng mục | Trạng thái |
| --- | --- |
| Terminal và ghi file | `pwd` trả về `/home/meliodas/WusDev-TFT-Coach`. Đã tạo và đọc lại `sandbox-test-vscode.txt`. |
| SwiftUI và ReplayKit | Đã tạo đặc tả XcodeGen, source hai target và App Group. Chưa build với iOS SDK. |
| AVKit PiP | Đã tạo luồng sample buffer hiển thị đồng hồ thử nghiệm. Chưa chạy trên iPhone. |
| FastAPI | Đã tạo API, giới hạn dung lượng và tần suất, bộ đếm trong bộ nhớ và xác thực token. Đã kiểm tra cú pháp Python; chưa chạy API vì pip chưa lấy được FastAPI. |
| GitHub Actions | Đã tạo workflow đóng gói IPA chưa ký và kiểm tra cấu trúc trước khi upload. Chưa chạy runner macOS hoặc tạo IPA. |
| ESign | Đã viết các bước ký cho app và extension. Chưa xác minh bản ESign đang dùng áp dụng được từng profile và App Group. |

Lần kiểm tra trước gặp lỗi `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`. Lần kiểm tra hiện tại chạy được trong VS Code. Không dùng sudo hoặc sửa cấu hình hệ thống và dịch vụ Ubuntu.

Dừng ở checkpoint Phase 1. Còn phải xác nhận việc cài bản đã ký, quyền App Group giữa hai target, truyền JPEG qua HTTPS, phục hồi khi mất mạng, xoay ngang và hoạt động đồng thời của PiP với ReplayKit khi mở TFT. Chưa triển khai OCR, Computer Vision hoặc AI.
