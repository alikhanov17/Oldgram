import Foundation
import Lottie
import Observation
import TDLibKit
import UIKit

extension Foundation.Notification.Name {
    static let customEmojiReady = Foundation.Notification.Name("oldgram.customEmojiReady")
}

/// Премиум-эмодзи по customEmojiId: в тексте сообщений, в превью чатов и как эмодзи-статус.
/// WebP рисуем как есть, TGS — первым кадром через Lottie, WEBM — по его превью.
@MainActor
@Observable
final class CustomEmojiStore {
    static let shared = CustomEmojiStore()

    private(set) var images: [Int64: UIImage] = [:]

    @ObservationIgnored weak var service: TelegramService?
    @ObservationIgnored private var requested: Set<Int64> = []
    @ObservationIgnored private var pendingBatch: Set<Int64> = []
    @ObservationIgnored private var batchTask: Task<Void, Never>?
    /// fileId → (emojiId, формат) — ждём скачивания.
    @ObservationIgnored private var waitingFiles: [Int: (Int64, StickerFormat)] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Сырые TGS для живой анимации статусов/эмодзи.
    @ObservationIgnored private(set) var animations: [Int64: LottieAnimation] = [:]

    init() {
        observer = NotificationCenter.default.addObserver(forName: .fileUpdated, object: nil, queue: .main) { [weak self] note in
            guard let id = note.userInfo?["id"] as? Int else { return }
            MainActor.assumeIsolated { self?.fileReady(id) }
        }
    }

    func image(_ id: Int64) -> UIImage? {
        if let image = images[id] { return image }
        request(id)
        return nil
    }

    func request(_ id: Int64) {
        guard id != 0, !requested.contains(id) else { return }
        requested.insert(id)
        pendingBatch.insert(id)
        // Собираем запросы пачкой: в одном сообщении бывает десяток эмодзи.
        batchTask?.cancel()
        batchTask = Task {
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            let ids = Array(pendingBatch)
            pendingBatch.removeAll()
            guard let stickers = await service?.customEmojiStickers(ids) else { return }
            for sticker in stickers { load(sticker) }
        }
    }

    private func load(_ sticker: Sticker) {
        guard case .stickerFullTypeCustomEmoji(let info) = sticker.fullType else { return }
        let emojiId = info.customEmojiId.rawValue
        let file: File
        let format: StickerFormat
        switch sticker.format {
        case .stickerFormatWebp, .stickerFormatTgs:
            file = sticker.sticker
            format = sticker.format
        case .stickerFormatWebm:
            guard let thumb = sticker.thumbnail else { return }
            file = thumb.file
            format = thumb.format == .thumbnailFormatTgs ? .stickerFormatTgs : .stickerFormatWebp
        }
        let ref = FileRef(file)
        if let path = FileCenter.shared.path(ref) {
            decode(path: path, format: format, emojiId: emojiId)
        } else {
            waitingFiles[file.id] = (emojiId, format)
            FileCenter.shared.request(ref, priority: 16)
        }
    }

    private func fileReady(_ fileId: Int) {
        guard let (emojiId, format) = waitingFiles[fileId],
              let path = FileCenter.shared.path(FileRef(id: fileId)) else { return }
        waitingFiles[fileId] = nil
        decode(path: path, format: format, emojiId: emojiId)
    }

    private func decode(path: String, format: StickerFormat, emojiId: Int64) {
        var image: UIImage?
        switch format {
        case .stickerFormatTgs:
            if let animation = TGS.animation(path: path) {
                animations[emojiId] = animation
                image = TGS.firstFrame(animation, size: CGSize(width: 64, height: 64))
            }
        default:
            image = UIImage(contentsOfFile: path)
        }
        guard let image else { return }
        images[emojiId] = image
        NotificationCenter.default.post(name: .customEmojiReady, object: nil, userInfo: ["id": emojiId])
    }
}

extension FileRef {
    /// Для поиска пути уже известного файла.
    init(id: Int) {
        self.id = id
        self.size = 0
        self.initialPath = nil
    }
}

/// TGS = gzip(Lottie JSON).
enum TGS {
    private static var cache: [String: LottieAnimation] = [:]

    static func animation(path: String) -> LottieAnimation? {
        if let a = cache[path] { return a }
        guard let data = FileManager.default.contents(atPath: path), let json = gunzip(data) else { return nil }
        guard let a = try? LottieAnimation.from(data: json) else { return nil }
        cache[path] = a
        return a
    }

    static func firstFrame(_ animation: LottieAnimation, size: CGSize) -> UIImage? {
        let view = LottieAnimationView(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread))
        view.frame = CGRect(origin: .zero, size: size)
        view.contentMode = .scaleAspectFit
        view.currentProgress = 0
        view.layoutIfNeeded()
        return UIGraphicsImageRenderer(size: size).image { ctx in
            view.layer.render(in: ctx.cgContext)
        }
    }

    /// gzip-обёртка вокруг raw DEFLATE: пропускаем заголовок и хвост, остальное — NSData(.zlib).
    static func gunzip(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var i = 10
        if flags & 4 != 0 { i += 2 + Int(bytes[i]) + Int(bytes[i + 1]) << 8 }
        if flags & 8 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
        if flags & 16 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
        if flags & 2 != 0 { i += 2 }
        guard i < bytes.count - 8 else { return nil }
        let payload = Data(bytes[i ..< bytes.count - 8])
        return try? (payload as NSData).decompressed(using: .zlib) as Data
    }
}

/// Премиум-эмодзи, которое живёт: TGS крутится по кругу (как статус в Telegram), WebP и превью WEBM — картинкой.
final class AnimatedEmojiView: UIView {
    private let imageView = UIImageView()
    private var lottie: LottieAnimationView?
    private(set) var emojiId: Int64 = 0
    var isAnimated = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        NotificationCenter.default.addObserver(self, selector: #selector(ready(_:)), name: .customEmojiReady, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(id: Int64) {
        guard id != emojiId else { return }
        emojiId = id
        lottie?.removeFromSuperview()
        lottie = nil
        refresh()
    }

    @objc private func ready(_ note: Foundation.Notification) {
        guard (note.userInfo?["id"] as? Int64) == emojiId else { return }
        refresh()
    }

    private func refresh() {
        MainActor.assumeIsolated {
            let store = CustomEmojiStore.shared
            imageView.image = store.image(emojiId)
            if isAnimated, lottie == nil, let animation = store.animations[emojiId] {
                let v = LottieAnimationView(animation: animation)
                v.contentMode = .scaleAspectFit
                v.loopMode = .loop
                v.backgroundBehavior = .pauseAndRestore
                v.frame = bounds
                addSubview(v)
                v.play()
                lottie = v
            }
            imageView.isHidden = lottie != nil
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { lottie?.play() } else { lottie?.pause() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        lottie?.frame = bounds
    }
}
