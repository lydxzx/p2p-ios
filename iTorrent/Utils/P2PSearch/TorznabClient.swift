//
//  TorznabClient.swift
//  P2P Video
//
//  最小化的 Torznab 搜索客户端，无第三方依赖。
//  endpoint 填完整搜索地址，例如 Prowlarr:
//  http://192.168.1.10:9696/api/v1/search
//

import Foundation

enum TorznabError: LocalizedError {
    case invalidEndpoint
    case httpStatus(Int)
    case parseFailed(details: String?)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "搜索地址无效，请填写完整 Torznab 地址"
        case .httpStatus(let code):
            return "服务器返回 \(code)，请检查地址和 API Key"
        case .parseFailed(let details):
            if let details, !details.isEmpty {
                return "无法解析搜索结果。原始响应：\(details)"
            }
            return "无法解析搜索结果，请确认该地址是 Torznab 接口"
        }
    }
}

final class TorznabClient {
    static let shared = TorznabClient()

    /// Search priority: user-configured LAN server -> direct TPB API -> proxy.
    /// Each level falls through to the next when it fails or returns nothing.
    func search(query: String, endpoint: String, apiKey: String, custom: String? = nil) async throws -> (results: [TorznabResult], via: String) {
        if let custom, !custom.isEmpty {
            if let lan = try? await searchJSONServer(base: custom, query: query), !lan.isEmpty {
                return (lan, "家里服务器")
            }
        }

        if let direct = try? await searchApibayDirect(query: query), !direct.isEmpty {
            return (direct, "直连 TPB")
        }

        guard var components = URLComponents(string: endpoint) else {
            throw TorznabError.invalidEndpoint
        }
        // Endpoint may already carry its own query items (e.g. a sharecode);
        // merge instead of overwriting them.
        let existing = components.queryItems ?? []
        var items = existing.filter { !["apikey", "t", "q"].contains($0.name) }
        items.append(contentsOf: [
            URLQueryItem(name: "apikey", value: apiKey),
            URLQueryItem(name: "t", value: "search"),
            URLQueryItem(name: "q", value: query)
        ])
        components.queryItems = items
        guard let url = components.url else {
            throw TorznabError.invalidEndpoint
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TorznabError.httpStatus(http.statusCode)
        }

        // Prefer the JSON payload (built-in proxy supports format=json);
        // it avoids all the XML namespace edge cases.
        if let payload = try? JSONDecoder().decode(SearchJSONResponse.self, from: data) {
            let mapped = payload.results.map {
                TorznabResult(
                    title: $0.title,
                    magnet: $0.magnet,
                    link: $0.magnet ?? "",
                    size: $0.size,
                    seeders: $0.seeders,
                    leechers: $0.leechers
                )
            }
            if mapped.isEmpty {
                return ([], "代理（无结果）")
            }
            return (mapped, "代理")
        }

        let xmlParser = XMLParser(data: data)
        let delegate = TorznabXMLParser()
        xmlParser.delegate = delegate
        guard xmlParser.parse(), delegate.finished else {
            let snippet = String(data: data.prefix(160), encoding: .utf8) ?? "非文本响应（\(data.count) 字节）"
            throw TorznabError.parseFailed(details: snippet)
        }
        return (delegate.results, "代理(XML)")
    }

    private static let trackers = [
        "udp://tracker.opentrackr.org:1337/announce",
        "udp://open.stealth.si:80/announce",
        "udp://tracker.torrent.eu.org:451/announce",
        "udp://tracker.dler.org:6969/announce"
    ]

    private static func magnetFor(_ hash: String, _ name: String) -> String {
        let dn = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        var m = "magnet:?xt=urn:btih:\(hash)&dn=\(dn)"
        for t in trackers {
            let tr = t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t
            m += "&tr=\(tr)"
        }
        return m
    }

    /// Direct connection to the public TPB API (no middleman).
    private func searchApibayDirect(query: String) async throws -> [TorznabResult] {
        var components = URLComponents(string: "https://apibay.org/q.php")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "cat", value: "200")
        ]
        guard let url = components.url else {
            throw TorznabError.invalidEndpoint
        }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TorznabError.httpStatus(http.statusCode)
        }
        let rows = try JSONDecoder().decode([ApibayItem].self, from: data)
        let placeholder = String(repeating: "0", count: 40)
        return rows
            .filter { $0.info_hash != placeholder && $0.name != "No results returned" }
            .map {
                let m = Self.magnetFor($0.info_hash, $0.name)
                return TorznabResult(
                    title: $0.name,
                    magnet: m,
                    link: m,
                    size: Int64($0.size ?? ""),
                    seeders: Int($0.seeders ?? ""),
                    leechers: Int($0.leechers ?? "")
                )
            }
    }

    /// Query a user-configured search server (e.g. a LAN instance of the
    /// search proxy). Expects the JSON format ({results:[...]}).
    private func searchJSONServer(base: String, query: String) async throws -> [TorznabResult] {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        var components = URLComponents(string: trimmed)
        components?.queryItems = [
            URLQueryItem(name: "apikey", value: "x"),
            URLQueryItem(name: "t", value: "search"),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else {
            throw TorznabError.invalidEndpoint
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TorznabError.httpStatus(http.statusCode)
        }
        let payload = try JSONDecoder().decode(SearchJSONResponse.self, from: data)
        return payload.results.map {
            TorznabResult(
                title: $0.title,
                magnet: $0.magnet,
                link: $0.magnet ?? "",
                size: $0.size,
                seeders: $0.seeders,
                leechers: $0.leechers
            )
        }
    }
}

private struct ApibayItem: Decodable {
    let name: String
    let info_hash: String
    let seeders: String?
    let leechers: String?
    let size: String?
}

private struct SearchJSONResponse: Decodable {
    let results: [SearchJSONItem]
}

private struct SearchJSONItem: Decodable {
    let title: String
    let magnet: String?
    let size: Int64?
    let seeders: Int?
    let leechers: Int?
}

private final class TorznabXMLParser: NSObject, XMLParserDelegate {
    private(set) var results: [TorznabResult] = []
    private(set) var finished = false

    private var inItem = false
    private var fields: [String: String] = [:]
    private var currentElement: String?

    func parserDidEndDocument(_ parser: XMLParser) {
        finished = true
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        finished = false
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "item" {
            inItem = true
            fields = [:]
            return
        }
        guard inItem else { return }

        // Namespace-prefixed elements arrive as e.g. "torznab:attr".
        if elementName.hasSuffix(":attr") || elementName == "attr",
           let name = attributeDict["name"],
           let value = attributeDict["value"] {
            fields[name] = value
            return
        }
        currentElement = elementName
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem, let element = currentElement else { return }
        fields[element, default: ""] += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        defer { if elementName == currentElement { currentElement = nil } }

        if elementName == "item", inItem {
            let title = fields["title"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "未命名"
            let link = fields["link"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let magnetCandidate = fields["magneturl"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let magnet = magnetCandidate ?? (link.hasPrefix("magnet:") ? link : nil)

            let result = TorznabResult(
                title: title,
                magnet: magnet,
                link: link,
                size: Int64(fields["size"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
                seeders: Int(fields["seeders"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
                leechers: Int(fields["leechers"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            )
            results.append(result)
            inItem = false
            fields = [:]
        }
    }
}
