import SwiftUI
import TDLibKit

/// «Настройки» = PeerInfoScreen(isSettings) из release-12.0.
/// Шапка: аватар 100 на statusBar+22, имя Medium 28 на 9 ниже, телефон и @username Regular 17 на 1 ниже.
/// Секции — карточки с отступом 16 от краёв экрана и скруглением 11, между секциями 24.
/// Строка: высота 44, иконка 29 на x=16 от края карточки, текст Regular 17 на x=61, стрелка в 7 от правого края, разделитель с x=60.
struct SettingsScreen: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(Navigator.self) private var navigator
    @State private var formattedPhone: String?
    @State private var sessions: Int?
    @State private var headerOffset: CGFloat = 0
    @State private var confirmLogout = false

    /// Сколько шапка уже уехала под навбар — после этого показываем фон и имя в навбаре.
    private var collapsed: Bool { headerOffset < -150 }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 0) {
                    header
                        .background(GeometryReader { g in
                            Color.clear.preference(key: OffsetKey.self, value: g.frame(in: .named("settings")).minY)
                        })
                    sections
                }
            }
            .coordinateSpace(name: "settings")
            .onPreferenceChange(OffsetKey.self) { headerOffset = $0 }
            .background(TG.blocksBackground)

            TGNavigationBar(title: collapsed ? name : "", showsSeparator: collapsed, showsBackground: collapsed, leading: {
                NavIconButton(asset: "QrIcon") {}
            }, trailing: {
                NavTextButton(title: "Изм.") {}
            })
            .animation(.easeInOut(duration: 0.2), value: collapsed)
        }
        .task(id: telegram.me?.phoneNumber) {
            if let phone = telegram.me?.phoneNumber, let info = await telegram.phoneInfo(phone) {
                formattedPhone = "+\(info.countryCallingCode) \(info.formattedPhoneNumber)"
            }
            sessions = await telegram.activeSessionsCount()
        }
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Выйти", role: .destructive) { Task { await telegram.logOut() } }
        }
    }

    private var name: String {
        guard let me = telegram.me else { return "" }
        return [me.firstName, me.lastName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var subtitle: String {
        guard let me = telegram.me else { return "" }
        var parts = [formattedPhone ?? "+" + me.phoneNumber]
        if let username = me.usernames?.activeUsernames.first { parts.append("@" + username) }
        return parts.joined(separator: " • ")
    }

    private var hasUsername: Bool { telegram.me?.usernames?.activeUsernames.isEmpty == false }

    // MARK: Шапка

    private var header: some View {
        VStack(spacing: 0) {
            if let me = telegram.me {
                AvatarView(
                    title: name,
                    colorIndex: me.accentColorId,
                    path: telegram.chats.path(for: me.profilePhoto?.big) ?? telegram.chats.path(for: me.profilePhoto?.small),
                    diameter: 100
                )
            } else {
                Circle().fill(TG.placeholderText).frame(width: 100, height: 100)
            }
            HStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(TG.primaryText)
                    .lineLimit(1)
                PeerBadge(user: telegram.me, size: 22)
            }
            .padding(.top, 9)
                .padding(.horizontal, 16)
            Text(subtitle)
                .font(.system(size: 17))
                .foregroundStyle(TG.secondaryText)
                .lineLimit(1)
                .padding(.top, 1)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 22)
        .padding(.bottom, 30)
    }

    // MARK: Секции

    private var sections: some View {
        VStack(spacing: 24) {
            SettingsSection {
                SettingsActionRow(icon: "SetAvatar", title: telegram.me?.profilePhoto == nil ? "Выбрать фотографию" : "Изменить фотографию") {}
                if !hasUsername {
                    SettingsActionRow(icon: "SetUsername", title: "Задать имя пользователя", isLast: true) {}
                }
            }

            SettingsSection {
                SettingsRow(icon: .asset("MenuProfile"), title: "Мой профиль", isLast: true) {}
            }

            if !telegram.settingsBots.isEmpty {
                SettingsSection {
                    ForEach(Array(telegram.settingsBots.enumerated()), id: \.element.botUserId) { index, bot in
                        SettingsRow(icon: .file(telegram.chats.path(for: bot.iosSideMenuIcon)), title: bot.name,
                                    isLast: index == telegram.settingsBots.count - 1) {
                            if telegram.chats.chats[bot.botUserId] != nil { navigator.push(.chat(bot.botUserId)) }
                        }
                    }
                }
            }

            SettingsSection {
                SettingsRow(icon: .asset("MenuSavedMessages"), title: "Избранное") {
                    if let id = telegram.me?.id { navigator.push(.chat(id)) }
                }
                SettingsRow(icon: .asset("MenuRecentCalls"), title: "Недавние звонки") {}
                SettingsRow(icon: .asset("MenuSessions"), title: "Устройства", value: sessions.map(String.init)) {}
                SettingsRow(icon: .asset("MenuChatListFilters"), title: "Папки с чатами", isLast: true) {}
            }

            SettingsSection {
                SettingsRow(icon: .asset("MenuNotifications"), title: "Уведомления и звуки") {}
                SettingsRow(icon: .asset("MenuSecurity"), title: "Конфиденциальность") {}
                SettingsRow(icon: .asset("MenuDataAndStorage"), title: "Данные и память") {}
                SettingsRow(icon: .asset("MenuAppearance"), title: "Оформление") {}
                SettingsRow(icon: .asset("MenuPowerSaving"), title: "Энергосбережение", value: "Выкл.") {}
                SettingsRow(icon: .asset("MenuLanguage"), title: "Язык", value: "Русский", isLast: true) {}
            }

            SettingsSection {
                SettingsRow(icon: .gradient("PremiumStar", [0x6b93ff, 0x8d77ff, 0xb56eec]), title: "Telegram Premium") {}
                SettingsRow(icon: .gradient("PremiumStar", [0xfec80f, 0xdd6f12]), title: "Мои звёзды") {}
                SettingsRow(icon: .gradient("MenuBusiness", [0xA95CE3, 0xF16B80]), title: "Telegram Business") {}
                SettingsRow(icon: .asset("MenuGift"), title: "Отправить подарок", isLast: true) {}
            }

            SettingsSection {
                SettingsRow(icon: .asset("MenuSupport"), title: "Задать вопрос") {}
                SettingsRow(icon: .asset("MenuFaq"), title: "Вопросы о Telegram") {}
                SettingsRow(icon: .asset("MenuTips"), title: "Возможности Telegram", isLast: true) {}
            }

            SettingsSection {
                SettingsActionRow(icon: nil, title: "Выйти", destructive: true, isLast: true) { confirmLogout = true }
            }
        }
        .padding(.bottom, 32)
    }
}

private struct OffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - Элементы списка

/// Секция-карточка: фон itemBlocksBackgroundColor, скругление 11, отступ 16 по бокам.
struct SettingsSection<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(TG.itemBlocks)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .padding(.horizontal, 16)
    }
}

enum SettingsIcon {
    /// Готовая цветная иконка 29×29 из Settings/Menu.
    case asset(String)
    /// Белый глиф на градиенте со скруглением 7 (renderIcon с backgroundColors).
    case gradient(String, [UInt32])
    /// Иконка бота (iOSSettingsStatic) из файла TDLib.
    case file(String?)
}

struct SettingsRow: View {
    let icon: SettingsIcon
    let title: String
    var value: String?
    var isLast = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                iconView
                    .frame(width: 29, height: 29)
                    .padding(.leading, 16)
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(TG.primaryText)
                    .lineLimit(1)
                    .padding(.leading, 16)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.system(size: 17))
                        .foregroundStyle(TG.secondaryText)
                        .lineLimit(1)
                        .padding(.trailing, 14)
                }
                Image("DisclosureArrow")
                    .renderingMode(.template)
                    .foregroundStyle(TG.disclosureArrow)
                    .padding(.trailing, 7)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ListRowButtonStyle())
        .overlay(alignment: .bottom) {
            if !isLast { Hairline().padding(.leading, 60) }
        }
    }

    @ViewBuilder private var iconView: some View {
        switch icon {
        case .asset(let name):
            Image(name).resizable().scaledToFit()
        case .file(let path):
            if let path, let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.clear
            }
        case .gradient(let name, let colors):
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: colors.map { Color(uiColor: TG.rgb($0)) }, startPoint: .bottomTrailing, endPoint: .topLeading))
                Image(name).renderingMode(.template).foregroundStyle(.white)
            }
        }
    }
}

/// PeerInfoScreenActionItem: синий текст с синей иконкой (или красный без иконки).
struct SettingsActionRow: View {
    let icon: String?
    let title: String
    var destructive = false
    var isLast = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                if let icon {
                    Image(icon)
                        .renderingMode(.template)
                        .foregroundStyle(TG.link)
                        .frame(width: 29, height: 29)
                        .padding(.leading, 16)
                        .padding(.trailing, 16)
                } else {
                    Color.clear.frame(width: 16)
                }
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(destructive ? TG.destructive : TG.link)
                Spacer()
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ListRowButtonStyle())
        .overlay(alignment: .bottom) {
            if !isLast { Hairline().padding(.leading, icon == nil ? 16 : 60) }
        }
    }
}

struct ListRowButtonStyle: SwiftUI.ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .background(configuration.isPressed ? TG.highlighted : Color.clear)
    }
}
