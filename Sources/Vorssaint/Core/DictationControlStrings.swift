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
    let errorAudioTooShort: String
    let errorNothingRecognized: String
    let errorSecureInput: String
    let errorInsertionFailed: String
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
        errorNoModelSelected: "Choose a Whisper model in Dictation settings",
        errorModelMissing: "The Whisper model is missing. Download it again in Dictation settings",
        errorSpeechModelNotInstalled: "Install the speech model in Dictation settings",
        errorEngineUnavailable: "Speech recognition isn’t ready. Check Dictation settings",
        errorAudioTooShort: "The recording was too short",
        errorNothingRecognized: "No speech was recognized",
        errorSecureInput: "A password field is active, so nothing was typed",
        errorInsertionFailed: "The text couldn’t be typed into the app",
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
        errorNoModelSelected: "Kies een Whisper-model in de instellingen voor Dicteren",
        errorModelMissing: "Het Whisper-model ontbreekt. Download het opnieuw in de instellingen voor Dicteren",
        errorSpeechModelNotInstalled: "Installeer het spraakmodel in de instellingen voor Dicteren",
        errorEngineUnavailable: "Spraakherkenning is niet klaar. Controleer de instellingen voor Dicteren",
        errorAudioTooShort: "De opname was te kort",
        errorNothingRecognized: "Er is geen spraak herkend",
        errorSecureInput: "Er is een wachtwoordveld actief, dus er is niets getypt",
        errorInsertionFailed: "De tekst kon niet in de app worden getypt",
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
        errorNoModelSelected: "Escolha um modelo Whisper nos ajustes de Ditado",
        errorModelMissing: "O modelo Whisper não foi encontrado. Baixe-o de novo nos ajustes de Ditado",
        errorSpeechModelNotInstalled: "Instale o modelo de fala nos ajustes de Ditado",
        errorEngineUnavailable: "O reconhecimento de fala não está pronto. Verifique os ajustes de Ditado",
        errorAudioTooShort: "A gravação foi curta demais",
        errorNothingRecognized: "Nenhuma fala foi reconhecida",
        errorSecureInput: "Um campo de senha está ativo, então nada foi digitado",
        errorInsertionFailed: "Não foi possível digitar o texto no app",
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
        errorNoModelSelected: "Dikte ayarlarında bir Whisper modeli seçin",
        errorModelMissing: "Whisper modeli bulunamadı. Dikte ayarlarından yeniden indirin",
        errorSpeechModelNotInstalled: "Konuşma modelini Dikte ayarlarından yükleyin",
        errorEngineUnavailable: "Konuşma tanıma hazır değil. Dikte ayarlarını kontrol edin",
        errorAudioTooShort: "Kayıt çok kısaydı",
        errorNothingRecognized: "Konuşma tanınmadı",
        errorSecureInput: "Bir parola alanı etkin, bu yüzden hiçbir şey yazılmadı",
        errorInsertionFailed: "Metin uygulamaya yazılamadı",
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
        errorNoModelSelected: "Выберите модель Whisper в настройках диктовки",
        errorModelMissing: "Модель Whisper отсутствует. Загрузите её снова в настройках диктовки",
        errorSpeechModelNotInstalled: "Установите речевую модель в настройках диктовки",
        errorEngineUnavailable: "Распознавание речи не готово. Проверьте настройки диктовки",
        errorAudioTooShort: "Запись слишком короткая",
        errorNothingRecognized: "Речь не распознана",
        errorSecureInput: "Активно поле пароля, поэтому ничего не введено",
        errorInsertionFailed: "Не удалось ввести текст в приложение",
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
        errorNoModelSelected: "Elige un modelo de Whisper en los ajustes de Dictado",
        errorModelMissing: "Falta el modelo de Whisper. Vuelve a descargarlo en los ajustes de Dictado",
        errorSpeechModelNotInstalled: "Instala el modelo de voz en los ajustes de Dictado",
        errorEngineUnavailable: "El reconocimiento de voz no está listo. Revisa los ajustes de Dictado",
        errorAudioTooShort: "La grabación ha sido demasiado corta",
        errorNothingRecognized: "No se ha reconocido ninguna voz",
        errorSecureInput: "Hay un campo de contraseña activo, así que no se ha escrito nada",
        errorInsertionFailed: "No se ha podido escribir el texto en la app",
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
        errorNoModelSelected: "Tria un model de Whisper als ajustos de Dictat",
        errorModelMissing: "Falta el model de Whisper. Torna’l a baixar als ajustos de Dictat",
        errorSpeechModelNotInstalled: "Instal·la el model de veu als ajustos de Dictat",
        errorEngineUnavailable: "El reconeixement de veu no està a punt. Revisa els ajustos de Dictat",
        errorAudioTooShort: "L’enregistrament ha estat massa curt",
        errorNothingRecognized: "No s’ha reconegut cap veu",
        errorSecureInput: "Hi ha un camp de contrasenya actiu, així que no s’ha escrit res",
        errorInsertionFailed: "No s’ha pogut escriure el text a l’app",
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
        errorNoModelSelected: "Vyberte model Whisper v nastaveniach diktovania",
        errorModelMissing: "Model Whisper chýba. Stiahnite ho znova v nastaveniach diktovania",
        errorSpeechModelNotInstalled: "Nainštalujte rečový model v nastaveniach diktovania",
        errorEngineUnavailable: "Rozpoznávanie reči nie je pripravené. Skontrolujte nastavenia diktovania",
        errorAudioTooShort: "Nahrávka bola príliš krátka",
        errorNothingRecognized: "Nebola rozpoznaná žiadna reč",
        errorSecureInput: "Je aktívne pole na heslo, preto sa nič nenapísalo",
        errorInsertionFailed: "Text sa nepodarilo napísať do aplikácie",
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
        errorNoModelSelected: "Vyberte model Whisper v nastavení diktování",
        errorModelMissing: "Model Whisper chybí. Stáhněte ho znovu v nastavení diktování",
        errorSpeechModelNotInstalled: "Nainstalujte řečový model v nastavení diktování",
        errorEngineUnavailable: "Rozpoznávání řeči není připravené. Zkontrolujte nastavení diktování",
        errorAudioTooShort: "Nahrávka byla příliš krátká",
        errorNothingRecognized: "Nebyla rozpoznána žádná řeč",
        errorSecureInput: "Je aktivní pole pro heslo, proto se nic nenapsalo",
        errorInsertionFailed: "Text se nepodařilo napsat do aplikace",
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
        errorNoModelSelected: "Wähle ein Whisper-Modell in den Einstellungen für Diktieren",
        errorModelMissing: "Das Whisper-Modell fehlt. Lade es in den Einstellungen für Diktieren erneut",
        errorSpeechModelNotInstalled: "Installiere das Sprachmodell in den Einstellungen für Diktieren",
        errorEngineUnavailable: "Die Spracherkennung ist nicht bereit. Prüfe die Einstellungen für Diktieren",
        errorAudioTooShort: "Die Aufnahme war zu kurz",
        errorNothingRecognized: "Es wurde keine Sprache erkannt",
        errorSecureInput: "Ein Passwortfeld ist aktiv, daher wurde nichts getippt",
        errorInsertionFailed: "Der Text konnte nicht in die App getippt werden",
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
        errorNoModelSelected: "Choisissez un modèle Whisper dans les réglages de Dictée",
        errorModelMissing: "Le modèle Whisper est introuvable. Téléchargez-le à nouveau dans les réglages de Dictée",
        errorSpeechModelNotInstalled: "Installez le modèle vocal dans les réglages de Dictée",
        errorEngineUnavailable: "La reconnaissance vocale n’est pas prête. Vérifiez les réglages de Dictée",
        errorAudioTooShort: "L’enregistrement était trop court",
        errorNothingRecognized: "Aucune parole reconnue",
        errorSecureInput: "Un champ de mot de passe est actif, rien n’a donc été saisi",
        errorInsertionFailed: "Impossible de saisir le texte dans l’app",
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
        errorNoModelSelected: "Scegli un modello Whisper nelle impostazioni di Dettatura",
        errorModelMissing: "Il modello Whisper non c’è. Scaricalo di nuovo nelle impostazioni di Dettatura",
        errorSpeechModelNotInstalled: "Installa il modello vocale nelle impostazioni di Dettatura",
        errorEngineUnavailable: "Il riconoscimento vocale non è pronto. Controlla le impostazioni di Dettatura",
        errorAudioTooShort: "La registrazione era troppo breve",
        errorNothingRecognized: "Nessuna voce riconosciuta",
        errorSecureInput: "È attivo un campo password, quindi non è stato scritto nulla",
        errorInsertionFailed: "Impossibile scrivere il testo nell’app",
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
        errorNoModelSelected: "音声入力の設定で Whisper モデルを選択してください",
        errorModelMissing: "Whisper モデルが見つかりません。音声入力の設定で再ダウンロードしてください",
        errorSpeechModelNotInstalled: "音声入力の設定で音声モデルをインストールしてください",
        errorEngineUnavailable: "音声認識の準備ができていません。音声入力の設定を確認してください",
        errorAudioTooShort: "録音が短すぎます",
        errorNothingRecognized: "音声を認識できませんでした",
        errorSecureInput: "パスワード入力欄が有効なため、何も入力されませんでした",
        errorInsertionFailed: "アプリにテキストを入力できませんでした",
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
        errorNoModelSelected: "받아쓰기 설정에서 Whisper 모델을 선택하세요",
        errorModelMissing: "Whisper 모델이 없습니다. 받아쓰기 설정에서 다시 다운로드하세요",
        errorSpeechModelNotInstalled: "받아쓰기 설정에서 음성 모델을 설치하세요",
        errorEngineUnavailable: "음성 인식이 준비되지 않았습니다. 받아쓰기 설정을 확인하세요",
        errorAudioTooShort: "녹음이 너무 짧습니다",
        errorNothingRecognized: "인식된 음성이 없습니다",
        errorSecureInput: "암호 입력란이 활성화되어 있어 아무것도 입력하지 않았습니다",
        errorInsertionFailed: "앱에 텍스트를 입력할 수 없습니다",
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
        errorNoModelSelected: "Виберіть модель Whisper у параметрах диктування",
        errorModelMissing: "Модель Whisper відсутня. Завантажте її знову в параметрах диктування",
        errorSpeechModelNotInstalled: "Установіть мовну модель у параметрах диктування",
        errorEngineUnavailable: "Розпізнавання мовлення не готове. Перевірте параметри диктування",
        errorAudioTooShort: "Запис надто короткий",
        errorNothingRecognized: "Мовлення не розпізнано",
        errorSecureInput: "Активне поле пароля, тому нічого не введено",
        errorInsertionFailed: "Не вдалося ввести текст у програму",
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
        errorNoModelSelected: "请在听写设置中选择一个 Whisper 模型",
        errorModelMissing: "找不到 Whisper 模型。请在听写设置中重新下载",
        errorSpeechModelNotInstalled: "请在听写设置中安装语音模型",
        errorEngineUnavailable: "语音识别尚未就绪。请检查听写设置",
        errorAudioTooShort: "录音太短",
        errorNothingRecognized: "未识别到语音",
        errorSecureInput: "密码输入框处于活动状态，因此没有输入任何内容",
        errorInsertionFailed: "无法将文本输入到 App 中",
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
        errorNoModelSelected: "請在聽寫設定中選擇 Whisper 模型",
        errorModelMissing: "找不到 Whisper 模型。請在聽寫設定中重新下載",
        errorSpeechModelNotInstalled: "請在聽寫設定中安裝語音模型",
        errorEngineUnavailable: "語音辨識尚未就緒。請檢查聽寫設定",
        errorAudioTooShort: "錄音太短",
        errorNothingRecognized: "未辨識到語音",
        errorSecureInput: "密碼欄位正在使用中，因此沒有輸入任何內容",
        errorInsertionFailed: "無法將文字輸入到 App 中",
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
        errorNoModelSelected: "請在聽寫設定中選擇 Whisper 模型",
        errorModelMissing: "找不到 Whisper 模型。請在聽寫設定中重新下載",
        errorSpeechModelNotInstalled: "請在聽寫設定中安裝語音模型",
        errorEngineUnavailable: "語音辨識尚未準備好。請檢查聽寫設定",
        errorAudioTooShort: "錄音太短",
        errorNothingRecognized: "未能辨識語音",
        errorSecureInput: "密碼欄位正在使用中，因此沒有輸入任何內容",
        errorInsertionFailed: "無法將文字輸入到 App 中",
        errorGeneric: "聽寫失敗")
}
