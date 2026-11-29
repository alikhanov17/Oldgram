import UIKit

/// ChatTextInputPanelNode: поле с отступами 42 слева/справа и 6 сверху/снизу, внутренние поля 13/1,
/// фон-«пилюля» белый с рамкой black 0.1, скрепка слева, микрофон или кнопка отправки 33pt справа.
final class InputPanelView: UIView, UITextViewDelegate {
    var onSend: ((String) -> Void)?
    var onHeightChange: (() -> Void)?
    var onCancelAccessory: (() -> Void)?
    var onAttach: (() -> Void)?

    /// Полоса ответа/редактирования над полем: иконка, синяя линия, заголовок и текст, крестик.
    private let accessory = UIView()
    private let accessoryIcon = UIImageView()
    private let accessoryBar = UIView()
    private let accessoryTitle = UILabel()
    private let accessoryText = UILabel()
    private let accessoryClose = UIButton(type: .system)
    private var hasAccessory = false
    private let accessoryHeight: CGFloat = 45

    private let blur = TGBlurView(color: TG.barBlurColor)
    private let separator = UIView()
    private let field = UIView()
    let textView = UITextView()
    private let placeholder = UILabel()
    private let attachButton = UIButton(type: .system)
    private let stickersButton = UIButton(type: .system)
    private let micButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .custom)

    private let fieldInsets = UIEdgeInsets(top: 6, left: 42, bottom: 6, right: 42)
    private let minFieldHeight: CGFloat = 35
    private let maxFieldHeight: CGFloat = 140

    private var hasText: Bool { !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(blur)
        separator.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x545458, 0.55) : TG.rgb(0xb2b2b2) }
        addSubview(separator)

        field.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x060606) : .white }
        field.layer.borderColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.1) : TG.rgb(0x000000, 0.1) }.resolvedColor(with: traitCollection).cgColor
        field.layer.borderWidth = 1
        field.layer.cornerRadius = minFieldHeight / 2
        field.layer.cornerCurve = .continuous
        addSubview(field)

        textView.font = .systemFont(ofSize: 17)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 7, left: 0, bottom: 7, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        textView.scrollsToTop = false
        field.addSubview(textView)

        placeholder.text = "Сообщение"
        placeholder.font = .systemFont(ofSize: 17)
        placeholder.textColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x7b7b7b) : TG.rgb(0xbebec0) }
        field.addSubview(placeholder)

        let control = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x808080) : TG.rgb(0x858e99) }
        attachButton.setImage(UIImage(named: "InputIconAttachment"), for: .normal)
        attachButton.tintColor = control
        stickersButton.setImage(UIImage(named: "InputAccessoryIconStickers"), for: .normal)
        stickersButton.tintColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x808080) : TG.rgb(0x868d98) }
        micButton.setImage(UIImage(named: "InputIconMicrophone"), for: .normal)
        micButton.tintColor = control
        sendButton.setImage(ChatIcons.sendButton, for: .normal)
        sendButton.addTarget(self, action: #selector(send), for: .touchUpInside)
        sendButton.alpha = 0
        sendButton.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
        [attachButton, micButton, sendButton].forEach(addSubview)
        field.addSubview(stickersButton)
        attachButton.addTarget(self, action: #selector(attach), for: .touchUpInside)

        accessory.isHidden = true
        addSubview(accessory)
        accessoryIcon.tintColor = TG.accentUI
        accessoryIcon.contentMode = .center
        accessoryBar.backgroundColor = TG.accentUI
        accessoryBar.layer.cornerRadius = 1
        accessoryTitle.font = .systemFont(ofSize: 15, weight: .medium)
        accessoryTitle.textColor = TG.accentUI
        accessoryText.font = .systemFont(ofSize: 15)
        accessoryText.textColor = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
        accessoryClose.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)), for: .normal)
        accessoryClose.tintColor = TG.rgb(0x858e99)
        accessoryClose.addTarget(self, action: #selector(cancelAccessory), for: .touchUpInside)
        [accessoryIcon, accessoryBar, accessoryTitle, accessoryText, accessoryClose].forEach(accessory.addSubview)
    }

    func setAccessory(icon: String?, title: String?, text: String?) {
        hasAccessory = title != nil
        accessory.isHidden = !hasAccessory
        accessoryIcon.image = icon.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)) }
        accessoryTitle.text = title
        accessoryText.text = text?.replacingOccurrences(of: "\n", with: " ")
        if title == nil, !textView.text.isEmpty, icon == nil {
            // После редактирования поле очищается.
        }
        setNeedsLayout()
        onHeightChange?()
    }

    func setText(_ text: String) {
        textView.text = text
        textViewDidChange(textView)
    }

    @objc private func cancelAccessory() {
        onCancelAccessory?()
    }

    @objc private func attach() { onAttach?() }

    required init?(coder: NSCoder) { fatalError() }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        field.layer.borderColor = (traitCollection.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.1) : TG.rgb(0x000000, 0.1)).cgColor
    }

    /// Высота панели без нижнего safe area.
    var contentHeight: CGFloat { fieldHeight + fieldInsets.top + fieldInsets.bottom + (hasAccessory ? accessoryHeight : 0) }

    private var fieldHeight: CGFloat {
        let width = max(10, bounds.width - fieldInsets.left - fieldInsets.right - 13 - 13 - 30)
        let text = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return min(maxFieldHeight, max(minFieldHeight, ceil(text)))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        blur.frame = bounds
        separator.frame = CGRect(x: 0, y: 0, width: w, height: TG.pixel)

        let top: CGFloat = hasAccessory ? accessoryHeight : 0
        accessory.frame = CGRect(x: 0, y: 0, width: w, height: accessoryHeight)
        accessoryIcon.frame = CGRect(x: 0, y: 0, width: 42, height: accessoryHeight)
        accessoryBar.frame = CGRect(x: 47, y: 8, width: 2, height: accessoryHeight - 12)
        accessoryTitle.frame = CGRect(x: 56, y: 7, width: w - 56 - 44, height: 18)
        accessoryText.frame = CGRect(x: 56, y: 25, width: w - 56 - 44, height: 18)
        accessoryClose.frame = CGRect(x: w - 44, y: 0, width: 44, height: accessoryHeight)

        let h = fieldHeight
        field.frame = CGRect(x: fieldInsets.left, y: top + fieldInsets.top, width: w - fieldInsets.left - fieldInsets.right, height: h)
        let textWidth = field.bounds.width - 13 - 13 - 30
        textView.frame = CGRect(x: 13, y: 0, width: textWidth, height: h)
        textView.isScrollEnabled = h >= maxFieldHeight
        placeholder.frame = CGRect(x: 13, y: 0, width: textWidth, height: minFieldHeight)
        stickersButton.frame = CGRect(x: field.bounds.width - 38, y: h - minFieldHeight, width: 36, height: minFieldHeight)

        let bottomY = top + fieldInsets.top + h
        attachButton.frame = CGRect(x: 0, y: bottomY - 40, width: 42, height: 40)
        micButton.frame = CGRect(x: w - 42, y: bottomY - 40, width: 42, height: 40)
        sendButton.bounds = CGRect(x: 0, y: 0, width: 33, height: 33)
        sendButton.center = CGPoint(x: w - 42 + 21 - 1, y: bottomY - 17)
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        let showSend = hasText
        UIView.animate(withDuration: 0.2, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0) {
            self.sendButton.alpha = showSend ? 1 : 0
            self.sendButton.transform = showSend ? .identity : CGAffineTransform(scaleX: 0.01, y: 0.01)
            self.micButton.alpha = showSend ? 0 : 1
            self.micButton.transform = showSend ? CGAffineTransform(scaleX: 0.01, y: 0.01) : .identity
        }
        setNeedsLayout()
        onHeightChange?()
    }

    @objc private func send() {
        let text = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onSend?(text)
        textView.text = ""
        textViewDidChange(textView)
    }
}
