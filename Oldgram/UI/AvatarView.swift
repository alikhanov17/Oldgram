import SwiftUI
import UIKit

/// Аватар как в AvatarNode: фото из TDLib или градиент по accentColorId с инициалами (скруглённый Bold, 26/60 от диаметра).
struct AvatarView: View {
    let title: String
    let colorIndex: Int
    let path: String?
    var diameter: CGFloat = 60
    var isSavedMessages = false

    var body: some View {
        ZStack {
            if let image = AvatarImageCache.image(at: path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                let colors = isSavedMessages ? (0x2a9ef1, 0x72d5fd) : TG.avatarGradients[abs(colorIndex) % TG.avatarGradients.count]
                LinearGradient(
                    colors: [Color(uiColor: TG.rgb(UInt32(colors.1))), Color(uiColor: TG.rgb(UInt32(colors.0)))],
                    startPoint: .top, endPoint: .bottom
                )
                if isSavedMessages {
                    Image("SavedMessagesIcon")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white)
                        .frame(width: diameter * 0.5, height: diameter * 0.5)
                } else {
                    Text(Self.initials(title))
                        .font(.system(size: floor(diameter * 26 / 60), weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
    }

    static func initials(_ title: String) -> String {
        let words = title.split(whereSeparator: { $0.isWhitespace }).filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        let letters = words.prefix(2).compactMap { $0.first.map(String.init) }
        return letters.joined().uppercased()
    }
}

enum AvatarImageCache {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(at path: String?) -> UIImage? {
        guard let path, !path.isEmpty else { return nil }
        if let cached = cache.object(forKey: path as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(image, forKey: path as NSString)
        return image
    }
}
