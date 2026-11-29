import SwiftUI
import TDLibKit
import UIKit

/// Стрелка «назад» 13×22 — тот же SVG-путь, что в Display/NavigationBar.swift.
struct BackArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 3.60751322, y: 11.5))
        p.addLine(to: CGPoint(x: 11.5468531, y: 3.56066017))
        p.addCurve(to: CGPoint(x: 11.5468531, y: 1.43933983), control1: CGPoint(x: 12.1326395, y: 2.97487373), control2: CGPoint(x: 12.1326395, y: 2.02512627))
        p.addCurve(to: CGPoint(x: 9.42553271, y: 1.43933983), control1: CGPoint(x: 10.9610666, y: 0.853553391), control2: CGPoint(x: 10.0113191, y: 0.853553391))
        p.addLine(to: CGPoint(x: 0.449102936, y: 10.4157696))
        p.addCurve(to: CGPoint(x: 0.449102936, y: 12.5842304), control1: CGPoint(x: -0.149700979, y: 11.0145735), control2: CGPoint(x: -0.149700979, y: 11.9854265))
        p.addLine(to: CGPoint(x: 9.42553271, y: 21.5606602))
        p.addCurve(to: CGPoint(x: 11.5468531, y: 21.5606602), control1: CGPoint(x: 10.0113191, y: 22.1464466), control2: CGPoint(x: 10.9610666, y: 22.1464466))
        p.addCurve(to: CGPoint(x: 11.5468531, y: 19.4393398), control1: CGPoint(x: 12.1326395, y: 20.9748737), control2: CGPoint(x: 12.1326395, y: 20.0251263))
        p.closeSubpath()
        return p.applying(.init(scaleX: rect.width / 13, y: rect.height / 22))
    }
}

/// Навбар высотой 44: заголовок Semibold 17 по центру, кнопки 17 по краям, волосяная линия снизу.
struct TGNavigationBar<Leading: View, Trailing: View, Bottom: View>: View {
    var title: String
    var subtitle: String?
    var titleBadge: User? = nil
    var isLoading = false
    var showsSeparator = true
    /// «в сети» и «печатает» — акцентом, как accentTextColor в ChatTitleView.
    var subtitleActive = false
    var onTitleTap: (() -> Void)? = nil
    /// false — навбар прозрачный (шапка профиля/настроек ещё не уехала под него).
    var showsBackground = true
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var bottom: Bottom

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        if isLoading { ProgressView().controlSize(.small).padding(.trailing, 2) }
                        Text(title)
                            .font(.system(size: 17, weight: .semibold).monospacedDigit())
                            .foregroundStyle(TG.primaryText)
                        if titleBadge != nil { PeerBadge(user: titleBadge) }
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.tg(13))
                            .foregroundStyle(subtitleActive ? TG.accent : TG.secondaryText)
                    }
                }
                .lineLimit(1)
                .contentShape(Rectangle())
                .onTapGesture { onTitleTap?() }
                .padding(.horizontal, 90)

                HStack(spacing: 0) {
                    leading
                    Spacer(minLength: 0)
                    trailing
                }
            }
            .frame(height: 44)
            bottom
        }
        .frame(maxWidth: .infinity)
        .background(BarBackground().opacity(showsBackground ? 1 : 0).ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            if showsSeparator { Hairline(color: TG.navSeparator) }
        }
    }
}

extension TGNavigationBar where Bottom == EmptyView {
    init(title: String, subtitle: String? = nil, titleBadge: User? = nil, isLoading: Bool = false, showsSeparator: Bool = true,
         subtitleActive: Bool = false, onTitleTap: (() -> Void)? = nil, showsBackground: Bool = true,
         @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, titleBadge: titleBadge, isLoading: isLoading, showsSeparator: showsSeparator,
                  subtitleActive: subtitleActive, onTitleTap: onTitleTap, showsBackground: showsBackground,
                  leading: leading, trailing: trailing, bottom: { EmptyView() })
    }
}

/// Текстовая кнопка навбара: Regular 17 (или Bold), отступ 16 от края.
struct NavTextButton: View {
    let title: String
    var bold = false
    var isLoading = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                } else {
                    Text(title)
                        .font(bold ? .system(size: 17, weight: .bold) : .system(size: 17))
                        .foregroundStyle(isEnabled ? TG.accent : TG.disabledButton)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Кнопка-иконка навбара (ассет из Telegram, тонируется акцентом).
struct NavIconButton: View {
    let asset: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(asset)
                .renderingMode(.template)
                .foregroundStyle(TG.accent)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// «‹ Назад»: стрелка на x=8, текст с x=27, как в NavigationBar.
struct NavBackButton: View {
    var title: String = "Назад"
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button { navigator.pop() } label: {
            HStack(spacing: 6) {
                BackArrowShape()
                    .fill(TG.accent)
                    .frame(width: 13, height: 22)
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(TG.accent)
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
