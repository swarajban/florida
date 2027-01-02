import AppKit
import FloridaKit
import SwiftUI

final class ReaderWindow: NSWindow {
    private let session: ReadingSession
    var hasTurnedPage: Bool { session.hasTurnedPage }
    private var swipe = ReaderSwipe()
    override var canBecomeKey: Bool { true }

    init(item: LaterItem, article: LaterArticle, screen: NSScreen) {
        session = ReadingSession(article: article)
        super.init(contentRect: screen.frame, styleMask: .borderless,
                   backing: .buffered, defer: false)
        title = article.title
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        let host = NSHostingView(rootView: MacReader(session: session, item: item) { [weak self] in
            self?.close()
        })
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: screen.frame.size)
        contentView = host
    }

    func present() {
        let previous = NSApp.presentationOptions
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        defer { NSApp.presentationOptions = previous }
        NSApp.runModal(for: self)
        orderOut(nil)
    }

    override func close() {
        if NSApp.modalWindow === self { NSApp.stopModal() }
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            switch event.keyCode {
            case 53: close()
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
    private(set) var hasTurnedPage = false
    private(set) var book: ReaderBook?

    init(article: LaterArticle) {
        self.article = article
        bookmark = ReaderBookmark(article: article)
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
        bookmark.saveTurn(position: next, pages: book.pages, columns: book.format.spread.columns)
        hasTurnedPage = true
    }
}
