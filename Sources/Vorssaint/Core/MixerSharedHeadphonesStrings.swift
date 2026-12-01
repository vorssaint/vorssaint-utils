// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Strings for playing the system output on every connected pair of headphones.
/// The count is shown in brackets so no language needs plural forms for it.
struct MixerSharedHeadphonesStrings {
    let playFormat: String
    let playHelp: String
    let sharingCaption: String
    let stop: String
    let failed: String
    let autoToggle: String
    let autoCaption: String
    let noticeTitle: String
    /// Checkbox for a wireless output that may be a speaker; %@ is its name.
    let includeFormat: String
    let undecidedCaption: String
    /// %@ lists the headphones that did not join.
    let missingFormat: String
    let restoreFailed: String

    static func localized(_ language: AppLanguage) -> MixerSharedHeadphonesStrings {
        switch language {
        case .enUS: return .init(
            playFormat: "Play on all headphones (%d)",
            playHelp: "Sends the Mac’s sound to every connected pair of headphones at the same time.",
            sharingCaption: "Playing on all headphones. Set the volume on each pair.",
            stop: "Stop",
            failed: "Couldn’t play on all headphones. Check that they are connected.",
            autoToggle: "Play on all headphones automatically",
            autoCaption: "When two or more headphones connect, the sound goes to all of them and the notch says so.",
            noticeTitle: "All headphones",
            includeFormat: "Share with %@",
            undecidedCaption: "Can’t tell whether this is headphones or a speaker. Share only with headphones.",
            missingFormat: "Not playing on %@",
            restoreFailed: "Couldn’t move the sound back. Choose an output above.")
        case .nl: return .init(
            playFormat: "Afspelen op alle koptelefoons (%d)",
            playHelp: "Stuurt het geluid van de Mac tegelijk naar alle verbonden koptelefoons.",
            sharingCaption: "Speelt af op alle koptelefoons. Stel het volume per koptelefoon in.",
            stop: "Stop",
            failed: "Kan niet afspelen op alle koptelefoons. Controleer of ze verbonden zijn.",
            autoToggle: "Automatisch afspelen op alle koptelefoons",
            autoCaption: "Als twee of meer koptelefoons verbinding maken, gaat het geluid naar allemaal en meldt Dynamic Island dat.",
            noticeTitle: "Alle koptelefoons",
            includeFormat: "Delen met %@",
            undecidedCaption: "Onbekend of dit een koptelefoon of een luidspreker is. Deel alleen met koptelefoons.",
            missingFormat: "Speelt niet af op %@",
            restoreFailed: "Kan het geluid niet terugzetten. Kies hierboven een uitvoer.")
        case .ptBR: return .init(
            playFormat: "Tocar em todos os fones (%d)",
            playHelp: "Envia o som do Mac para todos os fones conectados ao mesmo tempo.",
            sharingCaption: "Tocando em todos os fones. Ajuste o volume em cada fone.",
            stop: "Parar",
            failed: "Não foi possível tocar em todos os fones. Verifique se estão conectados.",
            autoToggle: "Tocar em todos os fones automaticamente",
            autoCaption: "Quando dois ou mais fones se conectam, o som vai para todos e o notch avisa.",
            noticeTitle: "Todos os fones",
            includeFormat: "Compartilhar com %@",
            undecidedCaption: "Não dá para saber se é um fone ou uma caixa de som. Compartilhe só com fones.",
            missingFormat: "Sem som em %@",
            restoreFailed: "Não foi possível devolver o som. Escolha uma saída acima.")
        case .tr: return .init(
            playFormat: "Tüm kulaklıklarda çal (%d)",
            playHelp: "Mac’in sesini bağlı tüm kulaklıklara aynı anda gönderir.",
            sharingCaption: "Tüm kulaklıklarda çalıyor. Ses düzeyini her kulaklıktan ayarlayın.",
            stop: "Durdur",
            failed: "Tüm kulaklıklarda çalınamadı. Bağlı olduklarını kontrol edin.",
            autoToggle: "Tüm kulaklıklarda otomatik çal",
            autoCaption: "İki veya daha fazla kulaklık bağlandığında ses hepsine gider ve çentik bunu bildirir.",
            noticeTitle: "Tüm kulaklıklar",
            includeFormat: "%@ ile paylaş",
            undecidedCaption: "Bunun kulaklık mı hoparlör mü olduğu anlaşılamıyor. Yalnızca kulaklıklarla paylaşın.",
            missingFormat: "%@ üzerinde çalmıyor",
            restoreFailed: "Ses geri taşınamadı. Yukarıdan bir çıkış seçin.")
        case .ru: return .init(
            playFormat: "Играть во всех наушниках (%d)",
            playHelp: "Передаёт звук Mac во все подключённые наушники одновременно.",
            sharingCaption: "Звук идёт во все наушники. Громкость регулируется на каждых наушниках.",
            stop: "Стоп",
            failed: "Не удалось включить звук во всех наушниках. Проверьте, что они подключены.",
            autoToggle: "Автоматически играть во всех наушниках",
            autoCaption: "Когда подключено двое или больше наушников, звук идёт во все, а вырез сообщает об этом.",
            noticeTitle: "Все наушники",
            includeFormat: "Добавить %@",
            undecidedCaption: "Не удаётся определить, наушники это или колонка. Добавляйте только наушники.",
            missingFormat: "Нет звука в %@",
            restoreFailed: "Не удалось вернуть звук. Выберите выход выше.")
        case .es: return .init(
            playFormat: "Reproducir en todos los auriculares (%d)",
            playHelp: "Envía el sonido del Mac a todos los auriculares conectados a la vez.",
            sharingCaption: "Sonando en todos los auriculares. Ajusta el volumen en cada uno.",
            stop: "Detener",
            failed: "No se pudo reproducir en todos los auriculares. Comprueba que estén conectados.",
            autoToggle: "Reproducir en todos los auriculares automáticamente",
            autoCaption: "Cuando se conectan dos o más auriculares, el sonido va a todos y el notch lo indica.",
            noticeTitle: "Todos los auriculares",
            includeFormat: "Compartir con %@",
            undecidedCaption: "No se sabe si son auriculares o un altavoz. Comparte solo con auriculares.",
            missingFormat: "No suena en %@",
            restoreFailed: "No se pudo devolver el sonido. Elige una salida arriba.")
        case .ca: return .init(
            playFormat: "Reprodueix a tots els auriculars (%d)",
            playHelp: "Envia el so del Mac a tots els auriculars connectats alhora.",
            sharingCaption: "S’està reproduint a tots els auriculars. Ajusta el volum de cadascun.",
            stop: "Atura",
            failed: "No s’ha pogut reproduir a tots els auriculars. Comprova que estiguin connectats.",
            autoToggle: "Reprodueix automàticament a tots els auriculars",
            autoCaption: "Quan es connecten dos o més auriculars, el so va a tots i la Dynamic Island ho indica.",
            noticeTitle: "Tots els auriculars",
            includeFormat: "Comparteix amb %@",
            undecidedCaption: "No se sap si són auriculars o un altaveu. Comparteix només amb auriculars.",
            missingFormat: "No s’està reproduint a %@",
            restoreFailed: "No s’ha pogut retornar el so. Tria una sortida més amunt.")
        case .sk: return .init(
            playFormat: "Prehrávať na všetkých slúchadlách (%d)",
            playHelp: "Posiela zvuk Macu do všetkých pripojených slúchadiel naraz.",
            sharingCaption: "Prehráva sa na všetkých slúchadlách. Hlasitosť nastavte na každých zvlášť.",
            stop: "Zastaviť",
            failed: "Nepodarilo sa prehrávať na všetkých slúchadlách. Skontrolujte, či sú pripojené.",
            autoToggle: "Automaticky prehrávať na všetkých slúchadlách",
            autoCaption: "Keď sa pripoja dvoje alebo viac slúchadiel, zvuk ide do všetkých a výrez to oznámi.",
            noticeTitle: "Všetky slúchadlá",
            includeFormat: "Zdieľať s %@",
            undecidedCaption: "Nedá sa zistiť, či ide o slúchadlá alebo reproduktor. Zdieľajte len so slúchadlami.",
            missingFormat: "Neprehráva sa na %@",
            restoreFailed: "Zvuk sa nepodarilo vrátiť. Vyberte výstup vyššie.")
        case .cs: return .init(
            playFormat: "Přehrávat na všech sluchátkách (%d)",
            playHelp: "Posílá zvuk Macu do všech připojených sluchátek najednou.",
            sharingCaption: "Přehrává se na všech sluchátkách. Hlasitost nastavte na každých zvlášť.",
            stop: "Zastavit",
            failed: "Nepodařilo se přehrávat na všech sluchátkách. Zkontrolujte, že jsou připojená.",
            autoToggle: "Automaticky přehrávat na všech sluchátkách",
            autoCaption: "Když se připojí dvoje nebo více sluchátek, zvuk jde do všech a Dynamic Island to oznámí.",
            noticeTitle: "Všechna sluchátka",
            includeFormat: "Sdílet s %@",
            undecidedCaption: "Nelze zjistit, zda jde o sluchátka, nebo reproduktor. Sdílejte jen se sluchátky.",
            missingFormat: "Nepřehrává se na %@",
            restoreFailed: "Zvuk se nepodařilo vrátit. Vyberte výstup výše.")
        case .de: return .init(
            playFormat: "Auf allen Kopfhörern abspielen (%d)",
            playHelp: "Sendet den Ton des Mac gleichzeitig an alle verbundenen Kopfhörer.",
            sharingCaption: "Wird auf allen Kopfhörern abgespielt. Lautstärke an jedem Kopfhörer einstellen.",
            stop: "Stoppen",
            failed: "Wiedergabe auf allen Kopfhörern fehlgeschlagen. Prüfe, ob sie verbunden sind.",
            autoToggle: "Automatisch auf allen Kopfhörern abspielen",
            autoCaption: "Sobald zwei oder mehr Kopfhörer verbunden sind, geht der Ton an alle und die Notch zeigt es an.",
            noticeTitle: "Alle Kopfhörer",
            includeFormat: "Mit %@ teilen",
            undecidedCaption: "Unklar, ob das Kopfhörer oder ein Lautsprecher sind. Nur mit Kopfhörern teilen.",
            missingFormat: "Kein Ton auf %@",
            restoreFailed: "Der Ton konnte nicht zurückgeholt werden. Wähle oben eine Ausgabe.")
        case .fr: return .init(
            playFormat: "Lire sur tous les écouteurs (%d)",
            playHelp: "Envoie le son du Mac vers tous les écouteurs connectés en même temps.",
            sharingCaption: "Lecture sur tous les écouteurs. Réglez le volume sur chacun d’eux.",
            stop: "Arrêter",
            failed: "Impossible de lire sur tous les écouteurs. Vérifiez qu’ils sont connectés.",
            autoToggle: "Lire automatiquement sur tous les écouteurs",
            autoCaption: "Quand deux écouteurs ou plus se connectent, le son va vers tous et l’encoche l’indique.",
            noticeTitle: "Tous les écouteurs",
            includeFormat: "Partager avec %@",
            undecidedCaption: "Impossible de savoir s’il s’agit d’écouteurs ou d’un haut-parleur. Partagez seulement avec des écouteurs.",
            missingFormat: "Pas de son sur %@",
            restoreFailed: "Impossible de rétablir le son. Choisissez une sortie ci-dessus.")
        case .it: return .init(
            playFormat: "Riproduci su tutte le cuffie (%d)",
            playHelp: "Invia l’audio del Mac a tutte le cuffie collegate contemporaneamente.",
            sharingCaption: "Riproduzione su tutte le cuffie. Regola il volume su ciascuna.",
            stop: "Interrompi",
            failed: "Impossibile riprodurre su tutte le cuffie. Controlla che siano collegate.",
            autoToggle: "Riproduci automaticamente su tutte le cuffie",
            autoCaption: "Quando si collegano due o più cuffie, l’audio va a tutte e il notch lo segnala.",
            noticeTitle: "Tutte le cuffie",
            includeFormat: "Condividi con %@",
            undecidedCaption: "Non è chiaro se siano cuffie o un altoparlante. Condividi solo con le cuffie.",
            missingFormat: "Nessun audio su %@",
            restoreFailed: "Impossibile riportare l’audio. Scegli un’uscita qui sopra.")
        case .ja: return .init(
            playFormat: "すべてのヘッドフォンで再生（%d）",
            playHelp: "Macのサウンドを接続中のすべてのヘッドフォンに同時に送ります。",
            sharingCaption: "すべてのヘッドフォンで再生中です。音量は各ヘッドフォンで調整してください。",
            stop: "停止",
            failed: "すべてのヘッドフォンで再生できませんでした。接続を確認してください。",
            autoToggle: "すべてのヘッドフォンで自動再生",
            autoCaption: "2台以上のヘッドフォンが接続されると、すべてで再生し、ノッチでお知らせします。",
            noticeTitle: "すべてのヘッドフォン",
            includeFormat: "%@ と共有",
            undecidedCaption: "ヘッドフォンかスピーカーか判別できません。ヘッドフォンの場合のみ共有してください。",
            missingFormat: "%@ では再生されていません",
            restoreFailed: "サウンドを戻せませんでした。上で出力を選んでください。")
        case .ko: return .init(
            playFormat: "모든 헤드폰에서 재생 (%d)",
            playHelp: "Mac의 사운드를 연결된 모든 헤드폰으로 동시에 보냅니다.",
            sharingCaption: "모든 헤드폰에서 재생 중입니다. 음량은 각 헤드폰에서 조절하세요.",
            stop: "중지",
            failed: "모든 헤드폰에서 재생할 수 없습니다. 연결되어 있는지 확인하세요.",
            autoToggle: "모든 헤드폰에서 자동 재생",
            autoCaption: "헤드폰이 두 개 이상 연결되면 모두에서 소리가 나고 노치에 알려 줍니다.",
            noticeTitle: "모든 헤드폰",
            includeFormat: "%@와(과) 공유",
            undecidedCaption: "헤드폰인지 스피커인지 알 수 없습니다. 헤드폰일 때만 공유하세요.",
            missingFormat: "%@에서 재생되지 않음",
            restoreFailed: "사운드를 되돌리지 못했습니다. 위에서 출력을 선택하세요.")
        case .uk: return .init(
            playFormat: "Відтворювати в усіх навушниках (%d)",
            playHelp: "Передає звук Mac в усі під’єднані навушники одночасно.",
            sharingCaption: "Звук іде в усі навушники. Гучність регулюється на кожних навушниках.",
            stop: "Зупинити",
            failed: "Не вдалося відтворити в усіх навушниках. Перевірте, що їх під’єднано.",
            autoToggle: "Автоматично відтворювати в усіх навушниках",
            autoCaption: "Коли під’єднано двоє чи більше навушників, звук іде в усі, а виріз повідомляє про це.",
            noticeTitle: "Усі навушники",
            includeFormat: "Додати %@",
            undecidedCaption: "Не вдається визначити, навушники це чи колонка. Додавайте лише навушники.",
            missingFormat: "Немає звуку в %@",
            restoreFailed: "Не вдалося повернути звук. Виберіть вихід вище.")
        case .zhHans: return .init(
            playFormat: "在所有耳机上播放（%d）",
            playHelp: "将 Mac 的声音同时发送到所有已连接的耳机。",
            sharingCaption: "正在所有耳机上播放。请在每副耳机上调节音量。",
            stop: "停止",
            failed: "无法在所有耳机上播放。请检查它们是否已连接。",
            autoToggle: "自动在所有耳机上播放",
            autoCaption: "连接两副或更多耳机时，声音会同时发送到所有耳机，并在刘海处提示。",
            noticeTitle: "所有耳机",
            includeFormat: "与 %@ 共享",
            undecidedCaption: "无法判断这是耳机还是扬声器。只与耳机共享。",
            missingFormat: "%@ 上没有声音",
            restoreFailed: "无法将声音切回。请在上方选择输出设备。")
        case .zhTW: return .init(
            playFormat: "在所有耳機上播放（%d）",
            playHelp: "將 Mac 的聲音同時傳送到所有已連接的耳機。",
            sharingCaption: "正在所有耳機上播放。請在每副耳機上調整音量。",
            stop: "停止",
            failed: "無法在所有耳機上播放。請檢查是否已連接。",
            autoToggle: "自動在所有耳機上播放",
            autoCaption: "連接兩副或更多耳機時，聲音會同時傳送到所有耳機，並在瀏海處提示。",
            noticeTitle: "所有耳機",
            includeFormat: "與 %@ 共享",
            undecidedCaption: "無法判斷這是耳機還是揚聲器。只與耳機共享。",
            missingFormat: "%@ 上沒有聲音",
            restoreFailed: "無法將聲音切回。請在上方選擇輸出裝置。")
        case .zhHK: return .init(
            playFormat: "在所有耳機上播放（%d）",
            playHelp: "將 Mac 的聲音同時傳送到所有已連接的耳機。",
            sharingCaption: "正在所有耳機上播放。請在每對耳機上調校音量。",
            stop: "停止",
            failed: "無法在所有耳機上播放。請檢查是否已連接。",
            autoToggle: "自動在所有耳機上播放",
            autoCaption: "連接兩對或更多耳機時，聲音會同時傳送到所有耳機，並在瀏海處提示。",
            noticeTitle: "所有耳機",
            includeFormat: "與 %@ 共享",
            undecidedCaption: "無法判斷這是耳機還是喇叭。只與耳機共享。",
            missingFormat: "%@ 上沒有聲音",
            restoreFailed: "無法將聲音切回。請在上方選擇輸出裝置。")
        }
    }
}
