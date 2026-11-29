import SwiftUI

/// «Переслать»: список чатов с поиском, нажатие — отправка и закрытие.
struct ForwardPicker: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(\.dismiss) private var dismiss
    let onPick: (Int64) -> Void
    @State private var query = ""

    var body: some View {
        let store = telegram.chats
        let ids = store.orderedIds.filter { id in
            query.isEmpty || (store.chats[id]?.title.localizedCaseInsensitiveContains(query) ?? false)
        }
        VStack(spacing: 0) {
            TGNavigationBar(title: "Переслать", leading: {
                NavTextButton(title: "Отмена") { dismiss() }
            }, trailing: { EmptyView() }, bottom: {
                TextField("Поиск", text: $query)
                    .font(.system(size: 17))
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(TG.searchField))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 9)
            })
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(ids, id: \.self) { id in
                        if let chat = store.chats[id] {
                            let isSaved = chat.privateUserId != nil && chat.privateUserId == telegram.me?.id
                            Button {
                                onPick(id)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    AvatarView(title: chat.title, colorIndex: chat.accentColorId,
                                               path: isSaved ? nil : store.path(for: chat.photo), diameter: 40, isSavedMessages: isSaved)
                                    Text(isSaved ? "Избранное" : chat.title)
                                        .font(.system(size: 17))
                                        .foregroundStyle(TG.primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .frame(height: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ListRowButtonStyle())
                            .overlay(alignment: .bottom) { Hairline().padding(.leading, 66) }
                        }
                    }
                }
            }
            .background(TG.plainBackground)
        }
    }
}

/// «Перевести»: оригинал и перевод (TDLib translateText на язык телефона).
struct TranslationSheet: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(\.dismiss) private var dismiss
    let original: String
    @State private var translated: String?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            TGNavigationBar(title: "Перевод", leading: { EmptyView() }, trailing: {
                NavTextButton(title: "Готово", bold: true) { dismiss() }
            })
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(original)
                        .font(.system(size: 17))
                        .foregroundStyle(TG.secondaryText)
                    Hairline()
                    if let translated {
                        Text(translated)
                            .font(.system(size: 17))
                            .foregroundStyle(TG.primaryText)
                            .textSelection(.enabled)
                        Button("Скопировать перевод") { UIPasteboard.general.string = translated }
                            .font(.system(size: 17))
                            .foregroundStyle(TG.link)
                    } else if failed {
                        Text("Не удалось перевести.").foregroundStyle(TG.secondaryText)
                    } else {
                        ProgressView()
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(TG.plainBackground)
        }
        .task {
            translated = await telegram.translate(original)
            failed = translated == nil
        }
    }
}
