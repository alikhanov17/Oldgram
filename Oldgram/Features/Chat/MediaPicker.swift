import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Системная галерея: до 10 фото/видео, копируем во временную папку и отдаём пути.
final class MediaPicker: NSObject, PHPickerViewControllerDelegate {
    private let completion: ([(URL, Bool)]) -> Void
    private var keepAlive: MediaPicker?

    init(completion: @escaping ([(URL, Bool)]) -> Void) {
        self.completion = completion
    }

    func present(from vc: UIViewController) {
        var config = PHPickerConfiguration()
        config.selectionLimit = 10
        config.filter = .any(of: [.images, .videos])
        config.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        keepAlive = self
        vc.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { keepAlive = nil; return }
        let group = DispatchGroup()
        var out: [(Int, URL, Bool)] = []
        let lock = NSLock()
        for (i, r) in results.enumerated() {
            let provider = r.itemProvider
            let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
            let type = isVideo ? UTType.movie : UTType.image
            group.enter()
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                defer { group.leave() }
                guard let url else { return }
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("outgoing", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                var target = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension.isEmpty ? (isVideo ? "mp4" : "jpg") : url.pathExtension)
                // HEIC отправляем как JPEG — Telegram так и делает.
                if !isVideo, let image = UIImage(contentsOfFile: url.path), let jpeg = image.jpegData(compressionQuality: 0.85) {
                    target = target.deletingPathExtension().appendingPathExtension("jpg")
                    try? jpeg.write(to: target)
                } else {
                    try? FileManager.default.copyItem(at: url, to: target)
                }
                lock.lock(); out.append((i, target, isVideo)); lock.unlock()
            }
        }
        group.notify(queue: .main) { [self] in
            completion(out.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) })
            keepAlive = nil
        }
    }
}
