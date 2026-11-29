import SwiftUI
import UIKit

enum Route: Hashable {
    case chat(Int64)
    case profile(Int64)
}

/// Переходы между экранами — из SwiftUI-страниц.
@MainActor
@Observable
final class Navigator {
    @ObservationIgnored weak var controller: TGNavigationController?
    @ObservationIgnored var makePage: ((Route) -> AnyView)?
    /// Окружение страниц (TelegramService и сам Navigator) — ставит TGNavigationStack.
    @ObservationIgnored var wrap: ((AnyView) -> AnyView)?

    func push(_ route: Route) {
        guard let controller, let page = makePage?(route) else { return }
        let view = wrap?(page) ?? page
        controller.pushViewController(TGHostingController(rootView: view), animated: true)
    }

    func pop() {
        controller?.popViewController(animated: true)
    }
}

final class TGHostingController: UIHostingController<AnyView> {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }
}

/// Стек экранов с переходом NavigationTransitionCoordinator из Telegram:
/// новый экран едет справа, старый — на 30% ширины влево, под ним затемнение до 0.15 и тень 16pt у края нового.
/// Анимация — пружина mass 3 / stiffness 1000 / damping 500 за 0.5 с; назад — свайпом с любого места экрана.
final class TGNavigationController: UINavigationController, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    private var interactor: TGInteractivePop?
    private let pan = UIPanGestureRecognizer()

    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        delegate = self
        interactivePopGestureRecognizer?.isEnabled = false
        pan.addTarget(self, action: #selector(handlePan(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === pan, viewControllers.count > 1, transitionCoordinator == nil else { return false }
        let v = pan.velocity(in: view)
        return v.x > 0 && abs(v.x) > abs(v.y) * 1.5
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        // Свайп назад важнее вертикальной прокрутки, но не мешает горизонтальным спискам, пока те могут листаться влево.
        false
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let width = max(1, view.bounds.width)
        let x = g.translation(in: view).x
        switch g.state {
        case .began:
            let interactor = TGInteractivePop()
            self.interactor = interactor
            popViewController(animated: true)
        case .changed:
            interactor?.update(max(0, min(1, x / width)))
        case .ended, .cancelled:
            let velocity = g.velocity(in: view).x
            let progress = x / width
            if g.state == .ended && (progress > 0.5 || velocity > 1000) && !(velocity < -200) {
                interactor?.finish(distance: width - x, velocity: velocity)
            } else {
                interactor?.cancel()
            }
            interactor = nil
        default:
            interactor?.cancel()
            interactor = nil
        }
    }

    func navigationController(_ nav: UINavigationController, animationControllerFor operation: UINavigationController.Operation,
                              from fromVC: UIViewController, to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        TGTransitionAnimator(isPush: operation == .push)
    }

    func navigationController(_ nav: UINavigationController,
                              interactionControllerFor animator: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interactor
    }
}

/// Раскладка перехода по «позиции» верхнего экрана: 0 — он на месте, 1 — уехал вправо.
private final class TGTransitionLayout {
    let top: UIView
    let bottom: UIView
    let dim = UIView()
    let shadow = TGEdgeShadowView()
    private let width: CGFloat

    init(context: UIViewControllerContextTransitioning, isPush: Bool) {
        let container = context.containerView
        let fromView = context.view(forKey: .from)!
        let toView = context.view(forKey: .to)!
        toView.frame = context.finalFrame(for: context.viewController(forKey: .to)!)
        top = isPush ? toView : fromView
        bottom = isPush ? fromView : toView
        width = container.bounds.width
        if isPush { container.addSubview(toView) } else { container.insertSubview(toView, belowSubview: fromView) }
        dim.backgroundColor = .black
        dim.frame = container.bounds
        dim.isUserInteractionEnabled = false
        container.insertSubview(dim, belowSubview: top)
        shadow.frame = CGRect(x: -16, y: 0, width: 16, height: container.bounds.height)
        container.insertSubview(shadow, belowSubview: top)
    }

    func apply(_ position: CGFloat) {
        top.transform = CGAffineTransform(translationX: (position * width).rounded(), y: 0)
        bottom.transform = CGAffineTransform(translationX: ((position - 1) * width * 0.3).rounded(), y: 0)
        shadow.transform = top.transform
        dim.alpha = (1 - position) * 0.15
        shadow.alpha = (1 - position) * 0.9
    }

    func cleanUp() {
        top.transform = .identity
        bottom.transform = .identity
        dim.removeFromSuperview()
        shadow.removeFromSuperview()
    }
}

/// Тень у левого края верхнего экрана: как shadowImage из NavigationTransitionCoordinator (blur 16, чёрный α0.5).
private final class TGEdgeShadowView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let g = layer as! CAGradientLayer
        g.startPoint = CGPoint(x: 0, y: 0.5)
        g.endPoint = CGPoint(x: 1, y: 0.5)
        g.colors = [UIColor(white: 0, alpha: 0).cgColor, UIColor(white: 0, alpha: 0.12).cgColor, UIColor(white: 0, alpha: 0.25).cgColor]
        g.locations = [0, 0.6, 1]
    }

    required init?(coder: NSCoder) { fatalError() }
}

private final class TGTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let isPush: Bool
    init(isPush: Bool) { self.isPush = isPush }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0.5 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let layout = TGTransitionLayout(context: context, isPush: isPush)
        layout.apply(isPush ? 1 : 0)
        let spring = UISpringTimingParameters(mass: 3, stiffness: 1000, damping: 500, initialVelocity: .zero)
        let animator = UIViewPropertyAnimator(duration: 0.5, timingParameters: spring)
        animator.addAnimations { layout.apply(self.isPush ? 0 : 1) }
        animator.addCompletion { _ in
            layout.cleanUp()
            context.completeTransition(!context.transitionWasCancelled)
        }
        animator.startAnimation()
    }
}

/// Свайп назад: экран идёт за пальцем; доводка — easeInOut за distance/velocity (0.05…0.2 с), отмена — 0.1 с.
private final class TGInteractivePop: NSObject, UIViewControllerInteractiveTransitioning {
    private var context: UIViewControllerContextTransitioning?
    private var layout: TGTransitionLayout?
    private var pending: CGFloat = 0

    func startInteractiveTransition(_ context: UIViewControllerContextTransitioning) {
        self.context = context
        let layout = TGTransitionLayout(context: context, isPush: false)
        self.layout = layout
        layout.apply(pending)
    }

    func update(_ progress: CGFloat) {
        pending = progress
        layout?.apply(progress)
        context?.updateInteractiveTransition(progress)
    }

    func finish(distance: CGFloat, velocity: CGFloat) {
        guard let layout, let context else { return }
        let duration = Double(max(0.05, min(0.2, abs(distance / max(1, velocity)))))
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            layout.apply(1)
        } completion: { _ in
            layout.cleanUp()
            context.finishInteractiveTransition()
            context.completeTransition(true)
        }
    }

    func cancel() {
        guard let layout, let context else { return }
        UIView.animate(withDuration: 0.1, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            layout.apply(0)
        } completion: { _ in
            layout.cleanUp()
            context.cancelInteractiveTransition()
            context.completeTransition(false)
        }
    }
}

/// Корень стека в SwiftUI.
struct TGNavigationStack<Root: View>: UIViewControllerRepresentable {
    let navigator: Navigator
    let telegram: TelegramService
    @ViewBuilder var root: Root

    func makeUIViewController(context: Context) -> TGNavigationController {
        let rootPage = TGHostingController(rootView: AnyView(root.environment(telegram).environment(navigator)))
        let nav = TGNavigationController(rootViewController: rootPage)
        navigator.controller = nav
        let telegram = telegram, navigator = navigator
        navigator.wrap = { AnyView($0.environment(telegram).environment(navigator)) }
        return nav
    }

    func updateUIViewController(_ nav: TGNavigationController, context: Context) {
        (nav.viewControllers.first as? TGHostingController)?.rootView = AnyView(root.environment(telegram).environment(navigator))
    }
}
