import ReplayKit
import SwiftUI

@main
struct CoachApp: App {
    var body: some Scene {
        WindowGroup { CoachView() }
    }
}

struct CoachView: View {
    @StateObject private var pip = PictureInPicture()
    @State private var address = BroadcastConfiguration.load()?.baseURL.absoluteString ?? ""
    @State private var token = BroadcastConfiguration.load()?.token ?? ""
    @State private var interval = BroadcastConfiguration.load()?.interval ?? 2
    @State private var configurationStatus = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("WusDev TFT Coach").font(.title.bold())
                PiPPreview(displayLayer: pip.displayLayer)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .accessibilityLabel("Khung hình thử nghiệm Picture-in-Picture")
                Button(pip.isActive ? "Dừng PiP" : "Bắt đầu PiP") { pip.toggle() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!pip.isSupported || pip.isStarting)
                Text(pip.status).font(.footnote)
                TextField("Địa chỉ HTTPS của backend", text: $address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                SecureField("API token", text: $token)
                    .textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder)
                Stepper("Gửi mỗi \(interval) giây", value: $interval, in: 1...10)
                Button("Lưu cấu hình") { saveConfiguration() }.buttonStyle(.bordered)
                if !configurationStatus.isEmpty {
                    Text(configurationStatus).font(.footnote)
                }
                if BroadcastConfiguration.load() != nil {
                    HStack {
                        Text("Chia sẻ màn hình")
                        BroadcastPicker().frame(width: 48, height: 48)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .task { pip.prepare() }
    }

    private func saveConfiguration() {
        guard let configuration = BroadcastConfiguration(address: address, token: token, interval: interval) else {
            configurationStatus = "Nhập địa chỉ HTTPS và API token."
            return
        }
        configurationStatus = configuration.save()
            ? "Đã lưu. Nếu đang chia sẻ, hãy dừng rồi bắt đầu lại để áp dụng cấu hình."
            : "Không truy cập được App Group. Hãy kiểm tra entitlement khi ký IPA."
    }
}

struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = BroadcastConfiguration.extensionID
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ view: RPSystemBroadcastPickerView, context: Context) {}
}
