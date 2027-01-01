import AppKit
import FloridaKit
import SwiftUI

final class ReaderWindow: NSWindow {
    private let session: ReadingSession
    private var swipe = ReaderSwipe()
    var onClose: (() -> Void)?

    init(item: LaterItem, article: LaterArticle) {
        session = ReadingSession(article: article)
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 900, height: 800)
        let size = CGSize(width: min(850, screen.width - 36), height: min(920, screen.height - 36))
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = article.title
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        minSize = NSSize(width: 540, height: 440)
        let host = NSHostingView(rootView: MacReader(session: session, item: item) { [weak self] in
            self?.performClose(nil)
        })
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: size)
        contentView = host
        center()
        setFrameAutosaveName("LaterReader")
    }

    override func close() {
        super.close()
        onClose?()
        onClose = nil
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            switch event.keyCode {
            case 53: performClose(nil)
            case 123, 126, 116: session.turn(-1)
            case 124, 125, 121: session.turn(1)
            case 49: session.turn(event.modifierFlags.contains(.shift) ? -1 : 1)
            default: super.sendEvent(event)
            }
        } else if event.type == .scrollWheel, !event.phase.isEmpty, event.momentumPhase.isEmpty {
            if event.phase.contains(.began) { swipe = ReaderSwipe() }
            if let direction = swipe.consume(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY) {
                session.turn(direction)
            }
        } else {
            super.sendEvent(event)
        }
    }
}

@MainActor @Observable
final class ReadingSession {
    let article: LaterArticle
    private let bookmark: ReaderBookmark
    private(set) var position: Int
    private(set) var book: ReaderBook?

    init(article: LaterArticle) {
        self.article = article
        bookmark = ReaderBookmark(id: article.itemId)
        position = bookmark.position ?? 0
    }

    func reflow(_ format: BookFormat) {
        let updated = ReaderBook(article: article, format: format)
        book = updated
        bookmark.save(position: position, pages: updated.pages, columns: format.spread.columns)
    }

    func turn(_ direction: Int) {
        guard let book, let next = book.pages.turn(from: position, by: direction, columns: book.format.spread.columns)
        else { return }
        position = next
        bookmark.save(position: next, pages: book.pages, columns: book.format.spread.columns)
    }
}
