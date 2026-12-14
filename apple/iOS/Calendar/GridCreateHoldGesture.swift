import SwiftUI
import UIKit

struct GridCreateHoldGesture: UIGestureRecognizerRepresentable {
    let onHold: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = BlockMoveGesture.holdDuration
        recognizer.allowableMovement = BlockMoveGesture.allowableMovement
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        guard recognizer.state == .began else { return }
        onHold(context.converter.location(in: .named(BlockMoveGesture.gridSpace)))
    }
}
