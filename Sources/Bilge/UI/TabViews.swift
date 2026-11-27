import AppKit
import MacUtilityKit
import Quartz
import BilgeCore
import SwiftUI

// MARK: - Disk map (#1)

struct DiskMapView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        if let map = appState.diskMap {
            let current = appState.folderStack.last
            let entries = current?.entries ?? map.entries
            let biggest = Double(entries.first?.bytes ?? 1)
            VStack(spacing: 0) {
                HStack {
                    if current != nil {
                        Button { appState.drillUp() } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                        Text(abbreviate(current!.url.path)).lineLimit(1).truncationMode(.head)
                    } else {
                        Text("\(ByteFormat.string(map.volumeUsed)) used · \(ByteFormat.string(map.unaccounted)) macOS & system data")
                    }
                    Spacer()
                    if appState.scanning == .map { ProgressView().controlSize(.small) }
                    MUKIconButton(systemImage: "arrow.clockwise", help: "Scan again") { appState.scan(.map) }
                }
                .font(.caption).padding(.horizontal, MUKTheme.edgePadding).padding(.bottom, 4)
                List(entries) { entry in
                    SizeRow(name: current == nil ? entry.name : entry.name + (entry.isDirectory ? "/" : ""),
                            path: current == nil ? nil : nil, bytes: entry.bytes, fraction: Double(entry.bytes) / max(1, biggest),
                            selected: current == nil ? nil : appState.binding(for: entry.url, bytes: entry.bytes, category: "Disk map"),
                            trailingNote: entry.unreadable > 0 ? "\(entry.unreadable) items unreadable" : nil)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if entry.isDirectory { appState.drill(into: entry.url) } }
                        .contextMenu {
                            if entry.isDirectory { Button("Open") { appState.drill(into: entry.url) } }
                            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                        }
                }
                .listStyle(.plain)
                Text("Double-click a folder to look inside.").font(.caption2).foregroundStyle(.secondary).padding(4)
            }
        } else {
            ScanPrompt(appState: appState, tab: .map, detail: "Measure every big folder on this Mac, biggest first.")
        }
    }
}

// MARK: - Developer junk (#2)

struct DeveloperView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        if let categories = appState.developer {
            let biggest = Double(categories.first?.bytes ?? 1)
            List {
                ForEach(categories) { category in
                    Section {
                        if let command = category.toolCommand {
                            HStack {
                                Text("Clean with: \(command)").font(.caption.monospaced())
                                Spacer()
                                Button("Copy") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(command, forType: .string)
                                }.controlSize(.small)
                            }
                        }
                        ForEach(category.items) { item in
                            SizeRow(name: item.name, path: abbreviate(item.url.path), bytes: item.bytes,
                                    fraction: Double(item.bytes) / max(1, biggest),
                                    selected: category.toolCommand == nil
                                        ? appState.binding(for: item.url, bytes: item.bytes, category: category.name) : nil)
                        }
                    } header: {
                        HStack {
                            Text(category.name)
                            Spacer()
                            Text(ByteFormat.string(category.bytes)).monospacedDigit()
                        }
                        .help(category.detail)
                    }
                }
            }
            .listStyle(.plain)
            .overlay(alignment: .topTrailing) {
                MUKIconButton(systemImage: "arrow.clockwise", help: "Scan again") { appState.scan(.developer) }.padding(6)
            }
        } else {
            ScanPrompt(appState: appState, tab: .developer,
                       detail: "Xcode DerivedData and Archives, device support, simulators, package caches, node_modules, Docker.")
        }
    }
}

// MARK: - Big and old files (#3)

struct BigFilesView: View {
    @ObservedObject var appState: AppState
    @State private var sortByDate = false
    private let quickLook = QuickLook()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Over", selection: $appState.bigFileMinMB) {
                    ForEach([100, 500, 1000, 5000], id: \.self) { Text($0 >= 1000 ? "\($0 / 1000) GB" : "\($0) MB").tag($0) }
                }.frame(width: 120)
                Picker("unused", selection: $appState.bigFileMonths) {
                    Text("any time").tag(0)
                    ForEach([3, 6, 12, 24], id: \.self) { Text("\($0) months").tag($0) }
                }.frame(width: 160)
                Spacer()
                MUKIconButton(systemImage: "arrow.clockwise", help: "Scan") { appState.scan(.big) }
            }
            .controlSize(.small).font(.caption)
            .padding(.horizontal, MUKTheme.edgePadding).padding(.bottom, 4)

            if let files = appState.bigFiles {
                Picker("", selection: $sortByDate) {
                    Text("Biggest").tag(false)
                    Text("Oldest opened").tag(true)
                }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, MUKTheme.edgePadding)
                let sorted = sortByDate ? files.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) } : files
                let biggest = Double(files.first?.bytes ?? 1)
                if files.isEmpty {
                    MUKEmptyState(title: "No big files", detail: "Nothing matched these limits.", systemImage: "checkmark.circle")
                        .frame(maxHeight: .infinity)
                }
                List(sorted) { file in
                    SizeRow(name: file.url.lastPathComponent, path: nil, bytes: file.bytes, fraction: Double(file.bytes) / max(1, biggest),
                            selected: appState.binding(for: file.url, bytes: file.bytes, category: "Big files"),
                            trailingNote: "\(file.lastUsed.map { "opened " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "never opened") · \(abbreviate(file.url.deletingLastPathComponent().path))")
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { quickLook.show(file.url) }
                        .contextMenu {
                            Button("Quick Look") { quickLook.show(file.url) }
                            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                        }
                }
                .listStyle(.plain)
            } else {
                ScanPrompt(appState: appState, tab: .big, detail: "Large files in your home folder, with when you last opened them.")
            }
        }
    }
}

/// Minimal Quick Look panel driver.
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    private var url: URL?

    func show(_ url: URL) {
        self.url = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { url as NSURL? }
}

// MARK: - Leftovers (#4)

struct LeftoversView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        if let apps = appState.leftovers {
            let biggest = Double(apps.first?.bytes ?? 1)
            List {
                Text("Named after apps that are not in Applications. Check before removing: some belong to command-line tools.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(apps) { app in
                    Section {
                        ForEach(app.items) { item in
                            SizeRow(name: abbreviate(item.url.path), path: nil, bytes: item.bytes,
                                    fraction: Double(item.bytes) / max(1, biggest),
                                    selected: appState.binding(for: item.url, bytes: item.bytes, category: "Leftovers: \(app.bundleID)"))
                        }
                    } header: {
                        HStack {
                            Text(app.bundleID)
                            Spacer()
                            Text(ByteFormat.string(app.bytes)).monospacedDigit()
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay(alignment: .topTrailing) {
                MUKIconButton(systemImage: "arrow.clockwise", help: "Scan again") { appState.scan(.leftovers) }.padding(6)
            }
        } else {
            ScanPrompt(appState: appState, tab: .leftovers, detail: "Support files, caches and preferences of apps you already deleted.")
        }
    }
}

// MARK: - Review (#5)

/// The only way to remove anything: shows every path and the total, then moves them to the Trash.
struct ReviewView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        let plan = appState.plan
        let items = plan?.items ?? []
        MUKPopoverShell {
            MUKBackHeader(title: "Review", onBack: { appState.screen = .main })
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(items.count) item(s) will be moved to the Trash, freeing about \(ByteFormat.string(plan?.totalBytes ?? 0)) once you empty it.")
                    .font(.callout)
                    .padding(.horizontal, MUKTheme.edgePadding).padding(.top, 10)
                List {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.url.path).font(.caption.monospaced()).textSelection(.enabled)
                            Spacer()
                            Text(ByteFormat.string(item.bytes)).font(.caption).monospacedDigit()
                        }
                    }
                    if let refused = plan?.refused, !refused.isEmpty {
                        Section("Skipped by the safety rules") {
                            ForEach(refused, id: \.item.id) { entry in
                                Text("\(entry.item.url.path) — \(entry.reason)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                HStack {
                    Text("Nothing is deleted permanently. Every cleanup is logged.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { appState.screen = .main }
                    Button("Move to Trash") { appState.confirm(shownPaths: items.map(\.url.path)) }
                        .disabled(items.isEmpty)
                }
                .padding(.horizontal, MUKTheme.edgePadding).padding(.bottom, 10)
            }
        }
    }
}
