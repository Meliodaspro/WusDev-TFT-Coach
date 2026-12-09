import SwiftUI

@main
struct CoachApp: App {
    var body: some Scene {
        WindowGroup { CoachView() }
    }
}

struct CoachView: View {
    @StateObject private var pip = PictureInPicture()
    @AppStorage("coachBackendURL") private var savedAddress = ""
    @State private var address = ""
    @State private var token = ""
    @State private var configuration: AdviceConnection?
    @State private var connectionStatus = ""
    @State private var restored = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("WusDev TFT Coach").font(.title.bold())
                PiPPreview(displayLayer: pip.displayLayer)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .accessibilityLabel("Khung lời tư vấn")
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
                Button("Kết nối") { connect() }.buttonStyle(.bordered)
                if !connectionStatus.isEmpty { Text(connectionStatus).font(.footnote) }
            }
            .padding()
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .task {
            pip.prepare()
            guard !restored else { return }
            restored = true
            address = savedAddress
            token = AdviceToken.load() ?? ""
            if !address.isEmpty && !token.isEmpty { connect() }
        }
        .task(id: configuration) {
            guard let configuration else { return }
            await poll(configuration)
        }
    }

    private func connect() {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            connectionStatus = "Nhập URL HTTPS gốc của backend, không kèm /health."
            return
        }
        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credential.isEmpty else {
            connectionStatus = "Nhập API token."
            return
        }
        savedAddress = url.absoluteString
        let persisted = AdviceToken.save(credential)
        configuration = AdviceConnection(url: url, token: credential, attempt: UUID())
        connectionStatus = persisted ? "Đang kết nối…" : "Đang kết nối. iOS không lưu được token."
        pip.adviceTitle = "Đang kết nối…"
        pip.adviceDetail = "Chờ kết quả từ Ubuntu"
    }

    private func poll(_ connection: AdviceConnection) async {
        let delegate = NoRedirect()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        let network = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { network.invalidateAndCancel() }
        var request = URLRequest(url: connection.url.appendingPathComponent("api/live/advice"))
        request.setValue("Bearer \(connection.token)", forHTTPHeaderField: "Authorization")
        while !Task.isCancelled {
            do {
                let (data, response) = try await network.data(for: request)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if http.statusCode == 401 {
                    connectionStatus = "Backend từ chối API token."
                    pip.adviceTitle = "Kiểm tra API token"
                    pip.adviceDetail = ""
                    return
                }
                guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
                let result = try JSONDecoder().decode(LiveAdvice.self, from: data)
                connectionStatus = result.status
                pip.adviceTitle = result.advice ?? result.status
                pip.adviceDetail = result.summary ?? ""
            } catch {
                guard !Task.isCancelled else { return }
                connectionStatus = "Chưa nhận được phản hồi từ backend. Đang thử lại…"
                pip.adviceTitle = "Mất kết nối"
                pip.adviceDetail = ""
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }
}

private struct AdviceConnection: Equatable {
    let url: URL
    let token: String
    let attempt: UUID
}

private struct LiveAdvice: Decodable {
    let status: String
    let advice: String?
    let summary: String?
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
