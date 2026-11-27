import AppKit
import MacUtilityKit
import BilgeCore
import SwiftUI

struct MainPopoverView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        switch appState.screen {
        case .main: main
        case .review: ReviewView(appState: appState)
        }
    }

    private var main: some View {
        MUKPopoverShell(message: appState.message.map { MUKStatusMessage($0) }) {
            MUKHeader(title: "Bilge", subtitle: subtitle, systemImage: "internaldrive") {
                Menu {
                    Button("Open Cleanup Log") { appState.openLog() }
                    Button("Full Disk Access Settings…") { FullDiskAccess.openSettings() }
                    Divider()
                    Button("Quit Bilge") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
        } content: {
            VStack(spacing: 0) {
                if !appState.hasFullDiskAccess {
                    HStack {
                        Text("Without Full Disk Access some folders can't be measured.")
                            .font(.caption)
                        Spacer()
                        Button("Allow…") { FullDiskAccess.openSettings() }.controlSize(.small)
                    }
                    .padding(.horizontal, MUKTheme.edgePadding).padding(.vertical, 6)
                    .background(MUKTheme.warning.opacity(0.15))
                }
                Picker("", selection: $appState.tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, MUKTheme.edgePadding).padding(.vertical, 8)

                Group {
                    switch appState.tab {
                    case .map: DiskMapView(appState: appState)
                    case .developer: DeveloperView(appState: appState)
                    case .big: BigFilesView(appState: appState)
                    case .leftovers: LeftoversView(appState: appState)
                    }
                }
                .frame(maxHeight: .infinity)

                Divider().opacity(0.5)
                HStack {
                    Text(appState.selection.isEmpty ? "Nothing selected"
                         : "\(appState.selection.count) selected · \(ByteFormat.string(appState.selectedBytes))")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if !appState.selection.isEmpty {
                        Button("Clear") { appState.selection = [:] }
                    }
                    Button("Review…") { appState.review() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(appState.selection.isEmpty)
                }
                .padding(.horizontal, MUKTheme.edgePadding).padding(.vertical, 10)
            }
        }
    }

    private var subtitle: String {
        if let map = appState.diskMap {
            return "\(ByteFormat.string(map.volumeAvailable)) free of \(ByteFormat.string(map.volumeTotal))"
        }
        return "Nothing is removed without your review"
    }
}

// MARK: - Shared pieces

/// "Scan" placeholder / progress shown before a tab has results.
struct ScanPrompt: View {
    @ObservedObject var appState: AppState
    let tab: Tab
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            if appState.scanning == tab {
                ProgressView().controlSize(.small)
                Text("Scanning…").foregroundStyle(.secondary)
            } else {
                MUKEmptyState(title: tab.rawValue, detail: detail, systemImage: "magnifyingglass")
                MUKPrimaryButton("Scan", systemImage: "magnifyingglass") { appState.scan(tab) }
                    .frame(width: 140)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One sized row: optional checkbox, name, path, size bar, size.
struct SizeRow: View {
    let name: String
    let path: String?
    let bytes: Int64
    let fraction: Double
    var selected: Binding<Bool>?
    var trailingNote: String?

    var body: some View {
        HStack(spacing: 8) {
            if let selected {
                Toggle("", isOn: selected).labelsHidden().toggleStyle(.checkbox)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(ByteFormat.string(bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    Capsule().fill(MUKTheme.accentGradient)
                        .frame(width: max(2, geo.size.width * min(1, fraction)), height: 3)
                }
                .frame(height: 3)
                if let note = trailingNote ?? path {
                    Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

extension AppState {
    func binding(for url: URL, bytes: Int64, category: String) -> Binding<Bool>? {
        guard SafetyPolicy.default.isAllowed(url) else { return nil }
        return Binding(get: { self.isSelected(url) }, set: { _ in self.toggle(url, bytes: bytes, category: category) })
    }
}

func abbreviate(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }
