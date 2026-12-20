import AppKit
import Foundation

@MainActor
final class UpdateChecker: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate(version: String)
        case updateAvailable(version: String, url: URL)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private let repoURL = URL(string: "https://api.github.com/repos/mukhammadxuja/UZHarf/releases/latest")!
    private let fallbackURL = URL(string: "https://github.com/mukhammadxuja/UZHarf/releases/latest")!

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    func check() {
        guard status != .checking else { return }
        status = .checking

        var request = URLRequest(url: repoURL)
        request.timeoutInterval = 8
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    self.status = .failed("HTTP error")
                    return
                }
                let payload = try JSONDecoder().decode(ReleasePayload.self, from: data)
                let remote = payload.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let local = self.currentVersion.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                let url = URL(string: payload.htmlURL) ?? self.fallbackURL
                if Self.isNewer(remote: remote, than: local) {
                    self.status = .updateAvailable(version: remote, url: url)
                } else {
                    self.status = .upToDate(version: local)
                }
            } catch {
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    func openLatestRelease() {
        if case .updateAvailable(_, let url) = status {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(fallbackURL)
        }
    }

    private static func isNewer(remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator: ".").compactMap { Int($0) }
        let count = max(r.count, l.count)
        for index in 0..<count {
            let rv = index < r.count ? r[index] : 0
            let lv = index < l.count ? l[index] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private struct ReleasePayload: Decodable {
        let tagName: String
        let htmlURL: String

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
        }
    }
}
