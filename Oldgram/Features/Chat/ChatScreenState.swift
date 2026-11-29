import Observation
import SwiftUI

/// Общее состояние SwiftUI-шапки и UIKit-переписки: режим выбора и доп. отступ под плашкой.
@MainActor
@Observable
final class ChatScreenState {
    var isSelecting = false
    var selectedCount = 0
    var actionBarHeight: CGFloat = 0
    @ObservationIgnored var cancelSelection: (() -> Void)?
    /// Открыть выбор чата для пересылки (ChatScreen показывает лист).
    var forwardRequest: ForwardRequest?
    var translation: TranslationRequest?
}

struct ForwardRequest: Identifiable {
    let id = UUID()
    let fromChatId: Int64
    let messageIds: [Int64]
}

struct TranslationRequest: Identifiable {
    let id = UUID()
    let original: String
}
