import Foundation
import TDLibKit

/// Эмодзи-статус пользователя: обычный — его эмодзи, подарочный — символ подарка.
enum EmojiStatusInfo {
    static func customEmojiId(_ user: User?) -> Int64? {
        guard let status = user?.emojiStatus else { return nil }
        if status.expirationDate > 0, status.expirationDate < Int(Foundation.Date().timeIntervalSince1970) { return nil }
        switch status.type {
        case .emojiStatusTypeCustomEmoji(let e): return e.customEmojiId.rawValue
        case .emojiStatusTypeUpgradedGift(let g): return g.modelCustomEmojiId.rawValue
        }
    }

    static func isPremium(_ user: User?) -> Bool { user?.isPremium ?? false }
    static func isVerified(_ user: User?) -> Bool { user?.verificationStatus?.isVerified ?? false }
}
