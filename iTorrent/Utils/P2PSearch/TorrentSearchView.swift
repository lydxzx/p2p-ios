//
//  TorrentSearchView.swift
//  P2P Video
//
//  原生 SwiftUI 搜索界面；点击结果把 magnet 交给 App 自己的下载引擎。
//

import SwiftUI
import UIKit

struct TorrentSearchView: View {
    @AppStorage("p2p.search.endpoint") private var endpoint = "http://192.168.1.10:9696/api/v1/search"
    @AppStorage("p2p.search.apiKey") private var apiKey = ""
    @State private var query = ""
    @State private var results: [TorznabResult] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("搜索源") {
                    TextField("Torznab 完整地址", text: $endpoint)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("关键词") {
                    TextField("输入片名或关键词", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await search() }
                    } label: {
                        if isSearching {
                            ProgressView()
                        } else {
                            Label("搜索种子", systemImage: "magnifyingglass")
                        }
                    }
                    .disabled(isSearching || query.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }

                Section("结果 \(results.count)") {
                    if results.isEmpty {
                        Text("还没有搜索结果")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { result in
                            Button {
                                open(result)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.title)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    Text("\(result.sizeText) · \(result.peerText)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if result.magnet == nil {
                                        Text("该结果没有磁力链接")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("种子搜索")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func search() async {
        isSearching = true
        errorMessage = nil
        results = []
        defer { isSearching = false }

        do {
            results = try await TorznabClient.shared.search(
                query: query.trimmingCharacters(in: .whitespaces),
                endpoint: endpoint,
                apiKey: apiKey
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func open(_ result: TorznabResult) {
        guard let magnet = result.magnet, let url = URL(string: magnet) else { return }
        UIApplication.shared.open(url) { accepted in
            if accepted {
                DispatchQueue.main.async { dismiss() }
            }
        }
    }
}
