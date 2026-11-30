// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchLyricsProviderStrings {
    let provider: String
    let betterLyricsHint: String
    let unisonHint: String
    let source: String
    let submittedBy: String
    let accessRequired: String
}

extension FeatureStrings {
    static func notchLyricsProviders(_ language: AppLanguage) -> NotchLyricsProviderStrings {
        switch language {
        case .enUS: return .init(
            provider: "Lyrics provider",
            betterLyricsHint: "While lyrics are open, send the song title, artist, album and duration to api.betterlyrics.org. Only publicly cached lyrics are available without an API key.",
            unisonHint: "While lyrics are open, send the song title, artist, album and duration to unison.betterlyrics.org. Lyrics are contributed by the community.",
            source: "Lyrics from %@",
            submittedBy: "Submitted by %@",
            accessRequired: "Better Lyrics requires an API key for this uncached request. Try Unison, LRCLIB or import a lyric file.")
        case .ptBR: return .init(
            provider: "Fonte das letras",
            betterLyricsHint: "Com as letras abertas, envia título, artista, álbum e duração para api.betterlyrics.org. Sem uma chave de API, apenas letras em cache público estão disponíveis.",
            unisonHint: "Com as letras abertas, envia título, artista, álbum e duração para unison.betterlyrics.org. As letras são contribuídas pela comunidade.",
            source: "Letras de %@",
            submittedBy: "Enviado por %@",
            accessRequired: "O Better Lyrics exige uma chave de API para esta consulta sem cache. Tente Unison, LRCLIB ou importe um arquivo.")
        case .es: return .init(
            provider: "Proveedor de letras",
            betterLyricsHint: "Con las letras abiertas, envía título, artista, álbum y duración a api.betterlyrics.org. Sin clave de API solo se ofrecen letras en caché pública.",
            unisonHint: "Con las letras abiertas, envía título, artista, álbum y duración a unison.betterlyrics.org. La comunidad aporta las letras.",
            source: "Letras de %@",
            submittedBy: "Enviado por %@",
            accessRequired: "Better Lyrics requiere una clave de API para esta consulta sin caché. Prueba Unison, LRCLIB o importa un archivo.")
        case .sk: return .init(
            provider: "Poskytovateľ textov",
            betterLyricsHint: "Pri otvorených textoch posiela názov, interpreta, album a dĺžku na api.betterlyrics.org. Bez kľúča API sú dostupné len verejne uložené texty.",
            unisonHint: "Pri otvorených textoch posiela názov, interpreta, album a dĺžku na unison.betterlyrics.org. Texty pridáva komunita.",
            source: "Texty z %@",
            submittedBy: "Pridal %@",
            accessRequired: "Better Lyrics vyžaduje kľúč API pre túto požiadavku mimo vyrovnávacej pamäte. Skúste Unison, LRCLIB alebo import súboru.")
        case .de: return .init(
            provider: "Liedtextanbieter",
            betterLyricsHint: "Bei geöffneten Liedtexten werden Titel, Interpret, Album und Dauer an api.betterlyrics.org gesendet. Ohne API-Schlüssel sind nur öffentlich zwischengespeicherte Texte verfügbar.",
            unisonHint: "Bei geöffneten Liedtexten werden Titel, Interpret, Album und Dauer an unison.betterlyrics.org gesendet. Die Texte stammen aus der Community.",
            source: "Liedtexte von %@",
            submittedBy: "Eingereicht von %@",
            accessRequired: "Better Lyrics benötigt für diese nicht zwischengespeicherte Anfrage einen API-Schlüssel. Verwende Unison, LRCLIB oder importiere eine Datei.")
        case .fr: return .init(
            provider: "Fournisseur de paroles",
            betterLyricsHint: "Lorsque les paroles sont ouvertes, envoie le titre, l’artiste, l’album et la durée à api.betterlyrics.org. Sans clé API, seules les paroles en cache public sont disponibles.",
            unisonHint: "Lorsque les paroles sont ouvertes, envoie le titre, l’artiste, l’album et la durée à unison.betterlyrics.org. Les paroles sont fournies par la communauté.",
            source: "Paroles de %@",
            submittedBy: "Proposé par %@",
            accessRequired: "Better Lyrics exige une clé API pour cette requête sans cache. Essayez Unison, LRCLIB ou importez un fichier.")
        case .it: return .init(
            provider: "Fonte dei testi",
            betterLyricsHint: "Quando i testi sono aperti, invia titolo, artista, album e durata ad api.betterlyrics.org. Senza chiave API sono disponibili solo testi nella cache pubblica.",
            unisonHint: "Quando i testi sono aperti, invia titolo, artista, album e durata a unison.betterlyrics.org. I testi sono forniti dalla comunità.",
            source: "Testi da %@",
            submittedBy: "Inviato da %@",
            accessRequired: "Better Lyrics richiede una chiave API per questa richiesta non in cache. Prova Unison, LRCLIB o importa un file.")
        case .ru: return .init(
            provider: "Источник текстов",
            betterLyricsHint: "При открытых текстах отправляет название, исполнителя, альбом и длительность на api.betterlyrics.org. Без ключа API доступны только тексты из публичного кеша.",
            unisonHint: "При открытых текстах отправляет название, исполнителя, альбом и длительность на unison.betterlyrics.org. Тексты добавляет сообщество.",
            source: "Тексты от %@",
            submittedBy: "Добавил %@",
            accessRequired: "Для этого запроса вне кеша Better Lyrics нужен ключ API. Попробуйте Unison, LRCLIB или импорт файла.")
        case .tr: return .init(
            provider: "Şarkı sözü kaynağı",
            betterLyricsHint: "Sözler açıkken şarkı adı, sanatçı, albüm ve süre api.betterlyrics.org adresine gönderilir. API anahtarı olmadan yalnızca herkese açık önbellekteki sözler kullanılabilir.",
            unisonHint: "Sözler açıkken şarkı adı, sanatçı, albüm ve süre unison.betterlyrics.org adresine gönderilir. Sözler topluluk tarafından sağlanır.",
            source: "Söz kaynağı: %@",
            submittedBy: "Gönderen: %@",
            accessRequired: "Better Lyrics bu önbelleksiz istek için API anahtarı istiyor. Unison, LRCLIB veya dosya içe aktarmayı deneyin.")
        case .ja: return .init(
            provider: "歌詞の提供元",
            betterLyricsHint: "歌詞を開いている間、曲名、アーティスト、アルバム、再生時間をapi.betterlyrics.orgに送信します。APIキーなしでは公開キャッシュ内の歌詞のみ利用できます。",
            unisonHint: "歌詞を開いている間、曲名、アーティスト、アルバム、再生時間をunison.betterlyrics.orgに送信します。歌詞はコミュニティから提供されます。",
            source: "歌詞の提供元：%@",
            submittedBy: "投稿者：%@",
            accessRequired: "この未キャッシュのリクエストにはBetter LyricsのAPIキーが必要です。Unison、LRCLIB、またはファイルの読み込みをお試しください。")
        case .ko: return .init(
            provider: "가사 제공자",
            betterLyricsHint: "가사가 열려 있을 때 곡 제목, 아티스트, 앨범, 재생 시간을 api.betterlyrics.org로 보냅니다. API 키 없이는 공개 캐시에 있는 가사만 사용할 수 있습니다.",
            unisonHint: "가사가 열려 있을 때 곡 제목, 아티스트, 앨범, 재생 시간을 unison.betterlyrics.org로 보냅니다. 가사는 커뮤니티가 제공합니다.",
            source: "가사 제공: %@",
            submittedBy: "제출자: %@",
            accessRequired: "Better Lyrics에 캐시되지 않은 이 요청에는 API 키가 필요합니다. Unison, LRCLIB 또는 파일 가져오기를 사용하세요.")
        case .uk: return .init(
            provider: "Джерело текстів",
            betterLyricsHint: "Коли тексти відкриті, надсилає назву, виконавця, альбом і тривалість на api.betterlyrics.org. Без ключа API доступні лише тексти з публічного кешу.",
            unisonHint: "Коли тексти відкриті, надсилає назву, виконавця, альбом і тривалість на unison.betterlyrics.org. Тексти додає спільнота.",
            source: "Тексти від %@",
            submittedBy: "Додав %@",
            accessRequired: "Для цього запиту поза кешем Better Lyrics потрібен ключ API. Спробуйте Unison, LRCLIB або імпорт файлу.")
        case .zhHans: return .init(
            provider: "歌词提供商",
            betterLyricsHint: "歌词打开时，将歌曲名称、艺人、专辑和时长发送至 api.betterlyrics.org。没有 API 密钥时，只能获取公开缓存的歌词。",
            unisonHint: "歌词打开时，将歌曲名称、艺人、专辑和时长发送至 unison.betterlyrics.org。歌词由社区提供。",
            source: "歌词来自 %@",
            submittedBy: "提交者：%@",
            accessRequired: "Better Lyrics 的此项未缓存请求需要 API 密钥。请尝试 Unison、LRCLIB 或导入文件。")
        case .zhTW: return .init(
            provider: "歌詞提供者",
            betterLyricsHint: "歌詞開啟時，將歌曲名稱、演出者、專輯和長度傳送至 api.betterlyrics.org。沒有 API 金鑰時，只能取得公開快取的歌詞。",
            unisonHint: "歌詞開啟時，將歌曲名稱、演出者、專輯和長度傳送至 unison.betterlyrics.org。歌詞由社群提供。",
            source: "歌詞來自 %@",
            submittedBy: "提交者：%@",
            accessRequired: "Better Lyrics 的此項未快取請求需要 API 金鑰。請嘗試 Unison、LRCLIB 或匯入檔案。")
        case .zhHK: return .init(
            provider: "歌詞供應商",
            betterLyricsHint: "歌詞開啟時，將歌曲名稱、演出者、專輯和長度傳送至 api.betterlyrics.org。沒有 API 金鑰時，只能取得公開快取的歌詞。",
            unisonHint: "歌詞開啟時，將歌曲名稱、演出者、專輯和長度傳送至 unison.betterlyrics.org。歌詞由社群提供。",
            source: "歌詞來自 %@",
            submittedBy: "提交者：%@",
            accessRequired: "Better Lyrics 的此項未快取要求需要 API 金鑰。請嘗試 Unison、LRCLIB 或匯入檔案。")
        }
    }
}
