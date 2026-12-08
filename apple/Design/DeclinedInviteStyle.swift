import SwiftUI

enum DeclinedInviteStyle {
    static let symbol = "xmark.circle"
    static let ink = FloridaStyle.ink.opacity(0.68)
    static let outline = FloridaStyle.ink.opacity(0.40)
    static let stroke = StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 3])
    static let fillOpacity = 0.035
}

extension View {
    func declinedInviteOutline(_ declined: Bool, radius: CGFloat) -> some View {
        overlay {
            if declined {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(DeclinedInviteStyle.outline, style: DeclinedInviteStyle.stroke)
                    .allowsHitTesting(false)
            }
        }
    }
}
