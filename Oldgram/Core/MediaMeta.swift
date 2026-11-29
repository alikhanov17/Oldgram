import AVFoundation
import UIKit

/// Размеры и длительность локальных файлов для отправки.
enum MediaMeta {
    static func image(_ path: String) -> (width: Int, height: Int) {
        guard let image = UIImage(contentsOfFile: path) else { return (0, 0) }
        return (Int(image.size.width * image.scale), Int(image.size.height * image.scale))
    }

    static func video(_ path: String) -> (width: Int, height: Int, duration: Int) {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let duration = Int(CMTimeGetSeconds(asset.duration).rounded())
        guard let track = asset.tracks(withMediaType: .video).first else { return (0, 0, duration) }
        let size = track.naturalSize.applying(track.preferredTransform)
        return (Int(abs(size.width)), Int(abs(size.height)), duration)
    }
}
