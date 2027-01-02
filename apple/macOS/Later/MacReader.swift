import FloridaKit
import SwiftUI

struct MacReader: View {
    let session: ReadingSession
    let item: LaterItem
    let close: () -> Void
    @State private var settings = false
    @AppStorage("later-reader.font") private var face = BookFace.literata
    @AppStorage("later-reader.size") private var size = 20
    @AppStorage("later-reader.spacing") private var spacing = 1
    @AppStorage("later-reader.margins") private var margins = 1
    @AppStorage("later-reader.paper") private var paper = BookPaper.sepia

    private var ink: Color { Color(nsColor: paper.ink) }
    private var accent: Color { Color(nsColor: paper.accent) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            GeometryReader { proxy in
                let pointSize = CGFloat(min(32, max(16, size)))
                let spread = ReaderSpread(viewport: proxy.size, typeSize: pointSize, margins: margins)
                let format = BookFormat(spread: spread, size: pointSize, spacing: spacing, face: face, paper: paper)
                ZStack {
                    if let book = session.book { pages(book) }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .clipped()
                .task(id: format) {
                    guard spread.pageSize.height > 140, spread.pageSize.width > 160 else { return }
                    if session.book != nil {
                        do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
                    }
                    session.reflow(format)
                }
            }
            ZStack {
                if let book = session.book { footer(book) }
            }
            .frame(height: 68)
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
        .background(Color(nsColor: paper.background).ignoresSafeArea())
        .preferredColorScheme(paper == .black ? .dark : .light)
    }

    private var toolbar: some View {
        HStack(spacing: 20) {
            Button(action: close) {
                Label("Back", systemImage: "chevron.left")
            }
            .help("Back (Esc)")
            .accessibilityIdentifier("reader-back")
            Spacer()
            Button { settings.toggle() } label: {
                Text("Aa").font(.system(size: 18, weight: .medium, design: .serif))
            }
            .accessibilityLabel("Reading settings")
            .accessibilityIdentifier("reader-type")
            .help("Reading settings")
            .popover(isPresented: $settings, arrowEdge: .bottom) { typePanel }
            if let url = item.openURL {
                Link(destination: url) {
                    Label("Open Original", systemImage: "arrow.up.right").labelStyle(.iconOnly)
                }
                .help("Open Original")
            }
        }
        .padding(.horizontal, 32)
        .overlay {
            Text(session.article.site.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(2)
                .lineLimit(1)
                .padding(.horizontal, 140)
        }
        .foregroundStyle(ink.opacity(0.68))
        .frame(height: 68)
    }

    private func pages(_ book: ReaderBook) -> some View {
        let spread = book.format.spread
        let visible = book.pages.spread(containing: session.position, columns: spread.columns)
        return HStack(spacing: spread.gutter) {
            ForEach(0..<spread.columns, id: \.self) { column in
                let index = visible.lowerBound + column
                ZStack {
                    if visible.contains(index) { BookPage(book: book, index: index) }
                }
                .frame(width: spread.pageSize.width, height: spread.pageSize.height)
            }
        }
        .overlay {
            if spread.columns == 2 {
                Rectangle().fill(ink.opacity(0.12)).frame(width: 1)
            }
        }
    }

    private func footer(_ book: ReaderBook) -> some View {
        let columns = book.format.spread.columns
        let visible = book.pages.spread(containing: session.position, columns: columns)
        let percent = book.pages.percent(at: session.position, columns: columns)
        let page = visible.count == 2 ? "\(visible.lowerBound + 1)–\(visible.upperBound)" : "\(visible.upperBound)"
        return HStack(spacing: 18) {
            Button { session.turn(-1) } label: { Image(systemName: "chevron.left").frame(width: 26, height: 28) }
                .disabled(visible.lowerBound == 0)
                .help("Previous page (←)")
            Text("\(page) of \(book.ranges.count)")
                .accessibilityIdentifier("reader-page-\(visible.lowerBound + 1)")
            Capsule().fill(ink.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule().fill(accent).frame(width: CGFloat(percent) * 1.25)
                }
                .frame(width: 125, height: 3)
            Text("\(percent)%")
            Button { session.turn(1) } label: { Image(systemName: "chevron.right").frame(width: 26, height: 28) }
                .disabled(visible.upperBound == book.ranges.count)
                .help("Next page (→ or Space)")
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(ink.opacity(0.7))
    }

    private var typePanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Typeface", selection: $face) {
                ForEach(BookFace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            HStack {
                Text("Size")
                Spacer()
                Stepper("\(size) pt", value: $size, in: 16...32, step: 2)
            }
            Picker("Spacing", selection: $spacing) {
                Text("Close").tag(0); Text("Open").tag(1); Text("Airy").tag(2)
            }
            .pickerStyle(.segmented)
            Picker("Margins", selection: $margins) {
                Text("Slim").tag(0); Text("Book").tag(1); Text("Wide").tag(2)
            }
            .pickerStyle(.segmented)
            Divider()
            HStack(spacing: 14) {
                ForEach(BookPaper.allCases, id: \.self) { choice in
                    Button {
                        paper = choice
                        settings = false
                    } label: {
                        Text(choice.rawValue)
                            .foregroundStyle(Color(nsColor: choice.ink))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Color(nsColor: choice.background), in: RoundedRectangle(cornerRadius: 7))
                            .overlay {
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(choice == paper ? Color.accentColor : Color.secondary.opacity(0.3),
                                            lineWidth: choice == paper ? 2 : 1)
                            }
                    }
                    .accessibilityIdentifier("reader-paper-\(choice.rawValue)")
                }
            }
        }
        .padding(20)
        .frame(width: 330)
        .foregroundStyle(.primary)
    }
}
