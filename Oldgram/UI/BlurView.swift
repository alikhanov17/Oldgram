import SwiftUI
import UIKit

/// NavigationBackgroundNode из Display: системный UIBlurEffect(.light), у которого оставлены только
/// фильтры gaussianBlur и colorSaturate (своя серая подложка эффекта спрятана), а сверху — цвет темы
/// с alpha 0.9. Поэтому под панелью видно размытый и более насыщенный контент, а не матовое стекло iOS.
final class TGBlurView: UIView {
    private let effectView = UIVisualEffectView(effect: UIBlurEffect(style: .light))
    private let colorView = UIView()

    var color: UIColor {
        didSet { colorView.backgroundColor = color }
    }

    init(color: UIColor) {
        self.color = color
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        addSubview(effectView)
        addSubview(colorView)
        colorView.backgroundColor = color
        stripEffect()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        effectView.frame = bounds
        colorView.frame = bounds
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        // При смене темы UIKit пересобирает фильтры эффекта — чистим их заново.
        stripEffect()
    }

    private func stripEffect() {
        for subview in effectView.subviews where subview.description.contains("VisualEffectSubview") {
            subview.isHidden = true
        }
        guard let backdrop = effectView.layer.sublayers?.first, let filters = backdrop.filters else { return }
        backdrop.backgroundColor = nil
        backdrop.isOpaque = false
        let allowed: Set<String> = ["gaussianBlur", "colorSaturate"]
        backdrop.filters = filters.filter { filter in
            guard let object = filter as? NSObject else { return true }
            return allowed.contains(String(describing: object))
        }
    }
}

extension TG {
    /// rootController.navigationBar.blurredBackgroundColor (и таббар, и панель ввода).
    static let barBlurColor = UIColor { $0.userInterfaceStyle == .dark ? rgb(0x1d1d1d, 0.9) : rgb(0xf2f2f2, 0.9) }
}

/// Фон навбара и таббара в SwiftUI.
struct BarBackground: UIViewRepresentable {
    var color: UIColor = TG.barBlurColor

    func makeUIView(context: Context) -> TGBlurView { TGBlurView(color: color) }
    func updateUIView(_ view: TGBlurView, context: Context) { view.color = color }
}
