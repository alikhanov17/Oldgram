import AVFoundation
import Opus
import UIKit

extension Notification.Name {
    /// Сменилось состояние воспроизведения (что играет, пауза, позиция).
    static let voicePlayerChanged = Notification.Name("oldgram.voicePlayerChanged")
}

/// Голосовые Telegram — это OGG/Opus, который AVFoundation не читает.
/// Разбираем OGG-страницы сами, декодируем libopus в PCM, пишем WAV во временную папку и играем AVAudioPlayer.
@MainActor
final class VoicePlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = VoicePlayer()

    private(set) var currentFileId: Int?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var wavCache: [Int: URL] = [:]

    var isPlaying: Bool { player?.isPlaying ?? false }

    func progress(fileId: Int) -> Double {
        guard currentFileId == fileId, let p = player, p.duration > 0 else { return 0 }
        return p.currentTime / p.duration
    }

    func currentTime(fileId: Int) -> TimeInterval? {
        guard currentFileId == fileId, let p = player else { return nil }
        return p.currentTime
    }

    func toggle(fileId: Int, path: String, isOgg: Bool) {
        if currentFileId == fileId, let player {
            if player.isPlaying { player.pause() } else { player.play() }
            notify()
            return
        }
        stop()
        let url: URL
        if isOgg {
            if let cached = wavCache[fileId] {
                url = cached
            } else if let converted = OggOpus.convertToWav(path: path, fileId: fileId) {
                wavCache[fileId] = converted
                url = converted
            } else {
                return
            }
        } else {
            url = URL(fileURLWithPath: path)
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self
        p.play()
        player = p
        currentFileId = fileId
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.notify() }
        }
        notify()
    }

    func seek(fileId: Int, to fraction: Double) {
        guard currentFileId == fileId, let p = player else { return }
        p.currentTime = p.duration * max(0, min(1, fraction))
        notify()
    }

    func stop() {
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
        currentFileId = nil
        notify()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }

    private func notify() {
        NotificationCenter.default.post(name: .voicePlayerChanged, object: nil)
    }
}

enum OggOpus {
    /// Пакеты OGG-потока: склеиваем сегменты страниц, пакет заканчивается сегментом короче 255.
    static func packets(_ data: Data) -> [Data] {
        let b = [UInt8](data)
        var result: [Data] = []
        var current = Data()
        var i = 0
        while i + 27 <= b.count {
            guard b[i] == 0x4f, b[i + 1] == 0x67, b[i + 2] == 0x67, b[i + 3] == 0x53 else { break }
            let segments = Int(b[i + 26])
            guard i + 27 + segments <= b.count else { break }
            let table = Array(b[(i + 27) ..< (i + 27 + segments)])
            var offset = i + 27 + segments
            for len in table {
                let l = Int(len)
                guard offset + l <= b.count else { break }
                current.append(contentsOf: b[offset ..< offset + l])
                offset += l
                if l < 255 {
                    result.append(current)
                    current = Data()
                }
            }
            i = offset
        }
        return result
    }

    static func convertToWav(path: String, fileId: Int) -> URL? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        let all = packets(data)
        // Первые два пакета — OpusHead и OpusTags.
        guard all.count > 2, all[0].starts(with: Array("OpusHead".utf8)) else { return nil }
        let head = [UInt8](all[0])
        let preSkip = Int(head[10]) | Int(head[11]) << 8

        guard let format = AVAudioFormat(opusPCMFormat: .float32, sampleRate: 48000, channels: 1),
              let decoder = try? Opus.Decoder(format: format) else { return nil }
        var samples: [Float] = []
        samples.reserveCapacity(48000 * 60)
        for packet in all.dropFirst(2) where !packet.isEmpty {
            guard let buffer = try? decoder.decode(packet), let ch = buffer.floatChannelData?[0] else { continue }
            samples.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength)))
        }
        if samples.count > preSkip { samples.removeFirst(preSkip) }
        guard !samples.isEmpty,
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        out.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { out.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(fileId).wav")
        try? FileManager.default.removeItem(at: url)
        guard let file = try? AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false),
              (try? file.write(from: out)) != nil else { return nil }
        return url
    }
}
