import FloridaKit
import SwiftUI

struct LaterReaderView: View {
    let article: LaterArticle
    private let bookmark: ReaderBookmark
    let item: LaterItem
    let markRead: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AppModel.self) private var model
    @State private var editing: LaterItem?
    @AppStorage("later-reader.font") private var font = ReaderFont.literata
    @AppStorage("later-reader.size") private var size = 22
    @AppStorage("later-reader.spacing") private var spacing = 1
    @AppStorage("later-reader.margins") private var margins = 1
    @AppStorage("later-reader.theme") private var themeChoice = ""
    @ScaledMetric(relativeTo: .body) private var scale = 1.0
    @State private var layout: ReaderLayout?
    @State private var position: Int
    @State private var hasTurnedPage = false
    @State private var showControls = true
    @State private var showType = false
    private enum Presentation { case reading, settings, closing }
    @State private var presentation: Presentation = .reading

    init(article: LaterArticle, item: LaterItem, markRead: (() -> Void)?) {
        self.article = article
        self.item = item
        self.markRead = markRead
        bookmark = ReaderBookmark(article: article)
        _position = State(initialValue: bookmark.position ?? 0)
    }

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeChoice) ?? (colorScheme == .dark ? .black : .sepia)
    }

    var body: some View {
        GeometryReader { geometry in
            let typography = ReaderTypography(font: font, size: min(38, CGFloat(size) * scale),
                                              spacing: min(2, max(0, spacing)), theme: theme)
            let metrics = ReaderLayout.Metrics(viewport: geometry.size, margins: min(2, max(0, margins)), type: typography)
            ZStack {
                if let layout, layout.metrics == metrics {
                    let spread = layout.positions.spread(containing: position, columns: metrics.columns)
                    if metrics.columns == 2 {
                        Rectangle()
                            .fill(Color(uiColor: theme.ink).opacity(0.12))
                            .frame(width: 1, height: metrics.measure.height)
                            .position(x: metrics.viewport.width / 2, y: metrics.top + metrics.measure.height / 2)
                            .accessibilityHidden(true)
                    }
                    ReaderPaper(layout: layout, spread: spread, turn: turnPage,
                                toggleControls: { showControls.toggle() }, openLink: { openURL($0) })
                        .frame(width: metrics.viewport.width, height: metrics.viewport.height)
                    footer(layout.positions.percent(at: position, columns: metrics.columns))
                }
                if showControls { toolbar }
            }
            .task(id: metrics) {
                guard metrics.measure.width >= 80, metrics.measure.height >= 70 else { return }
                let updated = ReaderLayout(article: article, metrics: metrics)
                layout = updated
                bookmark.save(position: position, pages: updated.positions, columns: metrics.columns)
            }
        }
        .foregroundStyle(Color(uiColor: theme.ink))
        .background(Color(uiColor: theme.paper).ignoresSafeArea())
        .statusBarHidden()
        .sheet(isPresented: $showType, onDismiss: { presentation = .reading }) { typePanel }
        .sheet(item: $editing) { LaterLabelEditor(item: $0) }
    }

    private func turnPage(_ direction: Int) -> Bool {
        guard let layout, let next = layout.positions.turn(from: position, by: direction, columns: layout.metrics.columns)
        else { return false }
        position = next
        bookmark.saveTurn(position: next, pages: layout.positions, columns: layout.metrics.columns)
        hasTurnedPage = true
        return true
    }

    private func closeReader() {
        if hasTurnedPage { model.requestSync() }
        dismiss()
    }

    private var toolbar: some View {
        let current = LaterItem.Status.allCases.lazy.compactMap { status in
            self.model.later.items(in: status).first { $0.id == self.item.id }
        }.first ?? item
        return HStack(spacing: 6) {
            Button {
                presentation = .closing
                closeReader()
            } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close reader")
            .accessibilityValue(presentation == .closing ? "Closing" : "")
            .disabled(presentation == .settings)
            Spacer()
            LaterStar(item: current) {
                model.write { try $0.setLaterFavorite(id: current.id, isFavorite: !current.isFavorite) }
            }
            Button { editing = current } label: {
                Image(systemName: "tag").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Edit labels")
            .accessibilityValue(current.labels.joined(separator: ", "))
            Button {
                presentation = .settings
                showType = true
            } label: {
                Text("Aa").font(.system(size: 20, weight: .medium, design: .serif)).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Reading settings")
            .accessibilityValue(font.rawValue)
            if let original = item.openURL {
                Link(destination: original) {
                    Image(systemName: "arrow.up.right").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Open original")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func footer(_ percent: Int) -> some View {
        HStack {
            if percent == 100, let markRead {
                Button {
                    markRead()
                    closeReader()
                } label: {
                    Label("Mark read", systemImage: "checkmark.circle").font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("\(percent)%")
                .font(.caption.monospacedDigit())
                .accessibilityLabel("\(percent) percent read")
                .accessibilityIdentifier("later-reader-progress")
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 26)
        .frame(height: 44)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var typePanel: some View {
        NavigationStack {
            Form {
                Picker("Font", selection: $font) {
                    ForEach(ReaderFont.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("later-reader-font")
                .accessibilityValue(font.rawValue)
                Stepper("Text size · \(size)", value: $size, in: 16...34, step: 2)
                Picker("Line spacing", selection: $spacing) {
                    Text("Compact").tag(0); Text("Open").tag(1); Text("Airy").tag(2)
                }
                Picker("Margins", selection: $margins) {
                    Text("Narrow").tag(0); Text("Standard").tag(1); Text("Wide").tag(2)
                }
                Picker("Paper", selection: $themeChoice) {
                    Text("Auto").tag("")
                    ForEach(ReaderTheme.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            .navigationTitle("Reading settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showType = false } } }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(theme == .black ? .dark : .light)
    }
}
