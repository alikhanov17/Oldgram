import SwiftUI

enum MainTab: Hashable, CaseIterable {
    case contacts, chats, settings

    var title: String {
        switch self {
        case .contacts: "Контакты"
        case .chats: "Чаты"
        case .settings: "Настройки"
        }
    }

    var asset: String {
        switch self {
        case .contacts: "TabContacts"
        case .chats: "TabChats"
        case .settings: "TabSettings"
        }
    }
}

/// Таббар из TabBarUI: 49pt + нижний safe area, элементы 45pt с отступом 3 сверху,
/// подпись Medium 10 у нижнего края элемента, равные слоты по ширине.
struct TGTabBar: View {
    @Binding var selection: MainTab
    var badges: [MainTab: Int] = [:]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                item(tab)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 49)
        .background(BarBackground().ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Hairline(color: TG.tabSeparator) }
    }

    private func item(_ tab: MainTab) -> some View {
        let selected = tab == selection
        return Button {
            selection = tab
        } label: {
            ZStack(alignment: .top) {
                Image(tab.asset)
                    .renderingMode(.template)
                    .foregroundStyle(selected ? TG.tabSelected : TG.tabIcon)
                    .overlay(alignment: .topTrailing) {
                        if let count = badges[tab], count > 0 {
                            TabBadge(count: count).offset(x: 12, y: -2)
                        }
                    }
                Text(tab.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? TG.tabSelected : TG.tabIcon)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 1)
            }
            .frame(height: 45)
            .padding(.top, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Красный бейдж таббара: Regular 13, высота 18.
struct TabBadge: View {
    let count: Int
    var body: some View {
        Text(count > 999 ? "\(count / 1000)K" : "\(count)")
            .font(.system(size: 13).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(TG.badgeRed))
            .fixedSize()
    }
}
