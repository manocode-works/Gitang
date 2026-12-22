import Foundation

enum RepositoryOrganization {
    static func name(from remote: String) -> String? {
        let value = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        let host: String
        let path: String
        if value.contains("://"), let url = URLComponents(string: value), let remoteHost = url.host {
            host = remoteHost.lowercased()
            path = url.path
        } else if let colon = value.firstIndex(of: ":"),
                  let at = value[..<colon].lastIndex(of: "@") {
            host = String(value[value.index(after: at)..<colon]).lowercased()
            path = String(value[value.index(after: colon)...])
        } else {
            return nil
        }
        guard let owner = path.split(separator: "/").first.map(String.init), !owner.isEmpty else { return nil }
        let decoded = owner.removingPercentEncoding ?? owner
        return host == "github.com" ? decoded : "\(host) / \(decoded)"
    }

    static func forRepository(at path: String) async -> String {
        guard FileManager.default.fileExists(atPath: path) else { return "Unavailable" }
        let repo = URL(fileURLWithPath: path)
        do {
            let origin = try await GitProcess.run(["remote", "get-url", "origin"], in: repo)
            if origin.code == 0, let name = name(from: origin.stdout) { return name }
            let names = try await GitProcess.run(["remote"], in: repo)
            guard names.code == 0, let first = names.stdout.split(separator: "\n").first else {
                return "Local repositories"
            }
            let fallback = try await GitProcess.run(["remote", "get-url", String(first)], in: repo)
            return fallback.code == 0 ? name(from: fallback.stdout) ?? "Local repositories" : "Local repositories"
        } catch {
            return "Local repositories"
        }
    }
}
