//
//  TorrentSearchView.swift
//  P2P Video
//
//  原生 SwiftUI 搜索界面；点击结果把 magnet 交给 App 自己的下载引擎。
//

import SwiftUI
import UIKit

struct TorrentSearchView: View {
    private let endpoint = "https://p2p-search-proxy.app.workbuddy.host/?sharecode=JEW6FLIVV5&format=json"
    private let apiKey = "x"
    @State private var query = ""
    @State private var results: [TorznabResult] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var viaText: String?
    @AppStorage("customSearchEndpoint") private var customEndpoint = ""
    @State private var showServerSetup = false
    @State private var serverInput = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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

                Section("结果 \(results.count)\(viaText.map { " · 来自\($0)" } ?? "")") {
                    if results.isEmpty {
                        Text(viaText == nil ? "还没有搜索结果" : "该关键词没有搜到种子。试试英文名（如 interstellar），或换个说法。")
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
                    Button {
                        serverInput = customEndpoint
                        showServerSetup = true
                    } label: {
                        Image(systemName: customEndpoint.isEmpty ? "server.rack" : "server.rack.fill")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("家里搜索服务器", isPresented: $showServerSetup) {
                TextField("http://192.168.1.28:3000", text: $serverInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存") {
                    customEndpoint = serverInput.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                Button("清除", role: .destructive) {
                    customEndpoint = ""
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("填写家里电脑上的搜索服务地址（如 http://192.168.1.28:3000），需与手机连同一 Wi-Fi。留空则自动搜索。")
            }
        }
    }

    private func search() async {
        isSearching = true
        errorMessage = nil
        results = []
        viaText = nil
        defer { isSearching = false }

        do {
            let out = try await TorznabClient.shared.search(
                query: query.trimmingCharacters(in: .whitespaces),
                endpoint: endpoint,
                apiKey: apiKey,
                custom: customEndpoint.isEmpty ? nil : customEndpoint
            )
            results = out.results
            viaText = out.via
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
