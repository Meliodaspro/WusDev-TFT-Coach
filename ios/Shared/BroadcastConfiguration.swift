import Foundation

struct BroadcastConfiguration {
    static let extensionID = "cloud.wusdev.tftcoach.broadcast"
    static let groupID = "group.cloud.wusdev.tftcoach"
    static let settingsKey = "broadcastSettings"

    let baseURL: URL
    let token: String
    let interval: Int

    init?(address: String, token: String, interval: Int) {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...10).contains(interval) else { return nil }
        self.baseURL = url
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.interval = interval
    }

    static func load() -> Self? {
        guard let values = UserDefaults(suiteName: groupID)?.dictionary(forKey: settingsKey),
              let address = values["address"] as? String, let token = values["token"] as? String,
              let interval = values["interval"] as? Int else { return nil }
        return Self(address: address, token: token, interval: interval)
    }

    func save() -> Bool {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.groupID) != nil,
              let defaults = UserDefaults(suiteName: Self.groupID) else { return false }
        defaults.set(["address": baseURL.absoluteString, "token": token, "interval": interval],
                     forKey: Self.settingsKey)
        return true
    }
}
