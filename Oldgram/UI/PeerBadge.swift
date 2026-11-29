import SwiftUI
import TDLibKit

/// Значок у имени: эмодзи-статус (премиум-эмодзи), иначе звёздочка Premium; галочка верификации — отдельно.
struct PeerBadge: View {
    let user: User?
    var size: CGFloat = 16
    var onDark = false

    var body: some View {
        HStack(spacing: 3) {
            if EmojiStatusInfo.isVerified(user) {
                ZStack {
                    Image("PeerVerifiedIconBackground").renderingMode(.template).foregroundStyle(TG.link)
                    Image("PeerVerifiedIconForeground").renderingMode(.template).foregroundStyle(.white)
                }
                .frame(width: size, height: size)
            }
            if let id = EmojiStatusInfo.customEmojiId(user) {
                EmojiStatusImage(id: id, size: size + 2)
            } else if EmojiStatusInfo.isPremium(user) {
                Image("PeerPremiumIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(TG.link)
                    .frame(width: size, height: size)
            }
        }
    }
}

/// Эмодзи-статус: живая анимация, как EmojiStatusComponent.
struct EmojiStatusImage: View {
    let id: Int64
    var size: CGFloat = 18

    var body: some View {
        AnimatedEmoji(id: id)
            .frame(width: size, height: size)
    }
}

struct AnimatedEmoji: UIViewRepresentable {
    let id: Int64
    func makeUIView(context: Context) -> AnimatedEmojiView { AnimatedEmojiView() }
    func updateUIView(_ view: AnimatedEmojiView, context: Context) { view.set(id: id) }
}
