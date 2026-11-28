//
//  TorznabModels.swift
//  P2P Video
//
//  搜索结果模型
//

import Foundation

struct TorznabResult: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let magnet: String?
    let link: String
    let size: Int64?
    let seeders: Int?
    let leechers: Int?

    init(title: String, magnet: String?, link: String, size: Int64?, seeders: Int?, leechers: Int?) {
        self.title = title
        self.magnet = magnet
        self.link = link
        self.size = size
        self.seeders = seeders
        self.leechers = leechers
    }

    var sizeText: String {
        guard let size else { return "未知大小" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }

    var peerText: String {
        "种子 \(seeders.map(String.init) ?? "?") · 用户 \(leechers.map(String.init) ?? "?")"
    }
}
