import SwiftUI
import UIKit

/// Цвета и метрики из Telegram-iOS release-12.0 (DefaultDay/DefaultDarkPresentationTheme) — последняя версия до Liquid Glass.
enum TG {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    /// Тёмная — defaultDarkColorPresentationTheme: Night с синим акцентом 0x3e88f7 (а не белым монохромом).
    static let accentUI = UIColor { $0.userInterfaceStyle == .dark ? rgb(0x3e88f7) : rgb(0x007aff) }
    static let accent = Color(uiColor: accentUI)
    static let link = accent

    // Навбар и таббар
    static let navSeparator = dyn(rgb(0xc8c7cc), rgb(0x545458, 0.55))
    static let tabSeparator = dyn(rgb(0xb2b2b2), rgb(0x545458, 0.55))
    static let tabIcon = dyn(rgb(0x959595), rgb(0x828282))
    static let tabSelected = dyn(rgb(0x007aff), rgb(0x3e88f7))
    static let badgeRed = dyn(rgb(0xff3b30), rgb(0xeb5545))
    static let disabledButton = dyn(rgb(0xd0d0d0), rgb(0x525252))

    // Списки
    static let blocksBackground = dyn(rgb(0xefeff4), rgb(0x000000))
    static let plainBackground = dyn(rgb(0xffffff), rgb(0x000000))
    static let itemBlocks = dyn(rgb(0xffffff), rgb(0x1c1c1d))
    static let primaryText = dyn(rgb(0x000000), rgb(0xffffff))
    static let secondaryText = dyn(rgb(0x8e8e93), rgb(0x98989e))
    static let placeholderText = dyn(rgb(0xc8c8ce), rgb(0x4d4d4d))
    static let separator = dyn(rgb(0xc8c7cc), rgb(0x545458, 0.55))
    static let highlighted = dyn(rgb(0xe5e5ea), rgb(0x313135))
    static let sectionHeader = dyn(rgb(0x6d6d72), rgb(0x8d8e93))
    static let disclosureArrow = dyn(rgb(0xbab9be), rgb(0xffffff, 0.28))
    static let destructive = dyn(rgb(0xff3b30), rgb(0xeb5545))

    // Список чатов
    static let pinnedBackground = dyn(rgb(0xf7f7f7), rgb(0x1c1c1d))
    static let chatHighlighted = dyn(rgb(0xe5e5ea), rgb(0x121212))
    static let dateText = dyn(rgb(0x8e8e93), rgb(0x8d8e93))
    static let messageText = dyn(rgb(0x8e8e93), rgb(0x8d8e93))
    static let draftText = Color(uiColor: rgb(0xdd4b39))
    /// Day Classic: зелёные галочки в списке (checkmarkColor = 0x21c004).
    static let checkmark = dyn(rgb(0x21c004), rgb(0x3e88f7))
    static let muteIcon = dyn(rgb(0xa7a7ad), rgb(0x8d8e93))
    static let unreadActive = dyn(rgb(0x007aff), rgb(0x3e88f7))
    static let unreadActiveText = dyn(rgb(0xffffff), rgb(0xffffff))
    static let unreadInactive = dyn(rgb(0xb6b6bb), rgb(0x666666))
    static let pinnedBadge = dyn(rgb(0xb6b6bb), rgb(0x767677))
    static let searchField = dyn(rgb(0xe9e9e9), rgb(0x272728))
    static let searchPlaceholder = dyn(rgb(0x8e8e93), rgb(0x8d8e93))
    static let onlineDot = Color(uiColor: rgb(0x4cc91f))
    static let storyUnseen = [Color(uiColor: rgb(0x34C76F)), Color(uiColor: rgb(0x3DA1FD))]
    static let storySeen = dyn(rgb(0xD8D8E1), rgb(0x48484A))

    /// AvatarNode.gradientColors: [нижний, верхний].
    static let avatarGradients: [(UInt32, UInt32)] = [
        (0xff516a, 0xff885e), (0xffa85c, 0xffcd6a), (0x665fff, 0x82b1ff), (0x54cb68, 0xa0de7e),
        (0x4acccd, 0x00fcfd), (0x2a9ef1, 0x72d5fd), (0xd669ed, 0xe0a2f3),
    ]

    static let pixel: CGFloat = 1 / UIScreen.main.scale
}

extension Font {
    static func tg(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}

/// Волосяная линия-разделитель.
struct Hairline: View {
    var color: Color = TG.separator
    var body: some View { Rectangle().fill(color).frame(height: TG.pixel) }
}
