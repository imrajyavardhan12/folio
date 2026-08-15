import SwiftUI

extension Color {
    static var folioCanvas: Color { Color(nsColor: .windowBackgroundColor) }
    static var folioSidebar: Color { Color(nsColor: .controlBackgroundColor) }
    static var folioSecondaryText: Color { Color(nsColor: .secondaryLabelColor) }
}

struct FolioSectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .tracking(0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 6)
    }
}
