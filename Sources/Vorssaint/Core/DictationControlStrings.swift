// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for the live side of Dictation: the floating HUD and the
/// short reasons a dictation ended without text. Kept apart from
/// `DictationStrings` (the Settings page) so each can grow on its own. Same
/// contract as the other feature string structs: memberwise init in
/// declaration order, one static per language, all in this file. A new field
/// needs a value in every language below, or the file does not compile.
struct DictationControlStrings {
    // HUD phases
    let hudListening: String
    let hudTranscribing: String
    let hudCorrecting: String
    let hudInserting: String

    // HUD hints
    let hudReleaseToFinish: String
    let hudPressAgainToFinish: String
    let hudEscapeToCancel: String

    // Why a dictation ended without text
    let errorMicrophoneDenied: String
    let errorSpeechDenied: String
    let errorAccessibilityDenied: String
    let errorNoInputDevice: String
    let errorNoModelSelected: String
    let errorModelMissing: String
    let errorSpeechModelNotInstalled: String
    let errorEngineUnavailable: String
    let errorNothingRecognized: String
    let errorSecureInput: String
    let errorInsertionFailed: String
    let errorCloudNotConfigured: String
    let errorCloudAuthenticationFailed: String
    let errorCloudRateLimited: String
    let errorCloudRequestFailed: String
    let errorGeneric: String
}

extension FeatureStrings {
    static func dictationControl(_ language: AppLanguage) -> DictationControlStrings {
        switch language {
        case .enUS: return .enUS
        case .nl: return .nl
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .ca: return .ca
        case .sk: return .sk
        case .cs: return .cs
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        }
    }
}

extension DictationControlStrings {
    static let enUS = DictationControlStrings(
        hudListening: "Listening…",
        hudTranscribing: "Transcribing…",
        hudCorrecting: "Correcting…",
        hudInserting: "Typing…",
        hudReleaseToFinish: "Release to finish",
        hudPressAgainToFinish: "Press the shortcut again to finish",
        hudEscapeToCancel: "Esc to cancel",
        errorMicrophoneDenied: "Allow microphone access in System Settings",
        errorSpeechDenied: "Allow speech recognition in System Settings",
        errorAccessibilityDenied: "Allow Accessibility in System Settings so the text can be typed",
        errorNoInputDevice: "No microphone available",
        errorNoModelSelected: "Choose a speech model in Dictation settings",
        errorModelMissing: "The speech model is missing. Download it again in Dictation settings",
        errorSpeechModelNotInstalled: "Install the speech model in Dictation settings",
        errorEngineUnavailable: "Speech recognition isn’t ready. Check Dictation settings",
        errorNothingRecognized: "No speech was recognized",
        errorSecureInput: "A password field is active, so nothing was typed",
        errorInsertionFailed: "The text couldn’t be typed into the app",
        errorCloudNotConfigured: "Add a cloud API key in Dictation settings",
        errorCloudAuthenticationFailed: "Cloud authentication failed. Check your API key in Dictation settings",
        errorCloudRateLimited: "Cloud API rate limit or quota reached",
        errorCloudRequestFailed: "Could not reach the cloud dictation service",
        errorGeneric: "Dictation failed")

    static let nl = DictationControlStrings(
        hudListening: "Luisteren…",
        hudTranscribing: "Uitschrijven…",
        hudCorrecting: "Verbeteren…",
        hudInserting: "Typen…",
        hudReleaseToFinish: "Laat los om te stoppen",
        hudPressAgainToFinish: "Druk nog eens op de sneltoets om te stoppen",
        hudEscapeToCancel: "Esc om te annuleren",
        errorMicrophoneDenied: "Geef toegang tot de microfoon in Systeeminstellingen",
        errorSpeechDenied: "Sta spraakherkenning toe in Systeeminstellingen",
        errorAccessibilityDenied: "Sta Toegankelijkheid toe in Systeeminstellingen zodat de tekst getypt kan worden",
        errorNoInputDevice: "Geen microfoon beschikbaar",
        errorNoModelSelected: "Kies een spraakmodel in de instellingen voor Dicteren",
        errorModelMissing: "Het spraakmodel ontbreekt. Download het opnieuw in de instellingen voor Dicteren",
        errorSpeechModelNotInstalled: "Installeer het spraakmodel in de instellingen voor Dicteren",
        errorEngineUnavailable: "Spraakherkenning is niet klaar. Controleer de instellingen voor Dicteren",
        errorNothingRecognized: "Er is geen spraak herkend",
        errorSecureInput: "Er is een wachtwoordveld actief, dus er is niets getypt",
        errorInsertionFailed: "De tekst kon niet in de app worden getypt",
        errorCloudNotConfigured: "Voeg een cloud-API-sleutel toe in de instellingen voor Dicteren",
        errorCloudAuthenticationFailed: "Cloudauthenticatie mislukt. Controleer je API-sleutel in de instellingen voor Dicteren",
        errorCloudRateLimited: "Limiet of quotum voor de cloud-API bereikt",
        errorCloudRequestFailed: "Kan de clouddienst voor dicteren niet bereiken",
        errorGeneric: "Dicteren is mislukt")

    static let ptBR = DictationControlStrings(
        hudListening: "Ouvindo…",
        hudTranscribing: "Transcrevendo…",
        hudCorrecting: "Corrigindo…",
        hudInserting: "Digitando…",
        hudReleaseToFinish: "Solte para terminar",
        hudPressAgainToFinish: "Pressione o atalho de novo para terminar",
        hudEscapeToCancel: "Esc para cancelar",
        errorMicrophoneDenied: "Permita o acesso ao microfone nos Ajustes do Sistema",
        errorSpeechDenied: "Permita o reconhecimento de fala nos Ajustes do Sistema",
        errorAccessibilityDenied: "Permita a Acessibilidade nos Ajustes do Sistema para que o texto possa ser digitado",
        errorNoInputDevice: "Nenhum microfone disponível",
        errorNoModelSelected: "Escolha um modelo de fala nos ajustes de Ditado",
        errorModelMissing: "O modelo de fala está ausente. Baixe-o novamente nos ajustes de Ditado",
        errorSpeechModelNotInstalled: "Instale o modelo de fala nos ajustes de Ditado",
        errorEngineUnavailable: "O reconhecimento de fala não está pronto. Verifique os ajustes de Ditado",
        errorNothingRecognized: "Nenhuma fala foi reconhecida",
        errorSecureInput: "Um campo de senha está ativo, então nada foi digitado",
        errorInsertionFailed: "Não foi possível digitar o texto no app",
        errorCloudNotConfigured: "Adicione uma chave de API na nuvem nos ajustes de Ditado",
        errorCloudAuthenticationFailed: "Falha na autenticação na nuvem. Verifique sua chave de API nos ajustes de Ditado",
        errorCloudRateLimited: "Limite de taxa ou cota da API na nuvem atingido",
        errorCloudRequestFailed: "Não foi possível conectar ao serviço de ditado na nuvem",
        errorGeneric: "O ditado falhou")

    static let tr = DictationControlStrings(
        hudListening: "Dinleniyor…",
        hudTranscribing: "Yazıya dökülüyor…",
        hudCorrecting: "Düzeltiliyor…",
        hudInserting: "Yazılıyor…",
        hudReleaseToFinish: "Bitirmek için bırakın",
        hudPressAgainToFinish: "Bitirmek için kısayola yeniden basın",
        hudEscapeToCancel: "İptal için Esc",
        errorMicrophoneDenied: "Sistem Ayarları’nda mikrofon erişimine izin verin",
        errorSpeechDenied: "Sistem Ayarları’nda konuşma tanımaya izin verin",
        errorAccessibilityDenied: "Metnin yazılabilmesi için Sistem Ayarları’nda Erişilebilirlik’e izin verin",
        errorNoInputDevice: "Kullanılabilir mikrofon yok",
        errorNoModelSelected: "Dikte ayarlarında bir konuşma modeli seçin",
        errorModelMissing: "Konuşma modeli eksik. Dikte ayarlarından yeniden indirin",
        errorSpeechModelNotInstalled: "Konuşma modelini Dikte ayarlarından yükleyin",
        errorEngineUnavailable: "Konuşma tanıma hazır değil. Dikte ayarlarını kontrol edin",
        errorNothingRecognized: "Konuşma tanınmadı",
        errorSecureInput: "Bir parola alanı etkin, bu yüzden hiçbir şey yazılmadı",
        errorInsertionFailed: "Metin uygulamaya yazılamadı",
        errorCloudNotConfigured: "Dikte ayarlarında bir bulut API anahtarı ekleyin",
        errorCloudAuthenticationFailed: "Bulut kimlik doğrulaması başarısız oldu. Dikte ayarlarında API anahtarınızı kontrol edin",
        errorCloudRateLimited: "Bulut API istek sınırı veya kota doldu",
        errorCloudRequestFailed: "Bulut dikte hizmetine ulaşılamadı",
        errorGeneric: "Dikte başarısız oldu")

    static let ru = DictationControlStrings(
        hudListening: "Слушаю…",
        hudTranscribing: "Распознавание…",
        hudCorrecting: "Исправление…",
        hudInserting: "Ввод…",
        hudReleaseToFinish: "Отпустите, чтобы закончить",
        hudPressAgainToFinish: "Нажмите сочетание клавиш ещё раз, чтобы закончить",
        hudEscapeToCancel: "Esc для отмены",
        errorMicrophoneDenied: "Разрешите доступ к микрофону в Системных настройках",
        errorSpeechDenied: "Разрешите распознавание речи в Системных настройках",
        errorAccessibilityDenied: "Разрешите Универсальный доступ в Системных настройках, чтобы текст можно было ввести",
        errorNoInputDevice: "Микрофон недоступен",
        errorNoModelSelected: "Выберите речевую модель в настройках диктовки",
        errorModelMissing: "Речевая модель отсутствует. Скачайте её снова в настройках диктовки",
        errorSpeechModelNotInstalled: "Установите речевую модель в настройках диктовки",
        errorEngineUnavailable: "Распознавание речи не готово. Проверьте настройки диктовки",
        errorNothingRecognized: "Речь не распознана",
        errorSecureInput: "Активно поле пароля, поэтому ничего не введено",
        errorInsertionFailed: "Не удалось ввести текст в приложение",
        errorCloudNotConfigured: "Добавьте облачный API-ключ в настройках диктовки",
        errorCloudAuthenticationFailed: "Ошибка авторизации в облаке. Проверьте API-ключ в настройках диктовки",
        errorCloudRateLimited: "Достигнут лимит запросов или квоты облачного API",
        errorCloudRequestFailed: "Не удалось связаться с облачным сервисом диктовки",
        errorGeneric: "Ошибка диктовки")

    static let es = DictationControlStrings(
        hudListening: "Escuchando…",
        hudTranscribing: "Transcribiendo…",
        hudCorrecting: "Corrigiendo…",
        hudInserting: "Escribiendo…",
        hudReleaseToFinish: "Suelta para terminar",
        hudPressAgainToFinish: "Pulsa el atajo otra vez para terminar",
        hudEscapeToCancel: "Esc para cancelar",
        errorMicrophoneDenied: "Permite el acceso al micrófono en Ajustes del Sistema",
        errorSpeechDenied: "Permite el reconocimiento de voz en Ajustes del Sistema",
        errorAccessibilityDenied: "Permite Accesibilidad en Ajustes del Sistema para poder escribir el texto",
        errorNoInputDevice: "No hay ningún micrófono disponible",
        errorNoModelSelected: "Elige un modelo de voz en los ajustes de Dictado",
        errorModelMissing: "Falta el modelo de voz. Descárgalo de nuevo en los ajustes de Dictado",
        errorSpeechModelNotInstalled: "Instala el modelo de voz en los ajustes de Dictado",
        errorEngineUnavailable: "El reconocimiento de voz no está listo. Revisa los ajustes de Dictado",
        errorNothingRecognized: "No se ha reconocido ninguna voz",
        errorSecureInput: "Hay un campo de contraseña activo, así que no se ha escrito nada",
        errorInsertionFailed: "No se ha podido escribir el texto en la app",
        errorCloudNotConfigured: "Añade una clave de API en la nube en los ajustes de Dictado",
        errorCloudAuthenticationFailed: "Error de autenticación en la nube. Revisa tu clave de API en los ajustes de Dictado",
        errorCloudRateLimited: "Se ha alcanzado el límite o la cuota de la API en la nube",
        errorCloudRequestFailed: "No se ha podido conectar con el servicio de dictado en la nube",
        errorGeneric: "El dictado ha fallado")

    static let ca = DictationControlStrings(
        hudListening: "Escoltant…",
        hudTranscribing: "Transcrivint…",
        hudCorrecting: "Corregint…",
        hudInserting: "Escrivint…",
        hudReleaseToFinish: "Deixa anar per acabar",
        hudPressAgainToFinish: "Torna a prémer la drecera per acabar",
        hudEscapeToCancel: "Esc per cancel·lar",
        errorMicrophoneDenied: "Permet l’accés al micròfon a Configuració del Sistema",
        errorSpeechDenied: "Permet el reconeixement de veu a Configuració del Sistema",
        errorAccessibilityDenied: "Permet Accessibilitat a Configuració del Sistema perquè es pugui escriure el text",
        errorNoInputDevice: "No hi ha cap micròfon disponible",
        errorNoModelSelected: "Tria un model de veu als ajustos de Dictat",
        errorModelMissing: "Falta el model de veu. Torna’l a descarregar als ajustos de Dictat",
        errorSpeechModelNotInstalled: "Instal·la el model de veu als ajustos de Dictat",
        errorEngineUnavailable: "El reconeixement de veu no està a punt. Revisa els ajustos de Dictat",
        errorNothingRecognized: "No s’ha reconegut cap veu",
        errorSecureInput: "Hi ha un camp de contrasenya actiu, així que no s’ha escrit res",
        errorInsertionFailed: "No s’ha pogut escriure el text a l’app",
        errorCloudNotConfigured: "Afegeix una clau d’API al núvol als ajustos de Dictat",
        errorCloudAuthenticationFailed: "Ha fallat l’autenticació al núvol. Revisa la clau d’API als ajustos de Dictat",
        errorCloudRateLimited: "S’ha arribat al límit o quota de l’API al núvol",
        errorCloudRequestFailed: "No s’ha pogut contactar amb el servei de dictat al núvol",
        errorGeneric: "El dictat ha fallat")

    static let sk = DictationControlStrings(
        hudListening: "Počúvam…",
        hudTranscribing: "Prepisujem…",
        hudCorrecting: "Opravujem…",
        hudInserting: "Píšem…",
        hudReleaseToFinish: "Pustite na dokončenie",
        hudPressAgainToFinish: "Na dokončenie znova stlačte skratku",
        hudEscapeToCancel: "Esc na zrušenie",
        errorMicrophoneDenied: "Povoľte prístup k mikrofónu v Systémových nastaveniach",
        errorSpeechDenied: "Povoľte rozpoznávanie reči v Systémových nastaveniach",
        errorAccessibilityDenied: "Povoľte Prístupnosť v Systémových nastaveniach, aby sa dal text napísať",
        errorNoInputDevice: "Nie je dostupný žiadny mikrofón",
        errorNoModelSelected: "Vyberte rečový model v nastaveniach diktovania",
        errorModelMissing: "Rečový model chýba. Stiahnite si ho znova v nastaveniach diktovania",
        errorSpeechModelNotInstalled: "Nainštalujte rečový model v nastaveniach diktovania",
        errorEngineUnavailable: "Rozpoznávanie reči nie je pripravené. Skontrolujte nastavenia diktovania",
        errorNothingRecognized: "Nebola rozpoznaná žiadna reč",
        errorSecureInput: "Je aktívne pole na heslo, preto sa nič nenapísalo",
        errorInsertionFailed: "Text sa nepodarilo napísať do aplikácie",
        errorCloudNotConfigured: "Pridajte cloudový API kľúč v nastaveniach diktovania",
        errorCloudAuthenticationFailed: "Overenie v cloude zlyhalo. Skontrolujte API kľúč v nastaveniach diktovania",
        errorCloudRateLimited: "Bol dosiahnutý limit alebo kvóta cloudového API",
        errorCloudRequestFailed: "Nepodarilo sa spojiť s cloudovou službou diktovania",
        errorGeneric: "Diktovanie zlyhalo")

    static let cs = DictationControlStrings(
        hudListening: "Poslouchám…",
        hudTranscribing: "Přepisuji…",
        hudCorrecting: "Opravuji…",
        hudInserting: "Píšu…",
        hudReleaseToFinish: "Pusťte pro dokončení",
        hudPressAgainToFinish: "Pro dokončení znovu stiskněte zkratku",
        hudEscapeToCancel: "Esc pro zrušení",
        errorMicrophoneDenied: "Povolte přístup k mikrofonu v Nastavení systému",
        errorSpeechDenied: "Povolte rozpoznávání řeči v Nastavení systému",
        errorAccessibilityDenied: "Povolte Zpřístupnění v Nastavení systému, aby šlo text napsat",
        errorNoInputDevice: "Není dostupný žádný mikrofon",
        errorNoModelSelected: "Vyberte řečový model v nastavení diktování",
        errorModelMissing: "Řečový model chybí. Stáhněte si ho znovu v nastavení diktování",
        errorSpeechModelNotInstalled: "Nainstalujte řečový model v nastavení diktování",
        errorEngineUnavailable: "Rozpoznávání řeči není připravené. Zkontrolujte nastavení diktování",
        errorNothingRecognized: "Nebyla rozpoznána žádná řeč",
        errorSecureInput: "Je aktivní pole pro heslo, proto se nic nenapsalo",
        errorInsertionFailed: "Text se nepodařilo napsat do aplikace",
        errorCloudNotConfigured: "Přidejte cloudový klíč API v nastavení diktování",
        errorCloudAuthenticationFailed: "Ověření v cloudu selhalo. Zkontrolujte klíč API v nastavení diktování",
        errorCloudRateLimited: "Byl dosažen limit nebo kvóta cloudového API",
        errorCloudRequestFailed: "Nepodařilo se spojit s cloudovou službou diktování",
        errorGeneric: "Diktování selhalo")

    static let de = DictationControlStrings(
        hudListening: "Hört zu…",
        hudTranscribing: "Transkribiert…",
        hudCorrecting: "Korrigiert…",
        hudInserting: "Tippt…",
        hudReleaseToFinish: "Loslassen zum Beenden",
        hudPressAgainToFinish: "Kurzbefehl erneut drücken zum Beenden",
        hudEscapeToCancel: "Esc zum Abbrechen",
        errorMicrophoneDenied: "Erlaube den Mikrofonzugriff in den Systemeinstellungen",
        errorSpeechDenied: "Erlaube die Spracherkennung in den Systemeinstellungen",
        errorAccessibilityDenied: "Erlaube Bedienungshilfen in den Systemeinstellungen, damit der Text getippt werden kann",
        errorNoInputDevice: "Kein Mikrofon verfügbar",
        errorNoModelSelected: "Wähle in den Diktat-Einstellungen ein Sprachmodell aus",
        errorModelMissing: "Das Sprachmodell fehlt. Lade es in den Diktat-Einstellungen erneut herunter",
        errorSpeechModelNotInstalled: "Installiere das Sprachmodell in den Einstellungen für Diktieren",
        errorEngineUnavailable: "Die Spracherkennung ist nicht bereit. Prüfe die Einstellungen für Diktieren",
        errorNothingRecognized: "Es wurde keine Sprache erkannt",
        errorSecureInput: "Ein Passwortfeld ist aktiv, daher wurde nichts getippt",
        errorInsertionFailed: "Der Text konnte nicht in die App getippt werden",
        errorCloudNotConfigured: "Füge in den Diktat-Einstellungen einen Cloud-API-Schlüssel hinzu",
        errorCloudAuthenticationFailed: "Cloud-Authentifizierung fehlgeschlagen. Prüfe den API-Schlüssel in den Diktat-Einstellungen",
        errorCloudRateLimited: "Limit oder Kontingent der Cloud-API erreicht",
        errorCloudRequestFailed: "Der Cloud-Diktatdienst konnte nicht erreicht werden",
        errorGeneric: "Diktieren fehlgeschlagen")

    static let fr = DictationControlStrings(
        hudListening: "Écoute…",
        hudTranscribing: "Transcription…",
        hudCorrecting: "Correction…",
        hudInserting: "Saisie…",
        hudReleaseToFinish: "Relâchez pour terminer",
        hudPressAgainToFinish: "Appuyez à nouveau sur le raccourci pour terminer",
        hudEscapeToCancel: "Échap pour annuler",
        errorMicrophoneDenied: "Autorisez l’accès au micro dans Réglages Système",
        errorSpeechDenied: "Autorisez la reconnaissance vocale dans Réglages Système",
        errorAccessibilityDenied: "Autorisez Accessibilité dans Réglages Système pour que le texte puisse être saisi",
        errorNoInputDevice: "Aucun micro disponible",
        errorNoModelSelected: "Choisissez un modèle vocal dans les réglages de Dictée",
        errorModelMissing: "Le modèle vocal est introuvable. Téléchargez-le à nouveau dans les réglages de Dictée",
        errorSpeechModelNotInstalled: "Installez le modèle vocal dans les réglages de Dictée",
        errorEngineUnavailable: "La reconnaissance vocale n’est pas prête. Vérifiez les réglages de Dictée",
        errorNothingRecognized: "Aucune parole reconnue",
        errorSecureInput: "Un champ de mot de passe est actif, rien n’a donc été saisi",
        errorInsertionFailed: "Impossible de saisir le texte dans l’app",
        errorCloudNotConfigured: "Ajoutez une clé API cloud dans les réglages de Dictée",
        errorCloudAuthenticationFailed: "Échec de l’authentification cloud. Vérifiez votre clé API dans les réglages de Dictée",
        errorCloudRateLimited: "Limite ou quota de l’API cloud atteint",
        errorCloudRequestFailed: "Impossible de joindre le service de dictée cloud",
        errorGeneric: "La dictée a échoué")

    static let it = DictationControlStrings(
        hudListening: "In ascolto…",
        hudTranscribing: "Trascrizione…",
        hudCorrecting: "Correzione…",
        hudInserting: "Inserimento…",
        hudReleaseToFinish: "Rilascia per finire",
        hudPressAgainToFinish: "Premi di nuovo la scorciatoia per finire",
        hudEscapeToCancel: "Esc per annullare",
        errorMicrophoneDenied: "Consenti l’accesso al microfono in Impostazioni di Sistema",
        errorSpeechDenied: "Consenti il riconoscimento vocale in Impostazioni di Sistema",
        errorAccessibilityDenied: "Consenti Accessibilità in Impostazioni di Sistema per poter scrivere il testo",
        errorNoInputDevice: "Nessun microfono disponibile",
        errorNoModelSelected: "Scegli un modello vocale nelle impostazioni di Dettatura",
        errorModelMissing: "Il modello vocale non è più presente. Scaricalo di nuovo nelle impostazioni di Dettatura",
        errorSpeechModelNotInstalled: "Installa il modello vocale nelle impostazioni di Dettatura",
        errorEngineUnavailable: "Il riconoscimento vocale non è pronto. Controlla le impostazioni di Dettatura",
        errorNothingRecognized: "Nessuna voce riconosciuta",
        errorSecureInput: "È attivo un campo password, quindi non è stato scritto nulla",
        errorInsertionFailed: "Impossibile scrivere il testo nell’app",
        errorCloudNotConfigured: "Aggiungi una chiave API cloud nelle impostazioni di Dettatura",
        errorCloudAuthenticationFailed: "Autenticazione cloud non riuscita. Controlla la chiave API nelle impostazioni di Dettatura",
        errorCloudRateLimited: "Limite o quota dell’API cloud raggiunta",
        errorCloudRequestFailed: "Impossibile raggiungere il servizio di dettatura cloud",
        errorGeneric: "Dettatura non riuscita")

    static let ja = DictationControlStrings(
        hudListening: "聞き取り中…",
        hudTranscribing: "文字起こし中…",
        hudCorrecting: "修正中…",
        hudInserting: "入力中…",
        hudReleaseToFinish: "離すと終了",
        hudPressAgainToFinish: "もう一度ショートカットを押すと終了",
        hudEscapeToCancel: "Esc でキャンセル",
        errorMicrophoneDenied: "システム設定でマイクへのアクセスを許可してください",
        errorSpeechDenied: "システム設定で音声認識を許可してください",
        errorAccessibilityDenied: "テキストを入力するには、システム設定でアクセシビリティを許可してください",
        errorNoInputDevice: "使用できるマイクがありません",
        errorNoModelSelected: "音声入力の設定で音声モデルを選択してください",
        errorModelMissing: "音声モデルが見つかりません。音声入力の設定から再度ダウンロードしてください",
        errorSpeechModelNotInstalled: "音声入力の設定で音声モデルをインストールしてください",
        errorEngineUnavailable: "音声認識の準備ができていません。音声入力の設定を確認してください",
        errorNothingRecognized: "音声を認識できませんでした",
        errorSecureInput: "パスワード入力欄が有効なため、何も入力されませんでした",
        errorInsertionFailed: "アプリにテキストを入力できませんでした",
        errorCloudNotConfigured: "音声入力の設定でクラウド API キーを追加してください",
        errorCloudAuthenticationFailed: "クラウド認証に失敗しました。音声入力の設定で API キーを確認してください",
        errorCloudRateLimited: "クラウド API のレート制限または利用上限に達しました",
        errorCloudRequestFailed: "クラウド音声入力サービスに接続できませんでした",
        errorGeneric: "音声入力に失敗しました")

    static let ko = DictationControlStrings(
        hudListening: "듣는 중…",
        hudTranscribing: "받아쓰는 중…",
        hudCorrecting: "교정 중…",
        hudInserting: "입력 중…",
        hudReleaseToFinish: "놓으면 완료",
        hudPressAgainToFinish: "단축키를 다시 누르면 완료",
        hudEscapeToCancel: "Esc로 취소",
        errorMicrophoneDenied: "시스템 설정에서 마이크 접근을 허용하세요",
        errorSpeechDenied: "시스템 설정에서 음성 인식을 허용하세요",
        errorAccessibilityDenied: "텍스트를 입력하려면 시스템 설정에서 손쉬운 사용을 허용하세요",
        errorNoInputDevice: "사용할 수 있는 마이크가 없습니다",
        errorNoModelSelected: "받아쓰기 설정에서 음성 모델을 선택하세요",
        errorModelMissing: "음성 모델이 없습니다. 받아쓰기 설정에서 다시 다운로드하세요",
        errorSpeechModelNotInstalled: "받아쓰기 설정에서 음성 모델을 설치하세요",
        errorEngineUnavailable: "음성 인식이 준비되지 않았습니다. 받아쓰기 설정을 확인하세요",
        errorNothingRecognized: "인식된 음성이 없습니다",
        errorSecureInput: "암호 입력란이 활성화되어 있어 아무것도 입력하지 않았습니다",
        errorInsertionFailed: "앱에 텍스트를 입력할 수 없습니다",
        errorCloudNotConfigured: "받아쓰기 설정에서 클라우드 API 키를 추가하세요",
        errorCloudAuthenticationFailed: "클라우드 인증에 실패했습니다. 받아쓰기 설정에서 API 키를 확인하세요",
        errorCloudRateLimited: "클라우드 API 요청 한도 또는 할당량에 도달했습니다",
        errorCloudRequestFailed: "클라우드 받아쓰기 서비스에 연결할 수 없습니다",
        errorGeneric: "받아쓰기에 실패했습니다")

    static let uk = DictationControlStrings(
        hudListening: "Слухаю…",
        hudTranscribing: "Розпізнавання…",
        hudCorrecting: "Виправлення…",
        hudInserting: "Введення…",
        hudReleaseToFinish: "Відпустіть, щоб завершити",
        hudPressAgainToFinish: "Натисніть клавіатурне скорочення ще раз, щоб завершити",
        hudEscapeToCancel: "Esc для скасування",
        errorMicrophoneDenied: "Дозвольте доступ до мікрофона в Системних параметрах",
        errorSpeechDenied: "Дозвольте розпізнавання мовлення в Системних параметрах",
        errorAccessibilityDenied: "Дозвольте Доступність у Системних параметрах, щоб текст можна було ввести",
        errorNoInputDevice: "Мікрофон недоступний",
        errorNoModelSelected: "Виберіть мовленнєву модель у налаштуваннях диктування",
        errorModelMissing: "Мовленнєву модель не знайдено. Завантажте її знову в налаштуваннях диктування",
        errorSpeechModelNotInstalled: "Установіть мовну модель у параметрах диктування",
        errorEngineUnavailable: "Розпізнавання мовлення не готове. Перевірте параметри диктування",
        errorNothingRecognized: "Мовлення не розпізнано",
        errorSecureInput: "Активне поле пароля, тому нічого не введено",
        errorInsertionFailed: "Не вдалося ввести текст у програму",
        errorCloudNotConfigured: "Додайте хмарний API-ключ у параметрах диктування",
        errorCloudAuthenticationFailed: "Помилка автентифікації в хмарі. Перевірте API-ключ у параметрах диктування",
        errorCloudRateLimited: "Досягнуто ліміту або квоти хмарного API",
        errorCloudRequestFailed: "Не вдалося зв’язатися з хмарним сервісом диктування",
        errorGeneric: "Помилка диктування")

    static let zhHans = DictationControlStrings(
        hudListening: "正在聆听…",
        hudTranscribing: "正在转写…",
        hudCorrecting: "正在校正…",
        hudInserting: "正在输入…",
        hudReleaseToFinish: "松开即可结束",
        hudPressAgainToFinish: "再按一次快捷键即可结束",
        hudEscapeToCancel: "按 Esc 取消",
        errorMicrophoneDenied: "请在“系统设置”中允许访问麦克风",
        errorSpeechDenied: "请在“系统设置”中允许语音识别",
        errorAccessibilityDenied: "请在“系统设置”中允许辅助功能，以便输入文本",
        errorNoInputDevice: "没有可用的麦克风",
        errorNoModelSelected: "请在听写设置中选择一个语音模型",
        errorModelMissing: "缺少语音模型。请在听写设置中重新下载",
        errorSpeechModelNotInstalled: "请在听写设置中安装语音模型",
        errorEngineUnavailable: "语音识别尚未就绪。请检查听写设置",
        errorNothingRecognized: "未识别到语音",
        errorSecureInput: "密码输入框处于活动状态，因此没有输入任何内容",
        errorInsertionFailed: "无法将文本输入到 App 中",
        errorCloudNotConfigured: "请在听写设置中添加云端 API 密钥",
        errorCloudAuthenticationFailed: "云端身份验证失败。请在听写设置中检查 API 密钥",
        errorCloudRateLimited: "云端 API 已达到速率限制或配额上限",
        errorCloudRequestFailed: "无法连接到云端听写服务",
        errorGeneric: "听写失败")

    static let zhTW = DictationControlStrings(
        hudListening: "正在聆聽…",
        hudTranscribing: "正在轉寫…",
        hudCorrecting: "正在校正…",
        hudInserting: "正在輸入…",
        hudReleaseToFinish: "放開即可結束",
        hudPressAgainToFinish: "再按一次快速鍵即可結束",
        hudEscapeToCancel: "按 Esc 取消",
        errorMicrophoneDenied: "請在「系統設定」中允許取用麥克風",
        errorSpeechDenied: "請在「系統設定」中允許語音辨識",
        errorAccessibilityDenied: "請在「系統設定」中允許輔助使用，以便輸入文字",
        errorNoInputDevice: "沒有可用的麥克風",
        errorNoModelSelected: "請在聽寫設定中選擇一個語音模型",
        errorModelMissing: "找不到語音模型。請在聽寫設定中重新下載",
        errorSpeechModelNotInstalled: "請在聽寫設定中安裝語音模型",
        errorEngineUnavailable: "語音辨識尚未就緒。請檢查聽寫設定",
        errorNothingRecognized: "未辨識到語音",
        errorSecureInput: "密碼欄位正在使用中，因此沒有輸入任何內容",
        errorInsertionFailed: "無法將文字輸入到 App 中",
        errorCloudNotConfigured: "請在聽寫設定中新增雲端 API 金鑰",
        errorCloudAuthenticationFailed: "雲端驗證失敗。請在聽寫設定中檢查 API 金鑰",
        errorCloudRateLimited: "雲端 API 已達到速率限制或配額上限",
        errorCloudRequestFailed: "無法連線到雲端聽寫服務",
        errorGeneric: "聽寫失敗")

    static let zhHK = DictationControlStrings(
        hudListening: "正在聆聽…",
        hudTranscribing: "正在轉寫…",
        hudCorrecting: "正在校正…",
        hudInserting: "正在輸入…",
        hudReleaseToFinish: "放開即可結束",
        hudPressAgainToFinish: "再按一次快速鍵即可結束",
        hudEscapeToCancel: "按 Esc 取消",
        errorMicrophoneDenied: "請在「系統設定」中允許取用咪高峰",
        errorSpeechDenied: "請在「系統設定」中允許語音辨識",
        errorAccessibilityDenied: "請在「系統設定」中允許輔助使用，以便輸入文字",
        errorNoInputDevice: "沒有可用的咪高峰",
        errorNoModelSelected: "請喺聽寫設定入面揀一個語音模型",
        errorModelMissing: "搵唔到語音模型。請喺聽寫設定入面重新下載",
        errorSpeechModelNotInstalled: "請在聽寫設定中安裝語音模型",
        errorEngineUnavailable: "語音辨識尚未準備好。請檢查聽寫設定",
        errorNothingRecognized: "未能辨識語音",
        errorSecureInput: "密碼欄位正在使用中，因此沒有輸入任何內容",
        errorInsertionFailed: "無法將文字輸入到 App 中",
        errorCloudNotConfigured: "請喺聽寫設定加入雲端 API 金鑰",
        errorCloudAuthenticationFailed: "雲端驗證失敗。請喺聽寫設定檢查 API 金鑰",
        errorCloudRateLimited: "雲端 API 已達到速率限制或配額上限",
        errorCloudRequestFailed: "無法連線到雲端聽寫服務",
        errorGeneric: "聽寫失敗")
}
