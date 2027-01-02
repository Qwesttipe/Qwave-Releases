# Qwave для iPhone

**[Установка и обновление через iloader](docs/INSTALL.md)** · **[Скачать Qwave для iPhone](https://github.com/Qwesttipe/Qwave-Releases/releases/latest/download/Qwave.ipa)** · [Руководство в PDF](docs/Qwave-iPhone.pdf)

Qwave — музыкальный плеер с русским и английским интерфейсом для **iOS 17 и новее**. Для скачивания приложения не нужен аккаунт GitHub. Для воспроизведения нужен интернет.

## Установка и обновление через iloader

1. На ПК установите [iTunes](https://apps.microsoft.com/detail/9pb2mz1zmb1s) и [iloader для Windows](https://github.com/nab138/iloader/releases/latest). Скачайте **[Qwave.ipa](https://github.com/Qwesttipe/Qwave-Releases/releases/latest/download/Qwave.ipa)** на компьютер.
2. Подключите разблокированный iPhone по USB и подтвердите доверие к ПК. Войдите в iloader со своим аккаунтом Apple и выберите iPhone.
3. Нажмите **«Установщики» → «Импорт IPA» (Import IPA)**, выберите файл и дождитесь установки. При первом запуске [подтвердите доверие и включите режим разработчика](docs/INSTALL.md#setup), если iOS попросит.

**[Продление подписи](docs/INSTALL.md#renew).** При бесплатной подписи профиль действует 7 дней. Повторите «Импорт IPA» с тем же файлом и аккаунтом Apple. Для прослушивания компьютер не нужен.

**[Обновление](docs/INSTALL.md#update).** Создайте резервную копию медиатеки в Qwave. Скачайте новый IPA и установите через iloader поверх приложения с тем же аккаунтом. Не удаляйте установленную Qwave.

## Возможности

- Полная имитация функционала Spotify.
- [Перенос плейлистов и подписок Spotify](docs/INSTALL.md#spotify). При повторном импорте можно дополнить существующий плейлист или создать копию.
- Повторный поиск пропущенных песен и ручной выбор записи через меню «…» в плейлисте.
- Сохранение и восстановление медиатеки в JSON.

Музыка поступает из YouTube Music через неофициальную интеграцию. Доступность каталога и отдельных записей может меняться. При переносе из Spotify приложение подбирает соответствия по названиям и исполнителям. Проверяйте версии записей и соблюдайте права на контент.

## Ссылки

- [Свежий выпуск и контрольные суммы](https://github.com/Qwesttipe/Qwave-Releases/releases/latest)
- [Установка и продление подписи](docs/INSTALL.md)
- [Сборка из исходного кода](BUILD.md)

В основе Qwave лежит [LastWave iOS](https://github.com/Clash-Projects/LastWave-iOS). Проект распространяется по [GNU GPLv3](LICENSE) без гарантий. См. [сведения об авторах, изменениях и лицензиях](UPSTREAM_NOTICES.md). Qwave не связан с Apple, Spotify или YouTube.
