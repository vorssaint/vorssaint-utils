// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct EqualizerStrings {
    let title: String
    let preset: String
    let custom: String
    let flat: String
    let bassBoost: String
    let trebleBoost: String
    let vocal: String
    let loudness: String
    let preamp: String
    let reset: String
    let airPlayNote: String
    let generalTitle: String
    let generalCaption: String
    let generalNote: String

    func name(of preset: EqualizerPreset) -> String {
        switch preset {
        case .flat: return flat
        case .bassBoost: return bassBoost
        case .trebleBoost: return trebleBoost
        case .vocal: return vocal
        case .loudness: return loudness
        }
    }

    static func localized(_ language: AppLanguage) -> EqualizerStrings {
        switch language {
        case .enUS: return .init(
            title: "Equalizer",
            preset: "Preset",
            custom: "Custom",
            flat: "Flat",
            bassBoost: "Bass boost",
            trebleBoost: "Treble boost",
            vocal: "Vocal",
            loudness: "Loudness",
            preamp: "Preamp",
            reset: "Reset",
            airPlayNote: "The equalizer does not apply while this app plays through AirPlay.",
            generalTitle: "General equalizer",
            generalCaption: "For all audio except apps with their own equalizer on.",
            generalNote: "The general equalizer applies. Turn this one on to replace it for this app.")
        case .nl: return .init(
            title: "Equalizer",
            preset: "Voorinstelling",
            custom: "Aangepast",
            flat: "Vlak",
            bassBoost: "Meer bas",
            trebleBoost: "Meer hoge tonen",
            vocal: "Stem",
            loudness: "Loudness",
            preamp: "Voorversterking",
            reset: "Stel opnieuw in",
            airPlayNote: "De equalizer werkt niet zolang deze app via AirPlay speelt.",
            generalTitle: "Algemene equalizer",
            generalCaption: "Voor al het geluid, behalve apps met hun eigen equalizer aan.",
            generalNote: "De algemene equalizer is actief. Zet deze aan om die voor deze app te vervangen.")
        case .ptBR: return .init(
            title: "Equalizador",
            preset: "Predefinição",
            custom: "Personalizado",
            flat: "Neutro",
            bassBoost: "Mais graves",
            trebleBoost: "Mais agudos",
            vocal: "Voz",
            loudness: "Loudness",
            preamp: "Pré-amplificação",
            reset: "Redefinir",
            airPlayNote: "O equalizador não se aplica enquanto este app toca pelo AirPlay.",
            generalTitle: "Equalizador geral",
            generalCaption: "Para todo o áudio, exceto apps com o próprio equalizador ativado.",
            generalNote: "O equalizador geral está em uso. Ative este para substituí-lo neste app.")
        case .tr: return .init(
            title: "Ekolayzer",
            preset: "Ön ayar",
            custom: "Özel",
            flat: "Düz",
            bassBoost: "Bas güçlendirme",
            trebleBoost: "Tiz güçlendirme",
            vocal: "Vokal",
            loudness: "Gürlük",
            preamp: "Ön yükseltme",
            reset: "Sıfırla",
            airPlayNote: "Bu uygulama AirPlay üzerinden çalarken ekolayzer uygulanmaz.",
            generalTitle: "Genel ekolayzer",
            generalCaption: "Kendi ekolayzeri açık olan uygulamalar dışındaki tüm sesler için.",
            generalNote: "Genel ekolayzer uygulanıyor. Bu uygulamada onun yerine geçmesi için bunu açın.")
        case .ru: return .init(
            title: "Эквалайзер",
            preset: "Пресет",
            custom: "Свой",
            flat: "Ровный",
            bassBoost: "Больше басов",
            trebleBoost: "Больше высоких",
            vocal: "Голос",
            loudness: "Тонкомпенсация",
            preamp: "Предусиление",
            reset: "Сбросить",
            airPlayNote: "Эквалайзер не действует, пока приложение играет через AirPlay.",
            generalTitle: "Общий эквалайзер",
            generalCaption: "Для всего звука, кроме приложений с включённым собственным эквалайзером.",
            generalNote: "Действует общий эквалайзер. Включите этот, чтобы заменить его для приложения.")
        case .es: return .init(
            title: "Ecualizador",
            preset: "Preajuste",
            custom: "Personalizado",
            flat: "Plano",
            bassBoost: "Más graves",
            trebleBoost: "Más agudos",
            vocal: "Voz",
            loudness: "Sonoridad",
            preamp: "Preamplificación",
            reset: "Restablecer",
            airPlayNote: "El ecualizador no se aplica mientras esta app suena por AirPlay.",
            generalTitle: "Ecualizador general",
            generalCaption: "Para todo el audio, salvo las apps con su propio ecualizador activado.",
            generalNote: "Se aplica el ecualizador general. Activa este para sustituirlo en esta app.")
        case .ca: return .init(
            title: "Equalitzador",
            preset: "Preajust",
            custom: "Personalitzat",
            flat: "Pla",
            bassBoost: "Més greus",
            trebleBoost: "Més aguts",
            vocal: "Veu",
            loudness: "Sonoritat",
            preamp: "Preamplificació",
            reset: "Restableix",
            airPlayNote: "L’equalitzador no s’aplica mentre aquesta app sona per AirPlay.",
            generalTitle: "Equalitzador general",
            generalCaption: "Per a tot l’àudio, excepte les apps amb el seu propi equalitzador activat.",
            generalNote: "S’aplica l’equalitzador general. Activa aquest per substituir-lo en aquesta app.")
        case .sk: return .init(
            title: "Ekvalizér",
            preset: "Predvoľba",
            custom: "Vlastné",
            flat: "Rovný",
            bassBoost: "Viac basov",
            trebleBoost: "Viac výšok",
            vocal: "Hlas",
            loudness: "Hlasitosť",
            preamp: "Predzosilnenie",
            reset: "Resetovať",
            airPlayNote: "Ekvalizér sa nepoužije, kým táto aplikácia hrá cez AirPlay.",
            generalTitle: "Všeobecný ekvalizér",
            generalCaption: "Pre všetok zvuk okrem aplikácií so zapnutým vlastným ekvalizérom.",
            generalNote: "Používa sa všeobecný ekvalizér. Zapnutím tohto ho v tejto aplikácii nahradíte.")
        case .cs: return .init(
            title: "Ekvalizér",
            preset: "Předvolba",
            custom: "Vlastní",
            flat: "Rovný",
            bassBoost: "Více basů",
            trebleBoost: "Více výšek",
            vocal: "Hlas",
            loudness: "Hlasitost",
            preamp: "Předzesílení",
            reset: "Resetovat",
            airPlayNote: "Ekvalizér se nepoužije, dokud tato aplikace hraje přes AirPlay.",
            generalTitle: "Obecný ekvalizér",
            generalCaption: "Pro veškerý zvuk kromě aplikací se zapnutým vlastním ekvalizérem.",
            generalNote: "Používá se obecný ekvalizér. Zapnutím tohoto ho v této aplikaci nahradíte.")
        case .de: return .init(
            title: "Equalizer",
            preset: "Voreinstellung",
            custom: "Eigene",
            flat: "Neutral",
            bassBoost: "Mehr Bass",
            trebleBoost: "Mehr Höhen",
            vocal: "Stimme",
            loudness: "Loudness",
            preamp: "Vorverstärkung",
            reset: "Zurücksetzen",
            airPlayNote: "Der Equalizer wirkt nicht, solange diese App über AirPlay spielt.",
            generalTitle: "Allgemeiner Equalizer",
            generalCaption: "Für den gesamten Ton, außer bei Apps mit eigenem aktivem Equalizer.",
            generalNote: "Der allgemeine Equalizer ist aktiv. Schalte diesen ein, um ihn für diese App zu ersetzen.")
        case .fr: return .init(
            title: "Égaliseur",
            preset: "Préréglage",
            custom: "Personnalisé",
            flat: "Neutre",
            bassBoost: "Plus de graves",
            trebleBoost: "Plus d’aigus",
            vocal: "Voix",
            loudness: "Loudness",
            preamp: "Préampli",
            reset: "Réinitialiser",
            airPlayNote: "L’égaliseur ne s’applique pas tant que cette app joue via AirPlay.",
            generalTitle: "Égaliseur général",
            generalCaption: "Pour tout le son, sauf les apps dont l’égaliseur propre est activé.",
            generalNote: "L’égaliseur général s’applique. Activez celui-ci pour le remplacer dans cette app.")
        case .it: return .init(
            title: "Equalizzatore",
            preset: "Preset",
            custom: "Personalizzato",
            flat: "Piatto",
            bassBoost: "Più bassi",
            trebleBoost: "Più alti",
            vocal: "Voce",
            loudness: "Loudness",
            preamp: "Preamplificazione",
            reset: "Ripristina",
            airPlayNote: "L’equalizzatore non si applica mentre questa app suona tramite AirPlay.",
            generalTitle: "Equalizzatore generale",
            generalCaption: "Per tutto l’audio, tranne le app con il proprio equalizzatore attivo.",
            generalNote: "È in uso l’equalizzatore generale. Attiva questo per sostituirlo in questa app.")
        case .ja: return .init(
            title: "イコライザ",
            preset: "プリセット",
            custom: "カスタム",
            flat: "フラット",
            bassBoost: "低音を強調",
            trebleBoost: "高音を強調",
            vocal: "ボーカル",
            loudness: "ラウドネス",
            preamp: "プリアンプ",
            reset: "リセット",
            airPlayNote: "このアプリをAirPlayで再生している間、イコライザは適用されません。",
            generalTitle: "全体のイコライザ",
            generalCaption: "個別のイコライザがオンのアプリを除く、すべての音声に適用されます。",
            generalNote: "全体のイコライザが適用されています。このアプリで置き換えるには、こちらをオンにしてください。")
        case .ko: return .init(
            title: "이퀄라이저",
            preset: "프리셋",
            custom: "사용자 설정",
            flat: "플랫",
            bassBoost: "저음 강조",
            trebleBoost: "고음 강조",
            vocal: "보컬",
            loudness: "라우드니스",
            preamp: "프리앰프",
            reset: "재설정",
            airPlayNote: "이 앱이 AirPlay로 재생되는 동안에는 이퀄라이저가 적용되지 않습니다.",
            generalTitle: "전체 이퀄라이저",
            generalCaption: "자체 이퀄라이저를 켠 앱을 제외한 모든 오디오에 적용됩니다.",
            generalNote: "전체 이퀄라이저가 적용 중입니다. 이 앱에서 대신 사용하려면 이 이퀄라이저를 켜세요.")
        case .uk: return .init(
            title: "Еквалайзер",
            preset: "Пресет",
            custom: "Власний",
            flat: "Рівний",
            bassBoost: "Більше басів",
            trebleBoost: "Більше високих",
            vocal: "Голос",
            loudness: "Тонкомпенсація",
            preamp: "Передпідсилення",
            reset: "Скинути",
            airPlayNote: "Еквалайзер не діє, доки програма грає через AirPlay.",
            generalTitle: "Загальний еквалайзер",
            generalCaption: "Для всього звуку, крім програм з увімкненим власним еквалайзером.",
            generalNote: "Діє загальний еквалайзер. Увімкніть цей, щоб замінити його для програми.")
        case .zhHans: return .init(
            title: "均衡器",
            preset: "预设",
            custom: "自定",
            flat: "平直",
            bassBoost: "增强低音",
            trebleBoost: "增强高音",
            vocal: "人声",
            loudness: "响度",
            preamp: "前置放大",
            reset: "重置",
            airPlayNote: "此 App 通过 AirPlay 播放时，均衡器不起作用。",
            generalTitle: "全局均衡器",
            generalCaption: "适用于所有音频，已开启单独均衡器的 App 除外。",
            generalNote: "正在使用全局均衡器。开启此均衡器可在此 App 中取代它。")
        case .zhTW: return .init(
            title: "等化器",
            preset: "預設組",
            custom: "自訂",
            flat: "平坦",
            bassBoost: "增強低音",
            trebleBoost: "增強高音",
            vocal: "人聲",
            loudness: "響度",
            preamp: "前置放大",
            reset: "重設",
            airPlayNote: "此 App 透過 AirPlay 播放時，等化器不會套用。",
            generalTitle: "整體等化器",
            generalCaption: "適用於所有音訊，已開啟個別等化器的 App 除外。",
            generalNote: "正在使用整體等化器。開啟此等化器即可在此 App 中取代它。")
        case .zhHK: return .init(
            title: "等化器",
            preset: "預設組",
            custom: "自訂",
            flat: "平坦",
            bassBoost: "增強低音",
            trebleBoost: "增強高音",
            vocal: "人聲",
            loudness: "響度",
            preamp: "前置放大",
            reset: "重設",
            airPlayNote: "此 App 透過 AirPlay 播放時，等化器不會套用。",
            generalTitle: "整體等化器",
            generalCaption: "適用於所有音訊，已開啟個別等化器的 App 除外。",
            generalNote: "正在使用整體等化器。開啟此等化器即可在此 App 中取代它。")
        }
    }
}
