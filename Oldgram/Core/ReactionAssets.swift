import Foundation
import Lottie
import TDLibKit
import UIKit

extension Foundation.Notification.Name {
    /// Догрузилась анимация реакции — ячейки и меню перерисовывают значки.
    static let reactionAssetsUpdated = Foundation.Notification.Name("oldgram.reactionAssetsUpdated")
}

/// Анимации обычных реакций (getEmojiReaction), как их использует Telegram:
/// centerAnimation — значок в плашке под сообщением (первый кадр),
/// appearAnimation — появление в капсуле меню, selectAnimation — проигрывается при выборе,
/// effectAnimation — большой эффект вокруг плашки после выбора.
@MainActor
final class ReactionAssets {
    static let shared = ReactionAssets()
    weak var service: TelegramService?

    enum Kind { case center, appear, select, effect }

    private var reactions: [String: EmojiReaction] = [:]
    private var requested: Set<String> = []
    private var animations: [Int: LottieAnimation] = [:]
    private var waiting: Set<Int> = []
    private var icons: [String: UIImage] = [:]
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: .fileUpdated, object: nil, queue: .main) { [weak self] note in
            guard let id = note.userInfo?["id"] as? Int else { return }
            MainActor.assumeIsolated { self?.fileReady(id) }
        }
    }

    /// Готовая анимация нужного вида или nil (тогда она ставится в загрузку).
    func animation(_ emoji: String, _ kind: Kind) -> LottieAnimation? {
        guard let r = reaction(emoji), let sticker = sticker(r, kind) else { return nil }
        return load(sticker)
    }

    /// Первый кадр centerAnimation — значок в плашке реакции.
    func icon(_ emoji: String, size: CGFloat) -> UIImage? {
        let key = "\(emoji)-\(size)"
        if let image = icons[key] { return image }
        guard let a = animation(emoji, .center) ?? animation(emoji, .select) else { return nil }
        let image = TGS.firstFrame(a, size: CGSize(width: size, height: size))
        icons[key] = image
        return image
    }

    /// Заранее грузим всё для набора реакций (при открытии меню).
    func prefetch(_ emojis: [String]) {
        for e in emojis {
            guard let r = reaction(e) else { continue }
            for k in [Kind.appear, .center, .select, .effect] { if let s = sticker(r, k) { _ = load(s) } }
        }
    }

    private func reaction(_ emoji: String) -> EmojiReaction? {
        if let r = reactions[emoji] { return r }
        guard !requested.contains(emoji), let service else { return nil }
        requested.insert(emoji)
        Task {
            guard let r = await service.emojiReaction(emoji) else { return }
            reactions[emoji] = r
            for k in [Kind.center, .appear] { if let s = sticker(r, k) { _ = load(s) } }
            NotificationCenter.default.post(name: .reactionAssetsUpdated, object: nil)
        }
        return nil
    }

    private func sticker(_ r: EmojiReaction, _ kind: Kind) -> Sticker? {
        switch kind {
        case .center: r.centerAnimation
        case .appear: r.appearAnimation
        case .select: r.selectAnimation
        case .effect: r.effectAnimation
        }
    }

    private func load(_ sticker: Sticker) -> LottieAnimation? {
        let file = sticker.sticker
        if let a = animations[file.id] { return a }
        let ref = FileRef(file)
        if let path = FileCenter.shared.path(ref), let a = TGS.animation(path: path) {
            animations[file.id] = a
            return a
        }
        if !waiting.contains(file.id) {
            waiting.insert(file.id)
            FileCenter.shared.request(ref, priority: 20)
        }
        return nil
    }

    private func fileReady(_ id: Int) {
        guard waiting.contains(id), let path = FileCenter.shared.path(FileRef(id: id)), let a = TGS.animation(path: path) else { return }
        waiting.remove(id)
        animations[id] = a
        NotificationCenter.default.post(name: .reactionAssetsUpdated, object: nil)
    }
}
