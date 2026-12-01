import SwiftUI
import UIKit

/// Hold a block for a moment, then drag it. A UIKit long press rather than SwiftUI's
/// `LongPressGesture.sequenced(before: DragGesture)`: the SwiftUI pair claims the touch the
/// moment it lands, so a finger that starts on a block can never scroll the grid, while a
/// `UILongPressGestureRecognizer` lets the scroll view's pan take a finger that moves and only
/// recognizes one that holds still, the way Calendar's hold-to-move works. It also reports a
/// touch the system takes away (a call banner, an edge swipe), which SwiftUI's `onEnded` never
/// does.
struct BlockMoveGesture: UIGestureRecognizerRepresentable {
    static let holdDuration: TimeInterval = 0.3
    /// How far the finger may wander during the hold before it counts as a scroll instead.
    static let allowableMovement: CGFloat = 12

    static let gridSpace = "timed-grid"

    let onLift: (CGPoint) -> Void
    let onMove: (CGPoint) -> Void
    let onDrop: (CGPoint) -> Void
    let onCancel: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.holdDuration
        recognizer.allowableMovement = Self.allowableMovement
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            onLift(context.converter.location(in: .named(Self.gridSpace)))
        case .changed:
            onMove(context.converter.location(in: .named(Self.gridSpace)))
        case .ended:
            onDrop(context.converter.location(in: .named(Self.gridSpace)))
        case .cancelled, .failed:
            onCancel()
        default:
            break
        }
    }
}
