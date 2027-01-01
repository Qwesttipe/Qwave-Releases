import Foundation

// Keep provider and OS error identities unchanged. Translate Qwave's own explanations.
private let russianMessages: [String: String] = [
    "Bad address": "Неверный адрес",
    "Google sent an unreadable answer.": "Не удалось прочитать ответ Google.",
    "Last.fm sent an unreadable answer.": "Не удалось прочитать ответ Last.fm.",
    "No songs were found in this file. It should be a CSV or M3U playlist.": "В файле нет треков. Выберите плейлист CSV или M3U.",
    "No such album": "Альбом не найден",
    "No such artist": "Исполнитель не найден",
    "No such playlist": "Плейлист не найден",
    "None of these songs could be found on YouTube Music.": "Ни один трек не найден в YouTube Music.",
    "Paste your ListenBrainz token first.": "Сначала укажите токен ListenBrainz.",
    "Please start the Last.fm sign-in again.": "Запустите вход в Last.fm ещё раз.",
    "Qwave can't hear anything. Allow the microphone in the Settings app.": "Нет звука. Разрешите Qwave использовать микрофон в настройках iPhone.",
    "Spotify changed something LastWave relies on.": "Формат данных Spotify изменился.",
    "Spotify didn't answer the sign-in. Try again in a moment.": "Spotify не ответил на запрос входа. Попробуйте позже.",
    "Spotify doesn't accept this login. Sign in again and use the new cookie.": "Spotify отклонил вход. Войдите снова и обновите данные сеанса.",
    "Spotify doesn't show this playlist to you.": "Этот плейлист недоступен в Spotify.",
    "Spotify sent an unreadable answer.": "Не удалось прочитать ответ Spotify.",
    "That doesn't look like a Last.fm API key.": "Неверный формат ключа API Last.fm.",
    "That doesn't look like a Last.fm shared secret.": "Неверный формат общего секрета Last.fm.",
    "That is not a link to a playlist on Spotify, Apple Music or YouTube.": "Нужна ссылка на плейлист Spotify, Apple Music или YouTube.",
    "That link doesn't lead to a playlist.": "Эта ссылка не ведёт на плейлист.",
    "The addon sent a song that can't be read.": "Не удалось прочитать трек из дополнения.",
    "The addon sent no usable key for this song.": "Дополнение не предоставило подходящий ключ для трека.",
    "The list of headphones can't be read.": "Не удалось прочитать список наушников.",
    "The login can't be saved until this device has been unlocked.": "Для сохранения данных входа разблокируйте устройство.",
    "The login works, but it couldn't be saved on this device.": "Вход выполнен, но сохранить сеанс на устройстве не удалось.",
    "The server can't send parts of a song.": "Сервер не поддерживает передачу трека по частям.",
    "The server didn't say how long the song is.": "Сервер не указал длительность трека.",
    "The server sent a file that can't be played.": "Сервер прислал файл, который нельзя воспроизвести.",
    "The server sent an unreadable answer.": "Не удалось прочитать ответ сервера.",
    "The server sent no usable answer.": "Нет подходящего ответа сервера.",
    "The server sent the wrong part of the file.": "Сервер прислал другой фрагмент файла.",
    "The server sent the wrong part of the song.": "Сервер прислал другой фрагмент трека.",
    "The song could not be decrypted.": "Не удалось расшифровать трек.",
    "The sp_dc cookie is missing. Copy its value from a signed-in Spotify page.": "Отсутствуют данные входа Spotify.",
    "There is no microphone.": "Микрофон недоступен.",
    "There is no profile for these headphones.": "Профиль этих наушников не найден.",
    "There is no video for this song.": "У этого трека нет клипа.",
    "These cookies are not from a signed-in YouTube Music page.": "Нет активного сеанса YouTube Music.",
    "These lyrics are already in this language.": "Текст уже на этом языке.",
    "This album is not available.": "Альбом недоступен.",
    "This artist is not available.": "Исполнитель недоступен.",
    "This file can't be decoded.": "Не удалось декодировать файл.",
    "This file has no readable text in it.": "В этом файле нет читаемого текста.",
    "This file has no sound.": "В файле нет звука.",
    "This file is too big to be a playlist.": "Слишком большой файл плейлиста.",
    "This mix is not available.": "Микс недоступен.",
    "This playlist is not available.": "Плейлист недоступен.",
    "This playlist is private or no longer there.": "Плейлист закрыт или удалён.",
    "This playlist is private, empty or no longer there.": "Плейлист закрыт, пуст или удалён.",
    "This podcast is not available.": "Подкаст недоступен.",
    "This profile can't be read.": "Не удалось прочитать профиль.",
    "This song can't be played.": "Не удалось воспроизвести трек.",
    "This song is not on YouTube.": "Этого трека нет на YouTube.",
    "This song is only offered as a live stream, which can't be downloaded.": "Этот трек доступен только в прямом эфире.",
    "This song is too long to play as Opus.": "Трек слишком длинный для воспроизведения в формате Opus.",
    "This song uses a kind of protection the app can't open.": "Приложение не поддерживает защиту этого трека.",
    "This stream can't be read.": "Не удалось прочитать поток.",
    "This video is not on YouTube.": "Этого видео нет на YouTube.",
    "YouTube Music didn't accept the change.": "YouTube Music отклонил изменение.",
    "YouTube Music didn't create the playlist.": "YouTube Music не создал плейлист.",
    "YouTube Music doesn't accept this login. Sign in again and use the new cookies.": "YouTube Music отклонил вход. Войдите снова и обновите данные сеанса.",
    "YouTube Music doesn't take plays of this song.": "YouTube Music не учитывает прослушивания этого трека.",
    "YouTube Music sent an empty home page.": "YouTube Music вернул пустую главную страницу.",
    "YouTube Music sent no podcasts.": "YouTube Music не вернул подкасты.",
    "YouTube Music sent only a part of this playlist.": "YouTube Music вернул только часть плейлиста.",
    "YouTube did not accept the proof.": "YouTube отклонил подтверждение.",
    "YouTube refused to send this song.": "YouTube отказал в доступе к треку.",
    "YouTube stopped sending this song.": "YouTube прервал передачу трека.",
    "YouTube wants proof that this is not a bot.": "YouTube запрашивает подтверждение, что вы человек.",
    "YouTube's player could not be read.": "Не удалось прочитать данные плеера YouTube."
]

func localizedServiceMessage(_ source: String) -> String {
    guard QwaveLanguage.current == .ru else { return source }
    if let translation = russianMessages[source] { return translation }
    for service in ["Spotify", "YouTube Music", "Last.fm", "ListenBrainz"] {
        if source == "\(service) isn't connected." { return "\(service) не подключён." }
        if source.hasPrefix("Your \(service) login has expired.") {
            return "Сеанс \(service) истёк. Войдите снова в настройках аккаунтов."
        }
    }
    if source.hasPrefix("Spotify stopped after ") {
        let counts = source.split(separator: " ").compactMap { Int($0) }
        if counts.count == 2 { return "Spotify вернул \(counts[0]) из \(counts[1]) треков. Попробуйте позже." }
    }
    return source
}

func displayError(_ error: any Error) -> String {
    if let urlError = error as? URLError {
        switch urlError.code {
        case .notConnectedToInternet:
            return L("No internet connection.", "Нет подключения к интернету.")
        case .timedOut:
            return L("The request timed out. Try again.", "Время ожидания истекло. Попробуйте ещё раз.")
        case .cancelled: return L("Canceled.", "Отменено.")
        default:
            return L("Connection error (\(urlError.errorCode)). Try again.", "Ошибка соединения (\(urlError.errorCode)). Попробуйте ещё раз.")
        }
    }
    return localizedServiceMessage(error.localizedDescription)
}
