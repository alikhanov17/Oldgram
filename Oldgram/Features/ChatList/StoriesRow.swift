import SwiftUI

struct StoryItem: Identifiable {
    let id: Int64
    let title: String
    let avatarTitle: String
    let colorIndex: Int
    let path: String?
    let ring: StoryRing
    let isMine: Bool
}

/// StoryPeerListComponent в развёрнутом виде: ячейки 60×77, отступ сверху 4, по краям sideInset − 4 = 12.
/// Если все влезают — расставляются равномерно (зазор не больше 100), иначе прокрутка с шагом 14.
struct StoriesRow: View {
    let items: [StoryItem]

    private let itemWidth: CGFloat = 60
    private let inset: CGFloat = 12

    var body: some View {
        GeometryReader { g in
            let n = CGFloat(items.count)
            let content = inset * 2 + itemWidth * n + 14 * max(0, n - 1)
            Group {
                if content < g.size.width {
                    let usable = g.size.width - inset * 2
                    let spacing = n <= 1 ? 0 : min(100, floor((usable - itemWidth * n) / (n + 1)))
                    HStack(spacing: spacing) { cells }
                        .frame(width: g.size.width)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) { cells }
                            .padding(.horizontal, inset)
                    }
                }
            }
            .padding(.top, 4)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var cells: some View {
        ForEach(items) { item in
            StoryCell(item: item)
        }
    }
}

/// StoryPeerListItemComponent: аватар 52 на y=4, кольцо радиусом 30.66 (2.33 у новых, 1.33 у просмотренных),
/// подпись Regular 11 в 2pt под кольцом; у своей ячейки — синий «+» в вырезе справа снизу.
struct StoryCell: View {
    let item: StoryItem

    private let avatar: CGFloat = 52
    private let ringRadius: CGFloat = 30.66

    var body: some View {
        let center: CGFloat = 4 + avatar / 2
        ZStack(alignment: .top) {
            AvatarView(title: item.avatarTitle, colorIndex: item.colorIndex, path: item.path, diameter: avatar)
                .mask {
                    if item.isMine && item.ring == .none {
                        // Вырез под «+»: круг 18 + 2px у правого нижнего края.
                        Rectangle()
                            .overlay(alignment: .bottomTrailing) {
                                Circle()
                                    .frame(width: 18 + 2 * TG.pixel, height: 18 + 2 * TG.pixel)
                                    .offset(x: TG.pixel, y: TG.pixel - 1)
                                    .blendMode(.destinationOut)
                            }
                            .compositingGroup()
                    } else {
                        Rectangle()
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if item.isMine && item.ring == .none {
                        Circle()
                            .fill(TG.accent)
                            .frame(width: 16, height: 16)
                            .overlay {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .offset(x: 0, y: -1)
                    }
                }
                .padding(.top, 4)

            ring
                .frame(width: ringRadius * 2, height: ringRadius * 2)
                .offset(y: center - ringRadius)

            Text(item.title)
                .font(.system(size: 11))
                .foregroundStyle(item.ring == .unseen || item.isMine ? TG.primaryText : TG.primaryText.opacity(0.5))
                .lineLimit(1)
                .frame(width: 76)
                .offset(y: center + ringRadius + 2)
        }
        .frame(width: 60, height: 77, alignment: .top)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var ring: some View {
        switch item.ring {
        case .unseen:
            Circle().strokeBorder(LinearGradient(colors: TG.storyUnseen, startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 2.33)
        case .seen:
            Circle().strokeBorder(TG.storySeen, lineWidth: 1.33)
        case .none:
            Color.clear
        }
    }
}

/// Свёрнутые истории рядом с заголовком: до трёх аватарок 24pt, шаг 14, с обводкой цвета панели.
struct CollapsedStories: View {
    let chatIds: [Int64]
    let store: ChatStore

    var body: some View {
        HStack(spacing: 14 - 24) {
            ForEach(Array(chatIds.enumerated()), id: \.element) { index, id in
                if let chat = store.chats[id] {
                    AvatarView(title: chat.title, colorIndex: chat.accentColorId, path: store.path(for: chat.photo), diameter: 24)
                        .padding(1.5)
                        .background(Circle().fill(Color(uiColor: TG.barOpaque)))
                        .zIndex(Double(chatIds.count - index))
                }
            }
        }
    }
}

extension TG {
    /// Непрозрачный цвет панели: для вырезов и обводок поверх размытия.
    static let barOpaque = UIColor { $0.userInterfaceStyle == .dark ? rgb(0x1a1a1a) : rgb(0xf3f3f3) }
}
