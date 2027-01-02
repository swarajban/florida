import FloridaKit
import SwiftUI

struct LaterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var scope = LaterScope()
    @State private var editing: LaterItem?
    @State private var selectedID: String?
    @State private var deleting: LaterItem?
    @State private var error: String?

    private var items: [LaterItem] {
        scope.items(in: model.later)
    }

    var body: some View {
        let selected = items.first { $0.id == selectedID }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Later", systemImage: "bookmark")
                    .font(.headline)
                Spacer()
                LaterFilters(scope: $scope, labels: model.later.labels)
                    .frame(width: 340)
            }
            List(selection: $selectedID) {
                ForEach(items) { item in
                    HStack {
                        LaterLinkRow(item: item, showsStatus: scope.filtered) { selectedID = item.id }
                        Button { editing = item } label: {
                            Label(item.labels.isEmpty ? "Add labels" : item.labels.joined(separator: " · "), systemImage: "tag")
                                .lineLimit(2)
                                .frame(maxWidth: 190, alignment: .trailing)
                        }
                        .buttonStyle(.borderless)
                        .help("Edit labels for \(item.title)")
                        .accessibilityIdentifier("later-labels-\(item.id)")
                        LaterStar(item: item) {
                            error = model.writeLater {
                                try $0.setLaterFavorite(id: item.id, isFavorite: !item.isFavorite)
                            }
                        }
                    }
                    .tag(item.id)
                }
            }
            .listStyle(.inset)
            .overlay {
                if items.isEmpty {
                    Text("No items here.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("later-empty")
                }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Text(model.later.archivedThisMonth(at: model.clockNow, calendar: model.calendar))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Original") {
                    if let url = selected?.openURL { openURL(url) }
                }
                .disabled(selected?.openURL == nil)
                .keyboardShortcut(.return, modifiers: selected?.kind == .article ? [.command] : [])
                if let selected, selected.kind == .article {
                    Button("Read") { model.openLater(selected) }
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("later-read")
                }
                Button("Mark read") {
                    if let selected {
                        error = model.writeLater { try $0.setLaterState(id: selected.id, action: .read) }
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .help("Mark the selected link read (⌘⇧R)")
                .accessibilityIdentifier("later-mark-read")
                .disabled(selected == nil || selected?.status == .read)
                Button("Archive") {
                    if let selected {
                        error = model.writeLater { try $0.setLaterState(id: selected.id, action: .archive) }
                    }
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .help("Archive the selected link (⌘⇧A)")
                .disabled(selected == nil || selected?.status == .archived)
                Button("Delete") { deleting = selected }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .help("Delete the selected link (⌘⌫)")
                    .disabled(selected == nil)
                Button("Close") { model.isLaterOpen = false }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("later-close")
            }
        }
        .padding(16)
        .frame(width: 780, height: 460)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("later-sheet")
        .sheet(item: $editing) { LaterLabelEditor(item: $0) }
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            if selectedID.map(ids.contains) != true { selectedID = ids.first }
        }
        .alert("Delete this link?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button("Delete", role: .destructive) {
                error = model.writeLater { try $0.deleteLater(id: item.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.title)
        }
    }
}

struct LaterLinkRow: View {
    @Environment(AppModel.self) private var model
    let item: LaterItem
    let showsStatus: Bool
    let select: (() -> Void)?
    @AppStorage private var percent: Int?

    init(item: LaterItem, showsStatus: Bool = false, select: (() -> Void)? = nil) {
        self.item = item
        self.showsStatus = showsStatus
        self.select = select
        _percent = AppStorage(ReaderBookmark(id: item.id).percentKey)
    }

    var body: some View {
        let symbol = switch item.kind {
        case .article: "doc.text"
        case .video: "play.rectangle"
        case .other: "link"
        }
        Button {
            if let select, item.kind == .article, let event = NSApp.currentEvent,
               event.type == .leftMouseUp || event.type == .leftMouseDown {
                select()
                guard event.clickCount == 2 else { return }
            }
            model.openLater(item)
        } label: {
            HStack {
                linkLabel(symbol)
                if select != nil { Spacer() }
                if showsStatus {
                    Text(item.status.laterDisplayTitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .contextMenu {
            if item.kind == .article { Button("Read") { model.openLater(item) } }
            if let url = item.openURL { Link("Open Original", destination: url) }
        }
        .disabled(item.openURL == nil)
        .accessibilityLabel(item.title)
        .accessibilityValue("\(item.kind.rawValue.capitalized), \(detail)")
        .accessibilityIdentifier("later-item-\(item.id)")
    }

    private func linkLabel(_ symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).lineLimit(1)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .accessibilityLabel(item.kind.rawValue.capitalized)
        }
    }

    private var detail: String {
        let source = "\(item.site) · \(item.laterEstimateLabel)"
        guard item.kind == .article, item.status != .read, let percent, percent > 0 else { return source }
        return "\(source) · \(percent)%"
    }
}
