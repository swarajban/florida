import FloridaKit
import SwiftUI

struct TaskCompletionCheck: View {
    let active: Bool
    let tint: Color
    @State private var shown = false

    var body: some View {
        ZStack {
            Circle()
                .fill(tint)
                .scaleEffect(shown ? 1 : 0.78)
                .opacity(shown ? 1 : 0)
            Path { path in
                path.move(to: CGPoint(x: 4.5, y: 7.8))
                path.addLine(to: CGPoint(x: 6.7, y: 10))
                path.addLine(to: CGPoint(x: 11.5, y: 5.4))
            }
            .trim(from: 0, to: shown ? 1 : 0)
            .stroke(.white, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
        .onChange(of: active, initial: true) { _, active in
            withAnimation(active ? .smooth(duration: TaskCompletionTiming.mark) : nil) {
                shown = active
            }
        }
    }
}

struct TaskCompletionTitle: View {
    @Environment(\.layoutDirection) private var layoutDirection
    let title: Text
    let active: Bool

    var body: some View {
        title
            .textRenderer(TaskCompletionStrike(progress: active ? 1 : 0, fromTrailing: layoutDirection == .rightToLeft))
            .animation(active ? .easeOut(duration: TaskCompletionTiming.mark) : nil, value: active)
    }
}

private struct TaskCompletionStrike: TextRenderer {
    nonisolated var progress: Double
    let fromTrailing: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            context.draw(line)
            guard progress > 0 else { continue }
            let rect = line.typographicBounds.rect
            let width = rect.width * min(progress, 1)
            let x = fromTrailing ? rect.maxX - width : rect.minX
            let stroke = CGRect(x: x, y: rect.midY + 0.5, width: width, height: 1)
            context.fill(Path(stroke), with: .foreground)
        }
    }
}
