import AVFoundation
import Lottie
import UIKit

/// Слушает докачку конкретных файлов и вызывает refresh.
class FileObservingView: UIView {
    var watched: Set<Int> = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(fileUpdated(_:)), name: .fileUpdated, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func fileUpdated(_ note: Notification) {
        guard let id = note.userInfo?["id"] as? Int, watched.contains(id) else { return }
        refresh()
    }

    func refresh() {}
}

// MARK: - Фото / видео / GIF / кружочек

final class MediaTileView: FileObservingView {
    enum Kind { case photo, video, gif, videoNote }

    var onTap: (() -> Void)?

    private let imageView = UIImageView()
    private var playerLayer: AVPlayerLayer?
    private var looper: AVPlayerLooper?
    private let playBadge = UIImageView()
    private let durationPill = PaddedLabel()
    private let ring = ProgressRing()
    private let spoilerBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private var item: MessageModel.MediaItem?
    private var kind: Kind = .photo
    private var playingPath: String?
    /// Кружочек со звуком: отдельный плеер и кольцо прогресса (InstantVideoRadialStatusNode).
    private var soundPlayer: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private let noteTrack = CAShapeLayer()
    private let noteProgress = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = UIColor(white: 0.5, alpha: 0.15)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)
        addSubview(spoilerBlur)
        playBadge.image = UIGraphicsImageRenderer(size: CGSize(width: 44, height: 44)).image { ctx in
            UIColor(white: 0, alpha: 0.5).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 44, height: 44))
            let p = UIBezierPath()
            p.move(to: CGPoint(x: 17, y: 13)); p.addLine(to: CGPoint(x: 31, y: 22)); p.addLine(to: CGPoint(x: 17, y: 31)); p.close()
            UIColor.white.setFill(); p.fill()
        }
        addSubview(playBadge)
        durationPill.font = .systemFont(ofSize: 11)
        durationPill.textColor = .white
        durationPill.backgroundColor = UIColor(white: 0, alpha: 0.5)
        durationPill.layer.cornerRadius = 9
        durationPill.clipsToBounds = true
        addSubview(durationPill)
        addSubview(ring)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    required init?(coder: NSCoder) { fatalError() }

    func prepareForReuse() {
        stopSound()
        stopPlayback()
        imageView.image = nil
        item = nil
    }

    func configure(_ item: MessageModel.MediaItem, kind: Kind, round: Bool) {
        let changed = self.item?.messageId != item.messageId || self.item?.full != item.full
        if changed { stopPlayback() }
        self.item = item
        self.kind = kind
        watched = Set([item.thumb?.id, item.full.id].compactMap { $0 })
        spoilerBlur.isHidden = !item.hasSpoiler
        playBadge.isHidden = kind != .video
        durationPill.isHidden = !(kind == .video || kind == .videoNote || kind == .gif)
        durationPill.text = kind == .gif ? "GIF" : MessageModel.durationText(item.duration)

        // GIF и кружочки скачиваем сразу и крутим без звука; фото — подходящий размер.
        if kind == .gif || kind == .videoNote {
            FileCenter.shared.request(item.full, priority: 4)
        }
        if kind == .photo { FileCenter.shared.request(item.thumb, priority: 6) }
        if kind != .photo { FileCenter.shared.request(item.thumb, priority: 6) }
        refresh()
        setNeedsLayout()
    }

    override func refresh() {
        guard let item else { return }
        if kind == .photo, let path = FileCenter.shared.path(item.thumb) ?? FileCenter.shared.path(item.full) {
            imageView.image = UIImage(contentsOfFile: path)
        } else if let path = FileCenter.shared.path(item.thumb), let image = UIImage(contentsOfFile: path) {
            imageView.image = image
        } else if imageView.image == nil, let mini = item.mini, let image = UIImage(data: mini) {
            imageView.image = image.blurred()
        }

        if soundPlayer == nil, kind == .gif || kind == .videoNote, let path = FileCenter.shared.path(item.full) {
            startLoop(path: path)
        }
        if (kind == .gif || kind == .videoNote), FileCenter.shared.path(item.full) == nil, let p = FileCenter.shared.progress(item.full) {
            ring.isHidden = false
            ring.progress = p
        } else {
            ring.isHidden = true
        }
    }

    private func startLoop(path: String) {
        guard playingPath != path else { return }
        stopPlayback()
        playingPath = path
        let player = AVQueuePlayer()
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: URL(fileURLWithPath: path)))
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        self.layer.insertSublayer(layer, above: imageView.layer)
        playerLayer = layer
        player.play()
    }

    private func stopPlayback() {
        playerLayer?.player?.pause()
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        looper = nil
        playingPath = nil
    }

    func setSoundPlayback(_ on: Bool, messageId: Int64) {
        if on == (soundPlayer != nil) { return }
        if !on { stopSound(); refresh(); return }
        guard let item, let path = FileCenter.shared.path(item.full) else { return }
        VoicePlayer.shared.stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        stopPlayback()
        let player = AVPlayer(url: URL(fileURLWithPath: path))
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        self.layer.insertSublayer(layer, above: imageView.layer)
        playerLayer = layer
        soundPlayer = player
        playingPath = path
        for l in [noteTrack, noteProgress] {
            l.fillColor = nil
            l.lineCap = .round
            self.layer.addSublayer(l)
        }
        noteTrack.strokeColor = UIColor(white: 1, alpha: 0.2 * 0.6).cgColor
        noteProgress.strokeColor = UIColor(white: 1, alpha: 0.6).cgColor
        noteProgress.strokeEnd = 0
        let total = Double(max(1, item.duration))
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            guard let self else { return }
            let d = player.currentItem?.duration.seconds ?? total
            let length = d.isFinite && d > 0 ? d : total
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            noteProgress.strokeEnd = CGFloat(min(1, t.seconds / length))
            CATransaction.commit()
            durationPill.text = MessageModel.durationText(Int(max(0, length - t.seconds).rounded(.up)))
            setNeedsLayout()
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in
            NotificationCenter.default.post(name: .videoNoteFinished, object: nil, userInfo: ["id": messageId])
        }
        player.play()
        setNeedsLayout()
    }

    private func stopSound() {
        guard let player = soundPlayer else { return }
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        soundPlayer = nil
        noteTrack.removeFromSuperlayer()
        noteProgress.removeFromSuperlayer()
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        playingPath = nil
        if let item { durationPill.text = MessageModel.durationText(item.duration) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        playerLayer?.frame = bounds
        if soundPlayer != nil {
            // Рамка статуса = видео − 1.5 с каждой стороны; линия 5, диаметр = ширина − 5 − 8 − 36.
            let frame = bounds.insetBy(dx: 1.5, dy: 1.5)
            let lineWidth: CGFloat = 5
            let d = frame.width - lineWidth - 8 - 36
            let rect = CGRect(x: frame.midX - d / 2, y: frame.midY - d / 2, width: d, height: d)
            let path = UIBezierPath(arcCenter: CGPoint(x: rect.midX, y: rect.midY), radius: d / 2, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
            for l in [noteTrack, noteProgress] {
                l.frame = bounds
                l.lineWidth = lineWidth
                l.path = path
            }
        }
        spoilerBlur.frame = bounds
        playBadge.frame = CGRect(x: (bounds.width - 44) / 2, y: (bounds.height - 44) / 2, width: 44, height: 44)
        ring.frame = CGRect(x: (bounds.width - 44) / 2, y: (bounds.height - 44) / 2, width: 44, height: 44)
        let size = durationPill.intrinsicContentSize
        if kind == .videoNote {
            durationPill.frame = CGRect(x: (bounds.width - size.width) / 2, y: bounds.height - 26, width: size.width, height: 18)
        } else {
            durationPill.frame = CGRect(x: 6, y: 6, width: size.width, height: 18)
        }
    }

    @objc private func tapped() { onTap?() }
}

extension Foundation.Notification.Name {
    /// userInfo["id"] = Int64 — кружочек со звуком доиграл.
    static let videoNoteFinished = Foundation.Notification.Name("oldgram.videoNoteFinished")
}

final class PaddedLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 12, height: 18)
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 6, dy: 0))
    }
}

/// Кольцо загрузки 44pt на полупрозрачном круге.
final class ProgressRing: UIView {
    var progress: Double = 0 { didSet { arc.strokeEnd = CGFloat(max(0.03, min(1, progress))) } }
    private let arc = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.5)
        layer.cornerRadius = 22
        arc.fillColor = nil
        arc.strokeColor = UIColor.white.cgColor
        arc.lineWidth = 2
        arc.lineCap = .round
        layer.addSublayer(arc)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        arc.frame = bounds
        arc.path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: bounds.width / 2 - 5,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
    }
}

// MARK: - Стикер

/// WebP — картинкой, TGS — живой Lottie-анимацией по кругу, WEBM — по превью.
final class StickerView: FileObservingView {
    private let imageView = UIImageView()
    private var animationView: LottieAnimationView?
    private var item: MessageModel.StickerItem?
    private var shownPath: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
    }

    required init?(coder: NSCoder) { fatalError() }

    func prepareForReuse() {
        animationView?.removeFromSuperview()
        animationView = nil
        imageView.image = nil
        shownPath = nil
    }

    func configure(_ s: MessageModel.StickerItem) {
        if item != s { prepareForReuse() }
        item = s
        watched = Set([s.file.id, s.thumb?.id].compactMap { $0 })
        if s.format != .webm { FileCenter.shared.request(s.file, priority: 8) }
        FileCenter.shared.request(s.thumb, priority: 10)
        refresh()
    }

    override func refresh() {
        guard let s = item else { return }
        if s.format == .tgs, let path = FileCenter.shared.path(s.file) {
            showAnimation(path)
        } else if s.format == .webp, let path = FileCenter.shared.path(s.file) {
            imageView.image = UIImage(contentsOfFile: path)
        } else if let thumb = s.thumb, let path = FileCenter.shared.path(thumb) {
            if s.thumbIsTgs { showAnimation(path) } else if imageView.image == nil { imageView.image = UIImage(contentsOfFile: path) }
        }
    }

    private func showAnimation(_ path: String) {
        guard shownPath != path, let animation = TGS.animation(path: path) else { return }
        shownPath = path
        animationView?.removeFromSuperview()
        let v = LottieAnimationView(animation: animation)
        v.contentMode = .scaleAspectFit
        v.loopMode = .loop
        v.backgroundBehavior = .pauseAndRestore
        v.frame = bounds
        addSubview(v)
        v.play()
        animationView = v
        imageView.image = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        animationView?.frame = bounds
    }
}

// MARK: - Файл

/// Файл: круг 44 цвета акцента (иконка/прогресс) или превью, имя Regular 16 и размер 13.
final class FileRowView: FileObservingView {
    private let icon = UIView()
    private let glyph = UIImageView()
    private let thumb = UIImageView()
    private let ring = CAShapeLayer()
    private let title = UILabel()
    private let subtitle = UILabel()
    private var item: MessageModel.FileItem?
    private var incoming = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.layer.cornerRadius = 22
        addSubview(icon)
        glyph.contentMode = .center
        glyph.tintColor = .white
        icon.addSubview(glyph)
        ring.fillColor = nil
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 2
        ring.lineCap = .round
        icon.layer.addSublayer(ring)
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.layer.cornerRadius = 8
        addSubview(thumb)
        title.font = BubbleMetrics.fileTitleFont
        title.lineBreakMode = .byTruncatingMiddle
        subtitle.font = BubbleMetrics.fileSubtitleFont
        addSubview(title)
        addSubview(subtitle)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ f: MessageModel.FileItem, incoming: Bool) {
        item = f
        self.incoming = incoming
        watched = Set([f.file.id, f.thumb?.id].compactMap { $0 })
        icon.backgroundColor = BubbleMetrics.control(incoming)
        glyph.tintColor = BubbleMetrics.controlGlyph(incoming)
        ring.strokeColor = BubbleMetrics.controlGlyph(incoming).resolvedColor(with: traitCollection).cgColor
        title.text = f.name
        title.textColor = BubbleMetrics.text
        subtitle.textColor = incoming ? BubbleMetrics.incomingFileSubtitle : BubbleMetrics.outgoingFileSubtitle
        if !f.isMusic { FileCenter.shared.request(f.thumb, priority: 6) }
        refresh()
    }

    override func refresh() {
        guard let f = item else { return }
        let downloaded = FileCenter.shared.path(f.file) != nil
        let progress = FileCenter.shared.progress(f.file)
        let symbol: String
        if f.isMusic {
            symbol = VoicePlayer.shared.currentFileId == f.file.id && VoicePlayer.shared.isPlaying ? "pause.fill" : (downloaded ? "play.fill" : "arrow.down")
        } else {
            symbol = downloaded ? "doc.fill" : (progress != nil ? "xmark" : "arrow.down")
        }
        glyph.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        ring.isHidden = progress == nil
        ring.strokeEnd = CGFloat(progress ?? 0)

        if let path = FileCenter.shared.path(f.thumb), !f.isMusic, let image = UIImage(contentsOfFile: path) {
            thumb.isHidden = false
            thumb.image = image
            icon.isHidden = true
        } else {
            thumb.isHidden = true
            icon.isHidden = false
        }
        if let p = progress {
            subtitle.text = "\(MessageModel.sizeText(Int64(Double(f.file.size) * p))) из \(MessageModel.sizeText(f.file.size))"
        } else {
            subtitle.text = f.subtitle
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        glyph.frame = icon.bounds
        ring.frame = icon.bounds
        ring.path = UIBezierPath(arcCenter: CGPoint(x: 22, y: 22), radius: 19, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true).cgPath
        thumb.frame = icon.frame
        title.frame = CGRect(x: 54, y: 3, width: bounds.width - 54, height: 20)
        subtitle.frame = CGRect(x: 54, y: 24, width: bounds.width - 54 - 70, height: 17)
    }
}

// MARK: - Голосовое

/// Голосовое: круглая кнопка 44 (акцент), волна из 5-битных значений, длительность 11pt.
final class VoiceRowView: FileObservingView {
    private let button = UIButton(type: .custom)
    private let wave = WaveformView()
    private let duration = UILabel()
    private var item: MessageModel.VoiceItem?
    private var incoming = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.layer.cornerRadius = 22
        button.tintColor = .white
        button.addTarget(self, action: #selector(tap), for: .touchUpInside)
        addSubview(button)
        addSubview(wave)
        duration.font = BubbleMetrics.dateFont
        addSubview(duration)
        wave.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(seek(_:))))
        NotificationCenter.default.addObserver(self, selector: #selector(playerChanged), name: .voicePlayerChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ v: MessageModel.VoiceItem, incoming: Bool) {
        item = v
        self.incoming = incoming
        watched = [v.file.id]
        button.backgroundColor = BubbleMetrics.control(incoming)
        button.tintColor = BubbleMetrics.controlGlyph(incoming)
        wave.samples = v.waveform
        wave.activeColor = BubbleMetrics.control(incoming)
        wave.inactiveColor = incoming ? BubbleMetrics.incomingWaveInactive : BubbleMetrics.outgoingWaveInactive
        duration.textColor = BubbleMetrics.date(incoming)
        refresh()
    }

    override func refresh() {
        // Как только скачалось то, что нажали, — играем.
        if let v = item, pendingPlay == v.file.id, let path = FileCenter.shared.path(v.file) {
            pendingPlay = nil
            VoicePlayer.shared.toggle(fileId: v.file.id, path: path, isOgg: v.isOgg)
        }
        playerChanged()
    }

    @objc private func playerChanged() {
        guard let v = item else { return }
        let player = VoicePlayer.shared
        let isCurrent = player.currentFileId == v.file.id
        let downloaded = FileCenter.shared.path(v.file) != nil
        let symbol = isCurrent && player.isPlaying ? "pause.fill" : (downloaded || FileCenter.shared.progress(v.file) == nil ? "play.fill" : "xmark")
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)), for: .normal)
        wave.progress = isCurrent ? player.progress(fileId: v.file.id) : 0
        let shown = isCurrent ? Int(player.currentTime(fileId: v.file.id) ?? 0) : v.duration
        duration.text = MessageModel.durationText(shown)
    }

    @objc private func tap() {
        guard let v = item else { return }
        if let path = FileCenter.shared.path(v.file) {
            VoicePlayer.shared.toggle(fileId: v.file.id, path: path, isOgg: v.isOgg)
        } else {
            FileCenter.shared.request(v.file, priority: 32)
            pendingPlay = v.file.id
        }
    }

    private var pendingPlay: Int?

    @objc private func seek(_ g: UITapGestureRecognizer) {
        guard let v = item else { return }
        VoicePlayer.shared.seek(fileId: v.file.id, to: Double(g.location(in: wave).x / max(1, wave.bounds.width)))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        wave.frame = CGRect(x: 54, y: 4, width: bounds.width - 54, height: 20)
        duration.frame = CGRect(x: 54, y: 27, width: 80, height: 14)
    }
}

final class WaveformView: UIView {
    var samples: [UInt8] = [] { didSet { setNeedsDisplay() } }
    var progress: Double = 0 { didSet { if oldValue != progress { setNeedsDisplay() } } }
    var activeColor: UIColor = .systemBlue
    var inactiveColor: UIColor = .lightGray

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let barWidth: CGFloat = 2, gap: CGFloat = 1
        let count = max(1, Int((bounds.width + gap) / (barWidth + gap)))
        let source = samples.isEmpty ? [UInt8](repeating: 2, count: count) : samples
        let peak = max(1, source.max() ?? 1)
        let ctx = UIGraphicsGetCurrentContext()
        for i in 0 ..< count {
            let s = source[min(source.count - 1, i * source.count / count)]
            let h = max(2, CGFloat(s) / CGFloat(peak) * bounds.height)
            let x = CGFloat(i) * (barWidth + gap)
            let r = CGRect(x: x, y: bounds.height - h, width: barWidth, height: h)
            let active = Double(i) / Double(count) < progress
            ctx?.setFillColor((active ? activeColor : inactiveColor).resolvedColor(with: traitCollection).cgColor)
            ctx?.addPath(UIBezierPath(roundedRect: r, cornerRadius: 1).cgPath)
            ctx?.fillPath()
        }
    }
}

extension UIImage {
    /// Минипревью 40px из TDLib — размытое, как плейсхолдер в Telegram.
    func blurred(radius: CGFloat = 6) -> UIImage {
        guard let ci = CIImage(image: self) else { return self }
        let filter = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: ci.clampedToExtent(), kCIInputRadiusKey: radius])
        guard let out = filter?.outputImage?.cropped(to: ci.extent),
              let cg = CIContext().createCGImage(out, from: ci.extent) else { return self }
        return UIImage(cgImage: cg)
    }
}
