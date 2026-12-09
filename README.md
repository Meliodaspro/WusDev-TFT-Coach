# WusDev TFT AI Coach · Phase 1

Ứng dụng SwiftUI thử nghiệm cho iPhone. ReplayKit gửi ảnh JPEG qua HTTPS đến FastAPI khi người dùng chủ động bắt đầu chia sẻ. PiP phát khung hình do AVKit hiển thị với đồng hồ cập nhật mỗi giây. Phase 1 dùng nội dung thử nghiệm và chưa có OCR hay AI.

## Chạy backend trên Ubuntu

Chạy từ thư mục gốc bằng Python 3.10 trở lên.

```bash
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r backend/requirements.txt
read -rsp 'TFT API token: ' TFT_API_TOKEN
export TFT_API_TOKEN
printf '\n'
python -m uvicorn backend.main:app --host 127.0.0.1 --port 8796
```

Dùng token ngẫu nhiên đủ dài và nhập cùng giá trị vào iPhone. Chạy một Uvicorn worker vì session và bộ đếm nằm trong bộ nhớ của tiến trình. Backend chỉ lưu số liệu và hash, còn dữ liệu JPEG được giải phóng sau khi xử lý request. Phase 1 kiểm tra dấu đầu/cuối JPEG và giới hạn dung lượng, chưa giải mã ảnh.

Nếu dùng Cloudflare Tunnel, trên tunnel đã có hãy cấu hình một hostname HTTPS chuyên cho backend này, trỏ đến `http://127.0.0.1:8796`. App dùng Bearer token của FastAPI và cần đường dẫn HTTP API truy cập được trực tiếp, không qua màn hình đăng nhập hoặc redirect. Nhập URL HTTPS gốc của hostname vào app, ví dụ `https://tft.wusdev.cloud` nếu đã tạo hostname đó. Workspace chưa thay đổi cấu hình Cloudflare, Nginx hoặc Ollama.

Lệnh kiểm tra từ một terminal đã export token:

```bash
curl --fail http://127.0.0.1:8796/health
curl --fail -H "Authorization: Bearer $TFT_API_TOKEN" \
  http://127.0.0.1:8796/api/status
```

| API | Hành vi |
| --- | --- |
| `GET /health` | Trạng thái tiến trình, không cần token. |
| `POST /api/session` | Tạo session, trả `session_id`. |
| `POST /api/frame` | Nhận body JPEG tối đa 2 MiB, dùng `X-Session-ID` và `Content-Type: image/jpeg`. |
| `GET /api/status` | Số frame và frame trùng của các session còn hiệu lực. Có thể lọc bằng `X-Session-ID`. |
| `GET /api/advice` | Cần `X-Session-ID` hợp lệ, trả `advice: null` trong Phase 1. |

Các route `/api/*` yêu cầu `Authorization: Bearer <token>`. Session hết hạn sau 15 phút không gửi frame hoặc khởi động lại backend. Số liệu biến mất khi session hết hạn. Extension lấy một mẫu mỗi 2 giây mặc định, cạnh dài tối đa 960 px. Frame giống lần gửi thành công trước được bỏ qua, trừ lần gửi giữ session sau 30 giây. Khi mất mạng, extension thử lại với frame đủ điều kiện tiếp theo, và tạo session mới khi backend trả 404.

## Build IPA

Đưa source lên kho GitHub của dự án. Trong **Actions**, chạy **Build unsigned iOS IPA** hoặc push thay đổi dưới `ios/`. Workflow dùng macOS 26, kiểm tra iPhoneOS SDK, chạy XcodeGen và build cả app lẫn extension cho thiết bị. Tải artifact rồi giải nén để lấy `WusDev-TFT-Coach-unsigned.ipa`. IPA chứa `Payload/WusDevTFTCoach.app/PlugIns/Broadcast.appex`. GitHub Actions chỉ build và đóng gói, nên không cần tải chứng chỉ hay khóa riêng lên GitHub.

## Ký thử bằng ESign

1. Trong Apple Developer, tạo hai App ID tường minh `cloud.wusdev.tftcoach` và `cloud.wusdev.tftcoach.broadcast`, bật App Groups cho cả hai và gán `group.cloud.wusdev.tftcoach`.
2. Tạo provisioning profile cài thử phù hợp cho từng App ID. Cả hai profile phải ủy quyền App Group và khớp team, chứng chỉ ký, cũng như UDID của iPhone khi dùng profile Development hoặc Ad Hoc.
3. Import IPA, chứng chỉ `.p12` và hai profile vào ESign. Giữ nguyên bundle ID và Broadcast Extension. Bản ESign dùng để thử phải ký được cả `.app` lẫn `.appex` với profile tương ứng, và áp dụng entitlement `com.apple.security.application-groups` với cùng group cho cả hai chữ ký. Giá trị entitlement có trong [AppGroup.entitlements](ios/Shared/AppGroup.entitlements). IPA chưa ký chưa có các entitlement trong chữ ký. Nếu ESign chỉ áp dụng một profile hoặc loại bỏ App Group/extension, cách ký đó không đáp ứng được PoC.
4. Cài bản đã ký. Thử **Lưu cấu hình** để xác minh app mở được App Group. Sau đó kiểm tra extension xuất hiện trong bộ chọn broadcast và backend nhận frame để xác minh phần extension.

[Đăng ký App Group](https://developer.apple.com/help/account/identifiers/register-an-app-group/) · [Bật App Groups trên App ID](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/) · [Entitlement App Groups](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups)

## Kiểm thử trên iPhone 14 Pro Max

1. Xác nhận `/health` truy cập được qua hostname HTTPS. Lưu địa chỉ và token trong app.
2. Chọn **Chia sẻ màn hình** rồi **Bắt đầu truyền phát** trong hộp thoại iOS. Mở nội dung có chuyển động và theo dõi `/api/status`. `frames_received` và `last_frame_at` phải tăng khi ảnh thay đổi.
3. Thử **Bắt đầu PiP**. Mở TFT, xoay ngang và kiểm tra đồng hồ PiP có tiếp tục chạy đồng thời với việc backend nhận frame hay không.
4. Ngắt mạng rồi bật lại, kiểm tra backend nhận frame mới. Dừng broadcast từ iOS và xác nhận dấu thời gian frame không đổi sau khi request đang chạy kết thúc.

Apple đánh dấu `RPBroadcastSampleHandler` là deprecated trong tài liệu hiện hành. Khả năng chạy trên iOS 26, ký với ESign và duy trì PiP đồng thời với ReplayKit khi vào TFT là các điều kiện cần kiểm chứng trên thiết bị thật. [Tài liệu ReplayKit](https://developer.apple.com/documentation/replaykit/rpbroadcastsamplehandler) · [Tài liệu AVKit](https://developer.apple.com/videos/play/wwdc2021/10290/)

Xem [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) để biết kết quả kiểm tra tại workspace. Tài liệu yêu cầu ban đầu nằm trong [PROJECT_BRIEF.md](docs/PROJECT_BRIEF.md).
