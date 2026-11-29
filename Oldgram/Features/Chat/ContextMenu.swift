import Lottie
import UIKit

/// Меню сообщения как ContextController из Telegram 12.0:
/// фон размыт и затемнён (0x000a26 α0.2), пузырь остаётся на месте поверх, сверху — реакции, снизу — действия.
final class MessageContextMenu: UIViewController {
    struct Action {
        let title: String
        let icon: String
        var destructive = false
        /// Толстый разделитель 8pt перед пунктом (как перед «Выбрать»).
        var sectionBreak = false
        let handler: () -> Void
    }

    /// Строка-сведение над действиями: «прочитано сегодня в 13:05», «изменено вчера в 21:10».
    struct Info {
        let icon: String
        let text: String
    }

    struct Reaction: Equatable {
        let emoji: String?
        let customEmojiId: Int64?
        let isChosen: Bool
    }

    private let snapshot: UIView
    private let sourceFrame: CGRect
    private let alignRight: Bool
    private let actions: [Action]
    private let infos: [Info]
    private let initialScale: CGFloat
    private let reactions: [Reaction]
    private let onReaction: (Reaction) -> Void

    private let blur = UIVisualEffectView(effect: nil)
    private let dim = UIView()
    private let menu = UIView()
    private let menuBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialLight))
    private let reactionBar = UIView()
    private let reactionBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialLight))
    private var contentOffset: CGFloat = 0
    var onDismiss: (() -> Void)?

    private static let rowHeight: CGFloat = 44
    private static let sectionGap: CGFloat = 8
    private static let menuWidth: CGFloat = 230
    /// ReactionContextNode: элемент 36, промежуток 8, поля 6.
    private static let reactionSize: CGFloat = 36
    private static let reactionSpacing: CGFloat = 8
    private static let reactionInset: CGFloat = 6
    private static let reactionBarHeight: CGFloat = 52

    private var menuHeight: CGFloat {
        CGFloat(actions.count + infos.count) * Self.rowHeight + CGFloat(actions.filter(\.sectionBreak).count + (infos.isEmpty ? 0 : 1)) * Self.sectionGap
    }

    init(snapshot: UIView, sourceFrame: CGRect, alignRight: Bool, initialScale: CGFloat = 1, infos: [Info] = [], actions: [Action], reactions: [Reaction], onReaction: @escaping (Reaction) -> Void) {
        self.snapshot = snapshot
        self.sourceFrame = sourceFrame
        self.alignRight = alignRight
        self.initialScale = initialScale
        self.infos = infos
        self.actions = actions
        self.reactions = reactions
        self.onReaction = onReaction
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)
        dim.frame = view.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.6) : TG.rgb(0x000a26, 0.2) }
        dim.alpha = 0
        view.addSubview(dim)
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(close)))

        snapshot.frame = sourceFrame
        // Пузырь приходит сжатым после долгого нажатия и в меню распрямляется.
        snapshot.transform = CGAffineTransform(scaleX: initialScale, y: initialScale)
        view.addSubview(snapshot)

        buildReactions()
        buildMenu()
    }

    private var menuColor: UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x252525, 0.78) : TG.rgb(0xf9f9f9, 0.78) }
    }

    private func buildMenu() {
        menu.layer.cornerRadius = 14
        menu.layer.cornerCurve = .continuous
        menu.clipsToBounds = true
        menuBlur.effect = UIBlurEffect(style: traitCollection.userInterfaceStyle == .dark ? .systemThinMaterialDark : .systemThinMaterialLight)
        menuBlur.frame = CGRect(x: 0, y: 0, width: Self.menuWidth, height: menuHeight)
        menu.addSubview(menuBlur)
        var y: CGFloat = 0
        // ChatReadReportContextItem: текст Regular 13 (0.8 от 17), иконка справа.
        for info in infos {
            let tint = UIView(frame: CGRect(x: 0, y: y, width: Self.menuWidth, height: Self.rowHeight))
            tint.backgroundColor = menuColor
            menu.addSubview(tint)
            let row = MenuRow(action: Action(title: info.text, icon: info.icon) {}, font: .systemFont(ofSize: 13))
            row.isEnabled = false
            row.frame = tint.frame
            menu.addSubview(row)
            y += Self.rowHeight
        }
        if !infos.isEmpty {
            let gap = UIView(frame: CGRect(x: 0, y: y, width: Self.menuWidth, height: Self.sectionGap))
            gap.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.2) : TG.rgb(0x8a8a8a, 0.2) }
            menu.addSubview(gap)
            y += Self.sectionGap
        }
        for (i, a) in actions.enumerated() {
            if a.sectionBreak {
                let gap = UIView(frame: CGRect(x: 0, y: y, width: Self.menuWidth, height: Self.sectionGap))
                gap.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.2) : TG.rgb(0x8a8a8a, 0.2) }
                menu.addSubview(gap)
                y += Self.sectionGap
            }
            let tint = UIView(frame: CGRect(x: 0, y: y, width: Self.menuWidth, height: Self.rowHeight))
            tint.backgroundColor = menuColor
            menu.addSubview(tint)
            let row = MenuRow(action: a) { [weak self] in
                self?.dismissMenu { a.handler() }
            }
            row.frame = tint.frame
            menu.addSubview(row)
            let next = i + 1 < actions.count ? actions[i + 1] : nil
            if let next, !next.sectionBreak {
                let sep = UIView(frame: CGRect(x: 0, y: y + Self.rowHeight - TG.pixel, width: Self.menuWidth, height: TG.pixel))
                sep.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.15) : TG.rgb(0x3c3c43, 0.2) }
                menu.addSubview(sep)
            }
            y += Self.rowHeight
        }
        view.addSubview(menu)
    }

    /// Капсула реакций с кнопкой «ещё» и двумя «пузырьками» (16 и 8) к сообщению.
    private let bigDot = UIView()
    private let smallDot = UIView()

    private func buildReactions() {
        guard !reactions.isEmpty else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        let effect = UIBlurEffect(style: dark ? .systemThinMaterialDark : .systemThinMaterialLight)
        reactionBar.layer.cornerRadius = Self.reactionBarHeight / 2
        reactionBar.clipsToBounds = true
        reactionBlur.effect = effect
        reactionBar.addSubview(reactionBlur)
        let tint = UIView()
        tint.backgroundColor = menuColor
        reactionBar.addSubview(tint)

        let maxWidth = UIScreen.main.bounds.width - 16
        let fit = Int((maxWidth - Self.reactionInset * 2 + Self.reactionSpacing) / (Self.reactionSize + Self.reactionSpacing)) - 1
        let shown = Array(reactions.prefix(max(1, min(7, fit))))
        let count = CGFloat(shown.count + 1)
        let width = Self.reactionInset * 2 + count * Self.reactionSize + (count - 1) * Self.reactionSpacing
        reactionBar.frame.size = CGSize(width: width, height: Self.reactionBarHeight)
        reactionBlur.frame = reactionBar.bounds
        tint.frame = reactionBar.bounds
        for (i, r) in shown.enumerated() {
            let b = ReactionItemButton(reaction: r, delay: 0.1 + Double(i) * 0.04)
            b.frame = CGRect(x: Self.reactionInset + CGFloat(i) * (Self.reactionSize + Self.reactionSpacing),
                             y: (Self.reactionBarHeight - Self.reactionSize) / 2, width: Self.reactionSize, height: Self.reactionSize)
            if r.isChosen {
                b.backgroundColor = UIColor(white: dark ? 1 : 0, alpha: 0.1)
                b.layer.cornerRadius = Self.reactionSize / 2
            }
            b.addAction(UIAction { [weak self, weak b] _ in
                b?.playSelect()
                self?.dismissMenu { self?.onReaction(r) }
            }, for: .touchUpInside)
            reactionBar.addSubview(b)
        }
        // Кнопка «показать все» — круг 30 со стрелкой вниз.
        let expand = UIButton(type: .system)
        expand.frame = CGRect(x: width - Self.reactionInset - Self.reactionSize + 3, y: (Self.reactionBarHeight - 30) / 2, width: 30, height: 30)
        expand.layer.cornerRadius = 15
        expand.backgroundColor = UIColor(white: dark ? 1 : 0, alpha: dark ? 0.12 : 0.06)
        expand.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)), for: .normal)
        expand.tintColor = dark ? .white : TG.rgb(0x8e8e93)
        reactionBar.addSubview(expand)
        view.addSubview(reactionBar)

        for (dot, size) in [(bigDot, CGFloat(16)), (smallDot, CGFloat(8))] {
            dot.frame.size = CGSize(width: size, height: size)
            dot.layer.cornerRadius = size / 2
            dot.clipsToBounds = true
            let blur = UIVisualEffectView(effect: effect)
            blur.frame = dot.bounds
            dot.addSubview(blur)
            let t = UIView(frame: dot.bounds)
            t.backgroundColor = menuColor
            dot.addSubview(t)
            view.addSubview(dot)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutContent(offset: contentOffset)
    }

    /// Если меню не помещается под пузырём — поднимаем всё вместе.
    private func layoutContent(offset: CGFloat) {
        let safe = view.safeAreaInsets
        let menuHeight = self.menuHeight
        let x = alignRight ? min(view.bounds.width - 8 - Self.menuWidth, sourceFrame.maxX - Self.menuWidth) : max(8, sourceFrame.minX)
        menu.frame = CGRect(x: x, y: snapshot.frame.maxY + 8, width: Self.menuWidth, height: menuHeight)
        let rw = reactionBar.bounds.width
        let rx = alignRight ? min(view.bounds.width - 8 - rw, max(8, sourceFrame.maxX - rw)) : max(8, min(sourceFrame.minX, view.bounds.width - 8 - rw))
        reactionBar.frame.origin = CGPoint(x: rx, y: snapshot.frame.minY - 14 - Self.reactionBarHeight)
        // «Пузырьки» под капсулой, ближе к сообщению.
        let dotX = alignRight ? min(reactionBar.frame.maxX - 40, snapshot.frame.maxX - 30) : max(reactionBar.frame.minX + 40, snapshot.frame.minX + 30)
        bigDot.center = CGPoint(x: dotX, y: reactionBar.frame.maxY + 1)
        smallDot.center = CGPoint(x: dotX + (alignRight ? 9 : -9), y: reactionBar.frame.maxY + 12)
        bigDot.alpha = reactionBar.alpha
        smallDot.alpha = reactionBar.alpha
        _ = safe
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let safe = view.safeAreaInsets
        let menuHeight = self.menuHeight
        let reactionsHeight = reactions.isEmpty ? 0 : Self.reactionBarHeight + 14
        var target = sourceFrame
        let bottomLimit = view.bounds.height - safe.bottom - 8
        if target.maxY + 8 + menuHeight > bottomLimit { target.origin.y -= target.maxY + 8 + menuHeight - bottomLimit }
        let topLimit = safe.top + 8 + reactionsHeight
        if target.minY < topLimit { target.origin.y = topLimit }

        menu.alpha = 0
        reactionBar.alpha = 0
        bigDot.alpha = 0
        smallDot.alpha = 0
        menu.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        reactionBar.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0) {
            self.blur.effect = UIBlurEffect(style: self.traitCollection.userInterfaceStyle == .dark ? .dark : .light)
            self.dim.alpha = 1
            self.snapshot.transform = .identity
            self.snapshot.frame = target
            self.layoutContent(offset: 0)
            self.menu.alpha = 1
            self.reactionBar.alpha = 1
            self.bigDot.alpha = 1
            self.smallDot.alpha = 1
            self.menu.transform = .identity
            self.reactionBar.transform = .identity
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @objc private func close() { dismissMenu(nil) }

    private func dismissMenu(_ then: (() -> Void)?) {
        UIView.animate(withDuration: 0.2, animations: {
            self.blur.effect = nil
            self.dim.alpha = 0
            self.snapshot.frame = self.sourceFrame
            self.menu.alpha = 0
            self.reactionBar.alpha = 0
            self.bigDot.alpha = 0
            self.smallDot.alpha = 0
            self.menu.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        }, completion: { _ in
            self.onDismiss?()
            self.dismiss(animated: false) { then?() }
        })
    }
}

/// Строка меню: текст Regular 17 слева (отступ 16), иконка справа в колонке 32 (отступ 12), подсветка при нажатии.
private final class MenuRow: UIControl {
    private let label = UILabel()
    private let icon = UIImageView()
    private let handler: () -> Void

    init(action: MessageContextMenu.Action, font: UIFont = .systemFont(ofSize: 17), handler: @escaping () -> Void = {}) {
        self.handler = handler
        super.init(frame: .zero)
        let color: UIColor = action.destructive ? TG.rgb(0xff3b30) : UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
        label.text = action.title
        label.font = font
        label.textColor = color
        icon.image = UIImage(named: action.icon)
        icon.tintColor = color
        icon.contentMode = .center
        addSubview(label)
        addSubview(icon)
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? TG.rgb(0x3c3c43, 0.2) : .clear }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: 16, y: 0, width: bounds.width - 16 - 32 - 12 - 8, height: bounds.height)
        icon.frame = CGRect(x: bounds.width - 32 - 12, y: 0, width: 32, height: bounds.height)
    }

    @objc private func tap() { handler() }
}

/// Реакция в капсуле меню (ReactionNode): appearAnimation проигрывается один раз при открытии
/// и замирает на последнем кадре; по нажатию — selectAnimation. Пока анимация не скачана — обычный эмодзи.
private final class ReactionItemButton: UIControl {
    private let reaction: MessageContextMenu.Reaction
    private let delay: Double
    private let label = UILabel()
    private let image = UIImageView()
    private var lottie: LottieAnimationView?
    private var observer: NSObjectProtocol?

    init(reaction: MessageContextMenu.Reaction, delay: Double) {
        self.reaction = reaction
        self.delay = delay
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: 28)
        label.textAlignment = .center
        image.contentMode = .scaleAspectFit
        [label, image].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
        if let id = reaction.customEmojiId {
            image.image = CustomEmojiCache.image(id)
        } else {
            label.text = reaction.emoji
            attachAnimation()
            if lottie == nil {
                observer = NotificationCenter.default.addObserver(forName: .reactionAssetsUpdated, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.attachAnimation() }
                }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func attachAnimation() {
        guard lottie == nil, let e = reaction.emoji, let a = ReactionAssets.shared.animation(e, .appear) else { return }
        let v = LottieAnimationView(animation: a)
        v.isUserInteractionEnabled = false
        v.contentMode = .scaleAspectFit
        v.loopMode = .playOnce
        v.currentProgress = 0
        addSubview(v)
        lottie = v
        label.isHidden = true
        setNeedsLayout()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak v] in v?.play() }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func playSelect() {
        guard let e = reaction.emoji, let a = ReactionAssets.shared.animation(e, .select), let v = lottie else { return }
        v.animation = a
        v.play()
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 1.25, y: 1.25) : .identity
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        image.frame = bounds.insetBy(dx: 3, dy: 3)
        lottie?.frame = bounds
    }
}
