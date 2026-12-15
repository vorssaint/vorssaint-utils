// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Localized strings for Dictation: speak, and the words are typed where you
/// write. Same contract as the other feature string structs: memberwise init
/// in declaration order, one static per language, all in this file. A new
/// field needs a value in every language below, or the file does not compile.
struct DictationStrings {
    // Hub and page identity
    let pageTitle: String
    let hubDescription: String
    let pageCaption: String

    // Master switch
    let enableTitle: String
}

extension FeatureStrings {
    static func dictation(_ language: AppLanguage) -> DictationStrings {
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

extension DictationStrings {
    static let enUS = DictationStrings(
        pageTitle: "Dictation",
        hubDescription: "Speak to type in any app, transcribed and corrected on this Mac",
        pageCaption: "Hold the shortcut while you speak, or tap it to start and tap again to stop. Speech is transcribed and corrected on this Mac and never leaves it.",
        enableTitle: "Dictate with a shortcut")

    static let nl = DictationStrings(
        pageTitle: "Dicteren",
        hubDescription: "Spreek om te typen in elke app, uitgeschreven en verbeterd op deze Mac",
        pageCaption: "Houd de sneltoets ingedrukt terwijl je spreekt, of tik erop om te beginnen en nog eens om te stoppen. Spraak wordt op deze Mac uitgeschreven en verbeterd en verlaat hem nooit.",
        enableTitle: "Dicteren met een sneltoets")

    static let ptBR = DictationStrings(
        pageTitle: "Ditado",
        hubDescription: "Fale para digitar em qualquer app, com transcrição e correção neste Mac",
        pageCaption: "Mantenha o atalho pressionado enquanto fala, ou pressione uma vez para começar e outra para parar. A fala é transcrita e corrigida neste Mac e nunca sai dele.",
        enableTitle: "Ditar com um atalho")

    static let tr = DictationStrings(
        pageTitle: "Dikte",
        hubDescription: "Herhangi bir uygulamada konuşarak yazın, bu Mac’te yazıya dökülür ve düzeltilir",
        pageCaption: "Konuşurken kısayolu basılı tutun ya da başlatmak için bir kez, durdurmak için yeniden basın. Konuşma bu Mac’te yazıya dökülür, düzeltilir ve Mac’ten hiç çıkmaz.",
        enableTitle: "Kısayolla dikte et")

    static let ru = DictationStrings(
        pageTitle: "Диктовка",
        hubDescription: "Говорите, чтобы печатать в любом приложении: распознавание и исправление на этом Mac",
        pageCaption: "Удерживайте сочетание клавиш, пока говорите, или нажмите его, чтобы начать, и ещё раз, чтобы закончить. Речь распознаётся и исправляется на этом Mac и никуда не передаётся.",
        enableTitle: "Диктовка по сочетанию клавиш")

    static let es = DictationStrings(
        pageTitle: "Dictado",
        hubDescription: "Habla para escribir en cualquier app, con transcripción y corrección en este Mac",
        pageCaption: "Mantén pulsado el atajo mientras hablas, o púlsalo una vez para empezar y otra para terminar. La voz se transcribe y se corrige en este Mac y nunca sale de él.",
        enableTitle: "Dictar con un atajo")

    static let ca = DictationStrings(
        pageTitle: "Dictat",
        hubDescription: "Parla per escriure a qualsevol app, amb transcripció i correcció en aquest Mac",
        pageCaption: "Mantén premuda la drecera mentre parles, o prem-la un cop per començar i un altre per acabar. La veu es transcriu i es corregeix en aquest Mac i no en surt mai.",
        enableTitle: "Dicta amb una drecera")

    static let sk = DictationStrings(
        pageTitle: "Diktovanie",
        hubDescription: "Hovorte namiesto písania v ľubovoľnej aplikácii, s prepisom a opravou v tomto Macu",
        pageCaption: "Podržte skratku, kým hovoríte, alebo ju stlačte raz na začatie a znova na ukončenie. Reč sa prepisuje a opravuje v tomto Macu a nikdy ho neopustí.",
        enableTitle: "Diktovať pomocou skratky")

    static let cs = DictationStrings(
        pageTitle: "Diktování",
        hubDescription: "Mluvte místo psaní v libovolné aplikaci, s přepisem a opravou v tomto Macu",
        pageCaption: "Podržte zkratku, zatímco mluvíte, nebo ji stiskněte jednou pro zahájení a znovu pro ukončení. Řeč se přepisuje a opravuje v tomto Macu a nikdy ho neopustí.",
        enableTitle: "Diktovat pomocí zkratky")

    static let de = DictationStrings(
        pageTitle: "Diktieren",
        hubDescription: "Sprechen statt tippen, in jeder App, transkribiert und korrigiert auf diesem Mac",
        pageCaption: "Halte den Kurzbefehl gedrückt, während du sprichst, oder drücke ihn einmal zum Starten und erneut zum Beenden. Die Sprache wird auf diesem Mac transkribiert und korrigiert und verlässt ihn nie.",
        enableTitle: "Per Kurzbefehl diktieren")

    static let fr = DictationStrings(
        pageTitle: "Dictée",
        hubDescription: "Parlez pour écrire dans n’importe quelle app, avec transcription et correction sur ce Mac",
        pageCaption: "Maintenez le raccourci pendant que vous parlez, ou appuyez une fois pour commencer et une autre pour arrêter. La voix est transcrite et corrigée sur ce Mac et ne le quitte jamais.",
        enableTitle: "Dicter avec un raccourci")

    static let it = DictationStrings(
        pageTitle: "Dettatura",
        hubDescription: "Parla per scrivere in qualsiasi app, con trascrizione e correzione su questo Mac",
        pageCaption: "Tieni premuta la scorciatoia mentre parli, oppure premila una volta per iniziare e di nuovo per fermarti. La voce viene trascritta e corretta su questo Mac e non lo lascia mai.",
        enableTitle: "Detta con una scorciatoia")

    static let ja = DictationStrings(
        pageTitle: "音声入力",
        hubDescription: "どのアプリでも話して入力。文字起こしと修正はこの Mac 上で行います",
        pageCaption: "話している間ショートカットを押し続けるか、1回押して開始し、もう一度押して停止します。音声はこの Mac 上で文字起こし・修正され、外部に送信されることはありません。",
        enableTitle: "ショートカットで音声入力")

    static let ko = DictationStrings(
        pageTitle: "받아쓰기",
        hubDescription: "모든 앱에서 말로 입력하고, 이 Mac에서 받아쓰고 교정합니다",
        pageCaption: "말하는 동안 단축키를 누르고 있거나, 한 번 눌러 시작하고 다시 눌러 멈춥니다. 음성은 이 Mac에서 받아쓰고 교정되며 외부로 전송되지 않습니다.",
        enableTitle: "단축키로 받아쓰기")

    static let uk = DictationStrings(
        pageTitle: "Диктування",
        hubDescription: "Говоріть, щоб друкувати в будь-якій програмі: розпізнавання й виправлення на цьому Mac",
        pageCaption: "Утримуйте клавіатурне скорочення, поки говорите, або натисніть його, щоб почати, і ще раз, щоб завершити. Мовлення розпізнається й виправляється на цьому Mac і нікуди не передається.",
        enableTitle: "Диктування клавіатурним скороченням")

    static let zhHans = DictationStrings(
        pageTitle: "听写",
        hubDescription: "在任意 App 中用说话代替打字，在这台 Mac 上转写并校正",
        pageCaption: "说话时按住快捷键，或按一下开始、再按一下结束。语音在这台 Mac 上转写和校正，绝不会离开这台 Mac。",
        enableTitle: "使用快捷键听写")

    static let zhTW = DictationStrings(
        pageTitle: "聽寫",
        hubDescription: "在任何 App 中用說話代替打字，在這台 Mac 上轉寫並校正",
        pageCaption: "說話時按住快速鍵，或按一下開始、再按一下結束。語音在這台 Mac 上轉寫和校正，絕不會離開這台 Mac。",
        enableTitle: "使用快速鍵聽寫")

    static let zhHK = DictationStrings(
        pageTitle: "聽寫",
        hubDescription: "在任何 App 中以說話代替打字，在這部 Mac 上轉寫並校正",
        pageCaption: "說話時按住快速鍵，或按一下開始、再按一下結束。語音在這部 Mac 上轉寫及校正，絕不會離開這部 Mac。",
        enableTitle: "使用快速鍵聽寫")
}
