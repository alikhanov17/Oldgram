# Oldgram

Неофициальный клиент Telegram для iOS с интерфейсом Telegram **до Liquid Glass** — таким, каким он был летом 2025 года.

> *An unofficial Telegram client for iOS that keeps the pre‑Liquid Glass look of Telegram (mid‑2025). Built on TDLib, UI written from scratch in SwiftUI + UIKit. The README is in Russian; see “English summary” at the bottom.*

Oldgram — это не форк официального приложения. Вся «начинка» (сеть, шифрование, база, файлы) — официальная библиотека [TDLib](https://core.telegram.org/tdlib), а интерфейс написан заново и повторяет Telegram‑iOS **release‑12.0** (последний коммит — 3 сентября 2025, последняя версия без стекла). Метрики, цвета и анимации сверялись с исходниками этой версии.

Проект не связан с Telegram FZ‑LLC и не одобрен ею.

---

## Что уже есть

**Вход**
- номер телефона с выбором страны, код из Telegram / SMS / звонка, пароль двухэтапной проверки, регистрация.

**Список чатов**
- шапка как в Telegram: истории («Моя история» и кольца контактов), поиск, папки‑вкладки; истории и поиск сворачиваются при прокрутке;
- закреплённые, непрочитанные, упоминания, черновики, «печатает…», галочки прочтения, «в сети», эмодзи‑статусы и значки Premium / верификации.

**Чат**
- пузыри с хвостиками и группировкой, как `ChatMessageBubbleImages`;
- обои по умолчанию с фирменным узором (паттерн `pattern.tgv` загружается через TDLib и рисуется из SVG); в тёмной теме исходящие — градиент через весь экран;
- текст с разметкой, ссылками, спойлерами и премиум‑эмодзи;
- фото и альбомы, видео, GIF, стикеры (WebP и TGS), файлы, музыка, голосовые (свой разбор OGG/Opus), кружочки — по нажатию раскрываются и играют со звуком;
- ответы, пересылки, редактирование (в том числе подписей к медиа), удаление, закрепление, перевод, выбор нескольких сообщений;
- долгое нажатие и меню как `ContextController`: сжатие пузыря, капсула реакций с анимациями Telegram, строки «прочитано …» / «изменено …»;
- реакции‑плашки с аватарками и эффектом после выбора;
- просмотрщик фото и видео, QuickLook для файлов, отправка фото и видео из галереи.

**Профиль собеседника или группы**
- шапка с аватаром, статусом и кнопками, сведения (телефон, имя пользователя, «о себе», день рождения), вкладки «Медиа / Файлы / Ссылки / Голосовые / GIF».

**Настройки**
- главный экран как в Telegram 12.0 (карточки, иконки, боты бокового меню вроде «Кошелька»), выход из аккаунта.

**Общее**
- тёмная тема Night с синим акцентом и светлая Day Classic;
- размытие панелей как у Telegram (`NavigationBackgroundNode`);
- переходы между экранами как `NavigationTransitionCoordinator`, свайп назад с любого места экрана.

## Чего пока нет

Просмотр историй, поиск, архив, контакты, экраны внутри настроек, редактирование профиля, звонки, пуш‑уведомления, секретные чаты, WEBM‑стикеры (показывается только превью). Код ни разу не проходил ревью и тесты на разных устройствах — считайте его ранней альфой.

---

## Сборка

### Что нужно

- Mac с Xcode 26 или новее (проект собирается Xcode 27.1);
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`;
- iPhone с iOS 17 или новее (или симулятор);
- **свои** `api_id` и `api_hash` от Telegram.

### 1. Получите ключи API

1. Откройте [my.telegram.org](https://my.telegram.org) и войдите по номеру телефона.
2. Раздел **API development tools** → создайте приложение (название и короткое имя — любые).
3. Скопируйте `api_id` (число) и `api_hash` (строка из 32 символов).

Ключи привязаны к вашему аккаунту. **Не публикуйте их и не используйте чужие.**

### 2. Положите ключи в проект

```sh
cp Secrets.example.swift Oldgram/Core/Secrets.swift
```

и впишите свои значения в `Oldgram/Core/Secrets.swift`:

```swift
enum Secrets {
    static let apiId = 0          // ваш api_id — число
    static let apiHash = ""       // ваш api_hash — 32 символа
}
```

Этот файл указан в `.gitignore` и в репозиторий не попадает. Без него проект не соберётся (ошибка `cannot find 'Secrets' in scope`) — так и задумано.

### 3. Защита от случайного коммита ключей (рекомендуется)

```sh
./scripts/install-hooks.sh
```

Ставит pre‑commit хук, который не даст закоммитить `Secrets.swift` и строки, похожие на `api_hash`.

### 4. Сгенерируйте проект и соберите

```sh
xcodegen generate
open Oldgram.xcodeproj
```

Файла `Oldgram.xcodeproj` в репозитории нет — он генерируется из `project.yml`. Пакеты Swift (TDLibKit, Lottie, Opus) Xcode скачает сам при первом открытии; TDLib идёт готовым бинарником, компилировать её не нужно.

Чтобы запустить на своём iPhone, в `project.yml` замените `DEVELOPMENT_TEAM` на свой Team ID и `PRODUCT_BUNDLE_IDENTIFIER` на свой идентификатор (или поменяйте их в Xcode → Signing & Capabilities), затем снова выполните `xcodegen generate`.

Из командной строки, под симулятор:

```sh
xcodebuild -project Oldgram.xcodeproj -scheme Oldgram \
  -destination 'generic/platform=iOS Simulator' ARCHS=arm64 build
```

---

## Как устроен проект

```
Oldgram/
├── App/            точка входа, Info.plist, bridging header для nanosvg
├── Core/           TelegramService (клиент TDLib, обработка обновлений), ChatStore (список чатов,
│                   пользователи, истории), ChatHistory, FileCenter (скачивание файлов),
│                   CustomEmojiStore (премиум‑эмодзи), ReactionAssets (анимации реакций)
├── Features/
│   ├── Auth/       экраны входа
│   ├── ChatList/   список чатов, шапка с историями и папками
│   ├── Chat/       экран чата на UIKit: перевёрнутая UITableView, раскладка и ячейки сообщений,
│   │               меню, медиа, голосовые, обои
│   ├── Profile/    профиль собеседника / группы
│   ├── Settings/   «Настройки»
│   └── Main/       корень: таббар, стек экранов, шапка чата
├── UI/             тема (цвета Telegram), навбар, таббар, размытие, навигация с переходами Telegram
├── Vendor/nanosvg/ разбор SVG для узора обоев
└── Assets.xcassets иконки из Telegram‑iOS
```

- **SwiftUI** — списки, профиль, настройки, вход; **UIKit** — экран чата (ради скорости прокрутки и точной раскладки пузырей) и навигация.
- Все запросы к Telegram идут через TDLib (`TelegramService`), обновления (`updateNewMessage`, `updateUserStatus` и т. д.) расходятся по `ChatStore` и открытым чатам.
- В комментариях к коду указано, из какого файла Telegram‑iOS взяты метрики (например, `ChatListNavigationBar`, `PeerInfoHeaderNode`, `ContextGesture`) — так проще сверять.

## Правила Telegram для сторонних клиентов

Если будете публиковать свою сборку, соблюдайте [условия Telegram API](https://core.telegram.org/api/terms):

- используйте свои `api_id` / `api_hash`;
- не называйте приложение «Telegram» и не используйте логотип Telegram (бумажный самолётик в синем круге);
- публикуйте свой код — этого требует лицензия;
- берегите данные пользователей ([рекомендации по безопасности](https://core.telegram.org/mtproto/security_guidelines)).

## Лицензия

Код Oldgram распространяется по лицензии **GNU GPL v3** — см. [LICENSE](LICENSE).

Иконки в `Oldgram/Assets.xcassets` взяты из [Telegram‑iOS](https://github.com/TelegramMessenger/Telegram-iOS) и остаются под лицензией этого проекта. Лицензии зависимостей — в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## English summary

Oldgram is an unofficial iOS Telegram client whose UI recreates Telegram‑iOS **release‑12.0** (September 2025, the last version before Liquid Glass). Networking, encryption and storage are handled by the official [TDLib](https://core.telegram.org/tdlib) via [TDLibKit](https://github.com/Swiftgram/TDLibKit); the interface is written from scratch in SwiftUI and UIKit.

**Build:** install XcodeGen, get your own `api_id`/`api_hash` at [my.telegram.org](https://my.telegram.org), copy `Secrets.example.swift` to `Oldgram/Core/Secrets.swift` and fill it in (the file is git‑ignored), optionally run `./scripts/install-hooks.sh`, then `xcodegen generate` and open `Oldgram.xcodeproj`. Requires Xcode 26+ and iOS 17+.

Early alpha, not affiliated with Telegram. Licensed under GPL‑3.0.
