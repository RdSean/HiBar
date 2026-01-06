import SwiftUI

struct Theme {
    // MARK: - Spacing
    static let horizontalPadding: CGFloat = 30
    static let verticalPadding: CGFloat = 24
    static let sectionSpacing: CGFloat = 16
    static let itemSpacing: CGFloat = 12
    static let detailPadding: CGFloat = 24
    
    // MARK: - Colors
    static let backgroundColor = Color(NSColor.windowBackgroundColor)
    static let cardBackgroundColor = Color(NSColor.windowBackgroundColor).opacity(0.3)


    // static let backgroundColor = Color(NSColor.controlBackgroundColor)
    // static let cardBackgroundColor = Color(NSColor.windowBackgroundColor).opacity(0.3)
    static let secondaryTextColor = Color.secondary.opacity(0.8)
    
    // MARK: - Dimensions
    static let sidebarWidth: CGFloat = 200
    static let minWindowWidth: CGFloat = 750
    static let minWindowHeight: CGFloat = 550
    static let labelWidth: CGFloat = 100
    
    // MARK: - Components
    struct CardModifier: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(16)
                .background(Theme.cardBackgroundColor)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.1), lineWidth: 0.5)
                )
        }
    }
}

extension View {
    func settingsCardStyle() -> some View {
        self.modifier(Theme.CardModifier())
    }
    
    func settingsSectionTitle() -> some View {
        self.font(.system(size: 14, weight: .bold))
            .foregroundColor(.primary)
            .padding(.bottom, 4)
    }
    
    func settingsDescription() -> some View {
        self.font(.system(size: 12))
            .foregroundColor(Theme.secondaryTextColor)
            .lineSpacing(4)
    }
    
    func settingsLabel() -> some View {
        self.font(.system(size: 13))
            .frame(width: Theme.labelWidth, alignment: .trailing)
            .foregroundColor(.primary.opacity(0.9))
    }
}
