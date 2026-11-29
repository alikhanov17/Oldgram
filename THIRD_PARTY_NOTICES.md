# Сторонний код и ресурсы

| Что | Где используется | Лицензия |
|---|---|---|
| [TDLib](https://github.com/tdlib/td) | клиент Telegram (сеть, шифрование, база) — внутри TDLibFramework | Boost Software License 1.0 |
| [TDLibFramework](https://github.com/Swiftgram/TDLibFramework) | готовая сборка TDLib для iOS | MIT |
| [TDLibKit](https://github.com/Swiftgram/TDLibKit) | Swift‑обёртка TDLib | MIT |
| [lottie-spm](https://github.com/airbnb/lottie-spm) | анимированные стикеры, реакции, эмодзи‑статусы (TGS) | Apache License 2.0 |
| [swift-opus](https://github.com/alta/swift-opus) | декодирование голосовых (Opus) | BSD 3‑Clause (Opus — BSD) |
| [nanosvg](https://github.com/memononen/nanosvg) | разбор SVG узора обоев (`Oldgram/Vendor/nanosvg`, без изменений) | zlib ([LICENSE.txt](Oldgram/Vendor/nanosvg/LICENSE.txt)) |
| Иконки [Telegram‑iOS](https://github.com/TelegramMessenger/Telegram-iOS) | `Oldgram/Assets.xcassets` (таббар, меню, настройки, профиль) | лицензия Telegram‑iOS (GPL) |

Узор обоев, анимации реакций, стикеры и премиум‑эмодзи в репозиторий не входят — приложение загружает их с серверов Telegram через TDLib во время работы.

«Telegram» и логотип Telegram — товарные знаки Telegram FZ‑LLC. Oldgram с ними не связан.
