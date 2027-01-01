import FloridaKit
import SafariServices
import SwiftUI

struct LaterView: View {
    @Environment(AppModel.self) private var model
    @State private var scope = LaterScope()
    @State private var editing: LaterItem?
    @State private var visit = LaterVisit()
    @State private var browser: BrowserLink?
    @State private var reading: Reading?
    @State private var finishedItem: LaterItem?
    @State private var deletingItem: LaterItem?
    var block: CatchUpBlock? = nil

    private var items: [LaterItem] {
        if let block { return model.later.items(in: block) }
        return scope.items(in: model.later)
    }

    var body: some View {
        List {
            if block == nil {
                LaterFilters(scope: $scope, labels: model.later.labels)
            }
            Section {
                if items.isEmpty {
                    Text(block == nil ? "No items here." : "No unread links in this block.")
                        .foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    if block == nil {
                        organizedRow(item)
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if item.status != .read {
                                    Button { update(item, .read) } label: { Label("Mark read", systemImage: "checkmark") }
                                        .tint(.green)
                                }
                            }
                            .swipeActions(allowsFullSwipe: false) {
                                Button(role: .destructive) { deletingItem = item } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                if item.status != .archived {
                                    Button { update(item, .archive) } label: { Label("Archive", systemImage: "archivebox") }
                                        .tint(.indigo)
                                }
                            }
                    } else {
                        HStack {
                            row(item)
                            Button { update(item, .read) } label: { Image(systemName: "checkmark.circle") }
                                .buttonStyle(.borderless)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Mark \(item.title) read")
                        }
                    }
                }
            } footer: {
                if block == nil {
                    Text(model.later.archivedThisMonth(at: model.now, calendar: model.calendar))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .scrollContentBackground(.hidden)
        .background(FloridaStyle.paper)
        .navigationTitle(block == nil ? "Later" : "Catch up")
        .navigationBarTitleDisplayMode(.inline)
        .toastOverlay()
        .sheet(item: $editing) { LaterLabelEditor(item: $0) }
        .fullScreenCover(item: $browser, onDismiss: {
            finishedItem = visit.finish(in: model.later)
        }) { link in
            LaterBrowser(link: link) { browser = nil }
                .ignoresSafeArea()
        }
        .fullScreenCover(item: $reading, onDismiss: { ReaderOrientation.setReading(false) }) { reading in
            LaterReaderView(article: reading.article, item: reading.item,
                            markRead: reading.item.status == .read ? nil : { update(reading.item, .read) })
                .onAppear { ReaderOrientation.setReading(true) }
                .onDisappear { ReaderOrientation.setReading(false) }
        }
        .alert("Finished?", isPresented: Binding(
            get: { finishedItem != nil }, set: { if !$0 { finishedItem = nil } }
        ), presenting: finishedItem) { item in
            Button("Mark read") { update(item, .read) }
            Button("Keep", role: .cancel) {}
        } message: { item in
            Text(item.title)
        }
        .alert("Delete this link?", isPresented: Binding(
            get: { deletingItem != nil }, set: { if !$0 { deletingItem = nil } }
        ), presenting: deletingItem) { item in
            Button("Delete", role: .destructive) { model.write { try $0.deleteLater(id: item.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.title)
        }
    }

    private func organizedRow(_ item: LaterItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                row(item)
                LaterStar(item: item) {
                    model.write { try $0.setLaterFavorite(id: item.id, isFavorite: !item.isFavorite) }
                }
            }
            Button {
                editing = item
            } label: {
                Label(item.labels.isEmpty ? "Add labels" : item.labels.joined(separator: "  ·  "), systemImage: "tag")
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Edit labels for \(item.title)")
            .accessibilityIdentifier("later-labels-\(item.id)")
        }
    }

    private func row(_ item: LaterItem) -> some View {
        let symbol = switch item.kind {
        case .article: "doc.text"
        case .video: "play.rectangle"
        case .other: "link"
        }
        return Button {
            if let article = try? model.database?.laterArticle(id: item.id) {
                reading = Reading(item: item, article: article)
                return
            }
            guard let url = item.openURL else { return }
            visit.open(item)
            browser = BrowserLink(url: url, readerMode: item.kind == .article)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).foregroundStyle(.primary)
                    LaterMetadata(item: item, filtered: scope.filtered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(item.kind.rawValue.capitalized)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(item.openURL == nil)
        .accessibilityIdentifier("later-item-\(item.id)")
    }

    private func update(_ item: LaterItem, _ action: LaterItem.Action) {
        model.write { try $0.setLaterState(id: item.id, action: action) }
    }
}

private struct LaterMetadata: View {
    let item: LaterItem
    let filtered: Bool
    private let bookmark: ReaderBookmark
    @AppStorage private var percent: Int?

    init(item: LaterItem, filtered: Bool) {
        self.item = item
        self.filtered = filtered
        bookmark = ReaderBookmark(id: item.id)
        _percent = AppStorage(bookmark.percentKey)
    }

    var body: some View {
        let status = item.readingStatus(position: bookmark.position, percent: percent, filtered: filtered)
        Text("\(item.site) · \(item.laterEstimateLabel)\(status.isEmpty ? "" : " · \(status)")")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        if item.kind == .article, item.status != .read, let percent, percent > 0 {
            ProgressView(value: Double(percent), total: 100)
                .tint(.secondary)
                .accessibilityHidden(true)
        }
    }
}

private struct Reading: Identifiable {
    let item: LaterItem
    let article: LaterArticle
    var id: String { item.id }
}

private struct BrowserLink: Identifiable {
    let url: URL
    let readerMode: Bool
    var id: URL { url }
}

private struct LaterBrowser: UIViewControllerRepresentable {
    let link: BrowserLink
    let dismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = link.readerMode
        let controller = SFSafariViewController(url: link.url, configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let dismiss: () -> Void

        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }

        nonisolated func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            Task { @MainActor in dismiss() }
        }
    }
}
