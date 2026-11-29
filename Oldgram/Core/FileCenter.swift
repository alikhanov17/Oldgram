import Foundation
import TDLibKit

/// Ссылка на файл TDLib без зависимостей от моделей TDLib — для UIKit-ячеек.
struct FileRef: Hashable {
    let id: Int
    let size: Int64
    let initialPath: String?

    init(_ file: File) {
        id = file.id
        size = file.size > 0 ? file.size : file.expectedSize
        initialPath = file.local.isDownloadingCompleted && !file.local.path.isEmpty ? file.local.path : nil
    }
}

extension Foundation.Notification.Name {
    /// userInfo["id"] = Int — файл докачался или сдвинулся прогресс.
    static let fileUpdated = Foundation.Notification.Name("oldgram.fileUpdated")
}

/// Скачивание файлов TDLib: путь, прогресс, уведомления для ячеек.
@MainActor
final class FileCenter {
    static let shared = FileCenter()

    weak var service: TelegramService?
    private var paths: [Int: String] = [:]
    private var progress: [Int: Double] = [:]
    private var requested: Set<Int> = []

    func path(_ ref: FileRef?) -> String? {
        guard let ref else { return nil }
        return paths[ref.id] ?? ref.initialPath
    }

    func progress(_ ref: FileRef) -> Double? { progress[ref.id] }

    func isDownloading(_ ref: FileRef) -> Bool { requested.contains(ref.id) && path(ref) == nil }

    /// Ставит файл в загрузку, если его ещё нет. priority 1…32: чем выше, тем раньше.
    func request(_ ref: FileRef?, priority: Int = 1) {
        guard let ref, path(ref) == nil, !requested.contains(ref.id) else { return }
        requested.insert(ref.id)
        Task { await service?.download(fileId: ref.id, priority: priority) }
    }

    func cancel(_ ref: FileRef) {
        requested.remove(ref.id)
        Task { await service?.cancelDownload(fileId: ref.id) }
    }

    func update(_ file: File) {
        if file.local.isDownloadingCompleted, !file.local.path.isEmpty {
            paths[file.id] = file.local.path
            progress[file.id] = nil
        } else if file.local.isDownloadingActive {
            let total = Double(file.size > 0 ? file.size : file.expectedSize)
            progress[file.id] = total > 0 ? Double(file.local.downloadedSize) / total : 0
        } else {
            return
        }
        NotificationCenter.default.post(name: .fileUpdated, object: nil, userInfo: ["id": file.id])
    }
}
