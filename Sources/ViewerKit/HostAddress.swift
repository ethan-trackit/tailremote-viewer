import Foundation

/// 사용자가 입력한 주소를 TailRemote 호스트 URL로 바꾼다.
enum HostAddress {
    /// Tailscale 모드는 HTTPS 7443, Direct 모드는 HTTP 7444를 기본으로 쓴다.
    private static let tailscalePort = 7443
    private static let directPort = 7444

    static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        let hasScheme = trimmed.contains("://")
        guard var parts = URLComponents(string: hasScheme ? trimmed : "https://" + trimmed),
              let host = parts.host, !host.isEmpty,
              parts.scheme == "https" || parts.scheme == "http" else { return nil }

        if !hasScheme, isLocal(host) || parts.port == directPort { parts.scheme = "http" }
        if parts.port == nil {
            if !hasScheme {
                parts.port = parts.scheme == "http" ? directPort : tailscalePort
            } else if host.hasSuffix(".ts.net") {
                parts.port = tailscalePort
            }
        }
        if parts.path.isEmpty { parts.path = "/" }
        return parts.url
    }

    /// 최근 목록에 저장할 주소. 접속 토큰이 들어갈 수 있는 경로와 쿼리를 뺀다.
    static func withoutSecrets(_ url: URL) -> String {
        var parts = URLComponents()
        parts.scheme = url.scheme
        parts.host = url.host
        parts.port = url.port
        return parts.string ?? ""
    }

    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        a.scheme == b.scheme && a.host == b.host && effectivePort(a) == effectivePort(b)
    }

    private static func effectivePort(_ url: URL) -> Int {
        url.port ?? (url.scheme == "http" ? 80 : 443)
    }

    private static func isLocal(_ host: String) -> Bool {
        if host.hasSuffix(".local") || host.contains(":") { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { UInt8($0) != nil }
    }
}
