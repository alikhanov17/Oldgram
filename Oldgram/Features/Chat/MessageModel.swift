import UIKit

/// Готовые к отрисовке данные одного сообщения (без зависимостей от TDLib).
struct MessageModel: Hashable {
    enum Status: Hashable { case none, pending, sent, read, failed }

    let id: Int64
    let incoming: Bool
    let text: RichText?
    let media: Media?
    let reply: Reply?
    let forwardFrom: String?
    let time: String
    let status: Status
    let neighbors: BubbleNeighbors
    let senderName: String?
    let senderColor: UInt32
    let senderEmojiStatus: Int64?
    let avatar: AvatarInfo?
    let reservesAvatarSpace: Bool
    let isEdited: Bool
    /// Крупные эмодзи без пузыря (1–3 штуки).
    let bigEmojiCount: Int?
    let reactions: [ReactionChip]
    /// Кружочек сейчас играет со звуком — раскрыт на всю ширину.
    var isPlayingNote = false

    struct ReactionChip: Hashable {
        let emoji: String?
        let customEmojiId: Int64?
        let count: Int
        let isChosen: Bool
        var avatars: [AvatarInfo] = []
    }

    struct AvatarInfo: Hashable {
        let title: String
        let colorIndex: Int
        let path: String?
    }

    struct Reply: Hashable {
        let messageId: Int64
        let name: String
        let text: String
        let color: UInt32
        let thumb: FileRef?
    }

    struct MediaItem: Hashable {
        let messageId: Int64
        let thumb: FileRef?
        let mini: Data?
        let full: FileRef
        let width: Int
        let height: Int
        let isVideo: Bool
        let duration: Int
        let hasSpoiler: Bool
    }

    enum StickerFormat: Hashable { case webp, tgs, webm }

    struct StickerItem: Hashable {
        let file: FileRef
        let thumb: FileRef?
        let thumbIsTgs: Bool
        let format: StickerFormat
        let width: Int
        let height: Int
    }

    struct FileItem: Hashable {
        let file: FileRef
        let name: String
        let subtitle: String
        let thumb: FileRef?
        let isMusic: Bool
        let duration: Int
    }

    struct VoiceItem: Hashable {
        let file: FileRef
        let duration: Int
        let waveform: [UInt8]
        let isOgg: Bool
        let isListened: Bool
    }

    enum Media: Hashable {
        case photo(MediaItem)
        case video(MediaItem)
        case gif(MediaItem)
        case album([MediaItem])
        case sticker(StickerItem)
        case videoNote(MediaItem)
        case file(FileItem)
        case voice(VoiceItem)
        /// Опрос, геопозиция, контакт и т.п. — подпись курсивом.
        case placeholder(String)

        var isBubbleless: Bool {
            switch self {
            case .sticker, .videoNote: return true
            default: return false
            }
        }

        var isVisual: Bool {
            switch self {
            case .photo, .video, .gif, .album: return true
            default: return false
            }
        }
    }
}

extension MessageModel {
    /// Голосовая волна Telegram: значения по 5 бит, упакованные подряд.
    static func decodeWaveform(_ data: Data) -> [UInt8] {
        let bytes = [UInt8](data)
        let count = bytes.count * 8 / 5
        var result = [UInt8](repeating: 0, count: count)
        for i in 0 ..< count {
            let bit = i * 5
            let byte = bit / 8, shift = bit % 8
            var v = Int(bytes[byte]) >> shift
            if byte + 1 < bytes.count { v |= Int(bytes[byte + 1]) << (8 - shift) }
            result[i] = UInt8(v & 31)
        }
        return result
    }

    static func sizeText(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f.string(fromByteCount: bytes)
    }

    static func durationText(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
