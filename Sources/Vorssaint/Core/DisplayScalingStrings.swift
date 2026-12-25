// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for flexible scaling. Same contract as the other FeatureStrings
/// structs: memberwise init with labeled arguments in declaration order, one
/// static per language, all in this file. `%d` takes a number, `%@` a display
/// name; counts are phrased as "label: n" so no language needs plural forms.
struct DisplayScalingStrings {
    let pageTitle: String
    let hubDescription: String
    let enable: String
    let enableCaption: String
    let smallestSize: String
    let smallestSizeCaption: String
    let percentOfNativeFormat: String
    let noDisplays: String
    let unnamedDisplay: String
    let nativeFormat: String
    let stateNone: String
    let stateVorssaintFormat: String
    let stateForeignFormat: String
    let install: String
    let update: String
    let replace: String
    let remove: String
    let replaceCaption: String
    let installedNote: String
    let removedNote: String
    let failedNote: String
    let installPromptFormat: String
    let removePromptFormat: String
    let uninstallPrompt: String
    let installedReconnectedNote: String
    let removedReconnectedNote: String
    let replaceBlockedFormat: String
    let uninstallFailed: String
    let cannotExtend: String

    func percentOfNative(_ percent: Int) -> String { String(format: percentOfNativeFormat, percent) }
    func native(_ width: Int, _ height: Int) -> String { String(format: nativeFormat, width, height) }
    func installPrompt(_ name: String) -> String { String(format: installPromptFormat, name) }
    func replaceBlocked(_ path: String) -> String { String(format: replaceBlockedFormat, path) }
    func removePrompt(_ name: String) -> String { String(format: removePromptFormat, name) }

    func state(_ state: DisplayScalingOverrideState) -> String {
        switch state {
        case .none: return stateNone
        case .vorssaint(let sizes): return String(format: stateVorssaintFormat, sizes)
        case .foreign(let sizes): return String(format: stateForeignFormat, sizes)
        }
    }
}

extension FeatureStrings {
    static func displayScaling(_ language: AppLanguage) -> DisplayScalingStrings {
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
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .uk: return .uk
        }
    }
}

extension DisplayScalingStrings {
    static let enUS = DisplayScalingStrings(
        pageTitle: "Flexible scaling",
        hubDescription: "Gives external monitors sharp HiDPI sizes in small steps, so you can pick exactly how big the interface looks.",
        enable: "Show flexible scaling for external displays",
        enableCaption: "Installing sizes asks for your administrator password and writes a display override in /Library/Displays. It applies to every display of the same model.",
        smallestSize: "Smallest size",
        smallestSizeCaption: "The list runs from this size up to the native resolution, or up to 4096 points wide on larger displays, one step per percent. macOS can leave out the largest sizes.",
        percentOfNativeFormat: "%d%% of native",
        noDisplays: "No external display that can be scaled is connected.",
        unnamedDisplay: "External display",
        nativeFormat: "Native %d × %d",
        stateNone: "macOS default sizes.",
        stateVorssaintFormat: "HiDPI sizes from Vorssaint: %d",
        stateForeignFormat: "Sizes set by another app or by hand. HiDPI sizes: %d",
        install: "Install HiDPI sizes",
        update: "Update",
        replace: "Replace",
        remove: "Remove",
        replaceCaption: "The current file is kept and put back when you remove Vorssaint’s sizes.",
        installedNote: "Done. Disconnect and reconnect the display, or log out, and pick a size with Resolution under Displays or in System Settings › Displays.",
        removedNote: "Removed. The display returns to its previous sizes after it reconnects.",
        failedNote: "Nothing was changed.",
        installPromptFormat: "Vorssaint wants to install HiDPI sizes for %@.",
        removePromptFormat: "Vorssaint wants to remove its HiDPI sizes for %@.",
        uninstallPrompt: "Vorssaint wants to remove the HiDPI sizes it installed for your displays.",
        installedReconnectedNote: "Done. The display reconnected briefly and now offers the new sizes.",
        removedReconnectedNote: "Removed. The display reconnected briefly and is back to its previous sizes.",
        replaceBlockedFormat: "Vorssaint keeps one replaced file per model, and an older one is already waiting at %@. Move it elsewhere to replace the current file.",
        uninstallFailed: "The HiDPI display sizes could not be removed, so Vorssaint is still installed. Try again and allow the password request.",
        cannotExtend: "This monitor already has a settings file that Vorssaint cannot add sizes to."
    )

    static let ptBR = DisplayScalingStrings(
        pageTitle: "Escala flexível",
        hubDescription: "Dá aos monitores externos tamanhos HiDPI nítidos em pequenos passos, para você escolher exatamente o tamanho da interface.",
        enable: "Mostrar escala flexível para monitores externos",
        enableCaption: "Instalar tamanhos pede a senha de administrador e grava uma substituição de monitor em /Library/Displays. Vale para todos os monitores do mesmo modelo.",
        smallestSize: "Menor tamanho",
        smallestSizeCaption: "A lista vai deste tamanho até a resolução nativa, ou até 4096 pontos de largura em monitores maiores, um passo por porcento. O macOS pode deixar de fora os maiores.",
        percentOfNativeFormat: "%d%% da nativa",
        noDisplays: "Nenhum monitor externo que possa ser escalado está conectado.",
        unnamedDisplay: "Monitor externo",
        nativeFormat: "Nativa %d × %d",
        stateNone: "Tamanhos padrão do macOS.",
        stateVorssaintFormat: "Tamanhos HiDPI do Vorssaint: %d",
        stateForeignFormat: "Tamanhos definidos por outro app ou manualmente. Tamanhos HiDPI: %d",
        install: "Instalar tamanhos HiDPI",
        update: "Atualizar",
        replace: "Substituir",
        remove: "Remover",
        replaceCaption: "O arquivo atual é guardado e volta quando você remover os tamanhos do Vorssaint.",
        installedNote: "Pronto. Desconecte e reconecte o monitor, ou encerre a sessão, e escolha um tamanho em Resolução, em Telas, ou em Ajustes do Sistema › Telas.",
        removedNote: "Removido. O monitor volta aos tamanhos anteriores depois de reconectar.",
        failedNote: "Nada foi alterado.",
        installPromptFormat: "O Vorssaint quer instalar tamanhos HiDPI para %@.",
        removePromptFormat: "O Vorssaint quer remover os tamanhos HiDPI de %@.",
        uninstallPrompt: "O Vorssaint quer remover os tamanhos HiDPI que instalou para seus monitores.",
        installedReconnectedNote: "Pronto. O monitor reconectou por um instante e já oferece os novos tamanhos.",
        removedReconnectedNote: "Removido. O monitor reconectou por um instante e voltou aos tamanhos anteriores.",
        replaceBlockedFormat: "O Vorssaint guarda um arquivo substituído por modelo, e um mais antigo já está em %@. Mova-o para outro lugar para substituir o arquivo atual.",
        uninstallFailed: "Não foi possível remover os tamanhos HiDPI dos monitores, então o Vorssaint continua instalado. Tente de novo e permita o pedido de senha.",
        cannotExtend: "Este monitor já tem um arquivo de ajustes ao qual o Vorssaint não consegue adicionar tamanhos."
    )

    static let tr = DisplayScalingStrings(
        pageTitle: "Esnek ölçekleme",
        hubDescription: "Harici monitörlere küçük adımlarla keskin HiDPI boyutları verir, böylece arayüzün ne kadar büyük görüneceğini tam olarak seçebilirsiniz.",
        enable: "Harici ekranlar için esnek ölçeklemeyi göster",
        enableCaption: "Boyut yüklemek yönetici parolanızı ister ve /Library/Displays içine bir ekran geçersiz kılma dosyası yazar. Aynı modeldeki tüm ekranlara uygulanır.",
        smallestSize: "En küçük boyut",
        smallestSizeCaption: "Liste bu boyuttan yerel çözünürlüğe, daha büyük ekranlarda ise 4096 nokta genişliğe kadar, yüzde başına bir adımla ilerler. macOS en büyük boyutları listelemeyebilir.",
        percentOfNativeFormat: "Yerelin %%%d kadarı",
        noDisplays: "Ölçeklenebilen bir harici ekran bağlı değil.",
        unnamedDisplay: "Harici ekran",
        nativeFormat: "Yerel %d × %d",
        stateNone: "macOS varsayılan boyutları.",
        stateVorssaintFormat: "Vorssaint HiDPI boyutları: %d",
        stateForeignFormat: "Boyutlar başka bir uygulama veya elle ayarlanmış. HiDPI boyutları: %d",
        install: "HiDPI boyutlarını yükle",
        update: "Güncelle",
        replace: "Değiştir",
        remove: "Kaldır",
        replaceCaption: "Mevcut dosya saklanır ve Vorssaint boyutlarını kaldırdığınızda geri konur.",
        installedNote: "Tamam. Ekranın bağlantısını kesip yeniden bağlayın veya oturumu kapatın, ardından Ekranlar altındaki Çözünürlük’ten veya Sistem Ayarları › Ekranlar’dan bir boyut seçin.",
        removedNote: "Kaldırıldı. Ekran yeniden bağlandığında önceki boyutlarına döner.",
        failedNote: "Hiçbir şey değiştirilmedi.",
        installPromptFormat: "Vorssaint, %@ için HiDPI boyutları yüklemek istiyor.",
        removePromptFormat: "Vorssaint, %@ için HiDPI boyutlarını kaldırmak istiyor.",
        uninstallPrompt: "Vorssaint, ekranlarınız için yüklediği HiDPI boyutlarını kaldırmak istiyor.",
        installedReconnectedNote: "Tamam. Ekran kısa süreliğine yeniden bağlandı ve artık yeni boyutları sunuyor.",
        removedReconnectedNote: "Kaldırıldı. Ekran kısa süreliğine yeniden bağlandı ve önceki boyutlarına döndü.",
        replaceBlockedFormat: "Vorssaint her model için değiştirilen bir dosya saklar ve daha eski bir dosya zaten şurada bekliyor: %@. Geçerli dosyayı değiştirmek için onu başka bir yere taşıyın.",
        uninstallFailed: "HiDPI ekran boyutları kaldırılamadı, bu yüzden Vorssaint hâlâ yüklü. Yeniden deneyin ve parola isteğine izin verin.",
        cannotExtend: "Bu monitörün, Vorssaint’in boyut ekleyemediği bir ayar dosyası zaten var."
    )

    static let ru = DisplayScalingStrings(
        pageTitle: "Гибкое масштабирование",
        hubDescription: "Даёт внешним мониторам чёткие размеры HiDPI с мелким шагом, чтобы вы точно выбрали размер интерфейса.",
        enable: "Показывать гибкое масштабирование для внешних дисплеев",
        enableCaption: "Установка размеров запрашивает пароль администратора и записывает переопределение дисплея в /Library/Displays. Оно действует на все дисплеи той же модели.",
        smallestSize: "Наименьший размер",
        smallestSizeCaption: "Список идёт от этого размера до родного разрешения, а на более крупных дисплеях до ширины 4096 точек, с шагом в один процент. Самые большие размеры macOS может не предложить.",
        percentOfNativeFormat: "%d%% от родного",
        noDisplays: "Не подключён внешний дисплей, который можно масштабировать.",
        unnamedDisplay: "Внешний дисплей",
        nativeFormat: "Родное %d × %d",
        stateNone: "Стандартные размеры macOS.",
        stateVorssaintFormat: "Размеры HiDPI от Vorssaint: %d",
        stateForeignFormat: "Размеры задало другое приложение или вручную. Размеры HiDPI: %d",
        install: "Установить размеры HiDPI",
        update: "Обновить",
        replace: "Заменить",
        remove: "Удалить",
        replaceCaption: "Текущий файл сохраняется и возвращается, когда вы удалите размеры Vorssaint.",
        installedNote: "Готово. Отключите и снова подключите дисплей или выйдите из системы и выберите размер в пункте «Разрешение» раздела «Экраны» или в Системных настройках › Дисплеи.",
        removedNote: "Удалено. После переподключения дисплей вернётся к прежним размерам.",
        failedNote: "Ничего не изменено.",
        installPromptFormat: "Vorssaint хочет установить размеры HiDPI для %@.",
        removePromptFormat: "Vorssaint хочет удалить свои размеры HiDPI для %@.",
        uninstallPrompt: "Vorssaint хочет удалить размеры HiDPI, установленные для ваших дисплеев.",
        installedReconnectedNote: "Готово. Дисплей ненадолго переподключился и теперь предлагает новые размеры.",
        removedReconnectedNote: "Удалено. Дисплей ненадолго переподключился и вернулся к прежним размерам.",
        replaceBlockedFormat: "Vorssaint хранит по одному заменённому файлу на модель, и более старый уже лежит здесь: %@. Переместите его, чтобы заменить текущий файл.",
        uninstallFailed: "Не удалось удалить размеры HiDPI для дисплеев, поэтому Vorssaint остаётся установленным. Повторите попытку и разрешите запрос пароля.",
        cannotExtend: "У этого монитора уже есть файл настроек, в который Vorssaint не может добавить размеры."
    )

    static let es = DisplayScalingStrings(
        pageTitle: "Escalado flexible",
        hubDescription: "Da a los monitores externos tamaños HiDPI nítidos en pasos pequeños, para que elijas exactamente cuánto ocupa la interfaz.",
        enable: "Mostrar escalado flexible para pantallas externas",
        enableCaption: "Instalar tamaños pide tu contraseña de administrador y escribe una anulación de pantalla en /Library/Displays. Se aplica a todas las pantallas del mismo modelo.",
        smallestSize: "Tamaño más pequeño",
        smallestSizeCaption: "La lista va desde este tamaño hasta la resolución nativa, o hasta 4096 puntos de ancho en pantallas más grandes, un paso por cada porcentaje. macOS puede omitir los más grandes.",
        percentOfNativeFormat: "%d %% de la nativa",
        noDisplays: "No hay conectada ninguna pantalla externa que se pueda escalar.",
        unnamedDisplay: "Pantalla externa",
        nativeFormat: "Nativa %d × %d",
        stateNone: "Tamaños predeterminados de macOS.",
        stateVorssaintFormat: "Tamaños HiDPI de Vorssaint: %d",
        stateForeignFormat: "Tamaños definidos por otra app o a mano. Tamaños HiDPI: %d",
        install: "Instalar tamaños HiDPI",
        update: "Actualizar",
        replace: "Sustituir",
        remove: "Quitar",
        replaceCaption: "El archivo actual se guarda y vuelve cuando quites los tamaños de Vorssaint.",
        installedNote: "Listo. Desconecta y vuelve a conectar la pantalla, o cierra sesión, y elige un tamaño en Resolución, en Pantallas, o en Ajustes del Sistema › Pantallas.",
        removedNote: "Quitado. La pantalla vuelve a sus tamaños anteriores al reconectarse.",
        failedNote: "No se cambió nada.",
        installPromptFormat: "Vorssaint quiere instalar tamaños HiDPI para %@.",
        removePromptFormat: "Vorssaint quiere quitar sus tamaños HiDPI de %@.",
        uninstallPrompt: "Vorssaint quiere quitar los tamaños HiDPI que instaló para tus pantallas.",
        installedReconnectedNote: "Listo. La pantalla se reconectó un momento y ya ofrece los nuevos tamaños.",
        removedReconnectedNote: "Quitado. La pantalla se reconectó un momento y volvió a sus tamaños anteriores.",
        replaceBlockedFormat: "Vorssaint guarda un archivo reemplazado por modelo, y ya hay uno anterior en %@. Muévelo a otro lugar para reemplazar el archivo actual.",
        uninstallFailed: "No se pudieron quitar los tamaños HiDPI de las pantallas, así que Vorssaint sigue instalado. Inténtalo de nuevo y permite la solicitud de contraseña.",
        cannotExtend: "Este monitor ya tiene un archivo de ajustes al que Vorssaint no puede añadir tamaños."
    )

    static let sk = DisplayScalingStrings(
        pageTitle: "Flexibilné škálovanie",
        hubDescription: "Dá externým monitorom ostré veľkosti HiDPI v malých krokoch, aby ste presne zvolili veľkosť rozhrania.",
        enable: "Zobraziť flexibilné škálovanie pre externé displeje",
        enableCaption: "Inštalácia veľkostí si vyžiada heslo správcu a zapíše prepis displeja do /Library/Displays. Platí pre všetky displeje rovnakého modelu.",
        smallestSize: "Najmenšia veľkosť",
        smallestSizeCaption: "Zoznam ide od tejto veľkosti po natívne rozlíšenie, na väčších displejoch po šírku 4096 bodov, jeden krok na percento. macOS môže najväčšie veľkosti vynechať.",
        percentOfNativeFormat: "%d %% natívneho",
        noDisplays: "Nie je pripojený žiadny externý displej, ktorý sa dá škálovať.",
        unnamedDisplay: "Externý displej",
        nativeFormat: "Natívne %d × %d",
        stateNone: "Predvolené veľkosti macOS.",
        stateVorssaintFormat: "Veľkosti HiDPI od Vorssaintu: %d",
        stateForeignFormat: "Veľkosti nastavila iná aplikácia alebo ručne. Veľkosti HiDPI: %d",
        install: "Nainštalovať veľkosti HiDPI",
        update: "Aktualizovať",
        replace: "Nahradiť",
        remove: "Odstrániť",
        replaceCaption: "Súčasný súbor sa uchová a vráti sa, keď odstránite veľkosti Vorssaintu.",
        installedNote: "Hotovo. Odpojte a znova pripojte displej alebo sa odhláste a vyberte veľkosť v položke Rozlíšenie v časti Displeje alebo v Systémových nastaveniach › Displeje.",
        removedNote: "Odstránené. Po opätovnom pripojení sa displej vráti k predchádzajúcim veľkostiam.",
        failedNote: "Nič sa nezmenilo.",
        installPromptFormat: "Vorssaint chce nainštalovať veľkosti HiDPI pre %@.",
        removePromptFormat: "Vorssaint chce odstrániť svoje veľkosti HiDPI pre %@.",
        uninstallPrompt: "Vorssaint chce odstrániť veľkosti HiDPI, ktoré nainštaloval pre vaše displeje.",
        installedReconnectedNote: "Hotovo. Displej sa nakrátko znova pripojil a ponúka nové veľkosti.",
        removedReconnectedNote: "Odstránené. Displej sa nakrátko znova pripojil a má späť predchádzajúce veľkosti.",
        replaceBlockedFormat: "Vorssaint uchováva jeden nahradený súbor na model a starší už čaká tu: %@. Ak chcete nahradiť aktuálny súbor, presuňte ho inam.",
        uninstallFailed: "Veľkosti HiDPI pre displeje sa nepodarilo odstrániť, preto je Vorssaint stále nainštalovaný. Skúste to znova a povoľte žiadosť o heslo.",
        cannotExtend: "Tento monitor už má súbor nastavení, do ktorého Vorssaint nemôže pridať veľkosti."
    )

    static let de = DisplayScalingStrings(
        pageTitle: "Flexible Skalierung",
        hubDescription: "Gibt externen Monitoren scharfe HiDPI-Größen in kleinen Schritten, damit du genau wählst, wie groß die Oberfläche wirkt.",
        enable: "Flexible Skalierung für externe Displays anzeigen",
        enableCaption: "Das Installieren fragt nach deinem Administratorpasswort und schreibt eine Display-Überschreibung nach /Library/Displays. Sie gilt für alle Displays desselben Modells.",
        smallestSize: "Kleinste Größe",
        smallestSizeCaption: "Die Liste reicht von dieser Größe bis zur nativen Auflösung, bei größeren Displays bis zu einer Breite von 4096 Punkten, in Schritten von einem Prozent. macOS kann die größten Größen weglassen.",
        percentOfNativeFormat: "%d %% der nativen",
        noDisplays: "Kein skalierbares externes Display angeschlossen.",
        unnamedDisplay: "Externes Display",
        nativeFormat: "Nativ %d × %d",
        stateNone: "Standardgrößen von macOS.",
        stateVorssaintFormat: "HiDPI-Größen von Vorssaint: %d",
        stateForeignFormat: "Größen von einer anderen App oder von Hand festgelegt. HiDPI-Größen: %d",
        install: "HiDPI-Größen installieren",
        update: "Aktualisieren",
        replace: "Ersetzen",
        remove: "Entfernen",
        replaceCaption: "Die aktuelle Datei bleibt erhalten und kommt zurück, wenn du die Größen von Vorssaint entfernst.",
        installedNote: "Fertig. Trenne das Display und schließe es wieder an oder melde dich ab, und wähle dann eine Größe bei Auflösung unter Displays oder in Systemeinstellungen › Displays.",
        removedNote: "Entfernt. Nach dem erneuten Verbinden hat das Display wieder seine vorherigen Größen.",
        failedNote: "Es wurde nichts geändert.",
        installPromptFormat: "Vorssaint möchte HiDPI-Größen für %@ installieren.",
        removePromptFormat: "Vorssaint möchte seine HiDPI-Größen für %@ entfernen.",
        uninstallPrompt: "Vorssaint möchte die HiDPI-Größen entfernen, die es für deine Displays installiert hat.",
        installedReconnectedNote: "Fertig. Das Display wurde kurz neu verbunden und bietet jetzt die neuen Größen an.",
        removedReconnectedNote: "Entfernt. Das Display wurde kurz neu verbunden und hat wieder seine vorherigen Größen.",
        replaceBlockedFormat: "Vorssaint bewahrt pro Modell eine ersetzte Datei auf, und eine ältere liegt bereits hier: %@. Verschiebe sie, um die aktuelle Datei zu ersetzen.",
        uninstallFailed: "Die HiDPI-Größen der Displays konnten nicht entfernt werden, daher ist Vorssaint noch installiert. Versuche es erneut und erlaube die Passwortabfrage.",
        cannotExtend: "Für diesen Monitor gibt es schon eine Einstellungsdatei, der Vorssaint keine Größen hinzufügen kann."
    )

    static let fr = DisplayScalingStrings(
        pageTitle: "Mise à l’échelle flexible",
        hubDescription: "Donne aux moniteurs externes des tailles HiDPI nettes par petits pas, pour choisir exactement la taille de l’interface.",
        enable: "Afficher la mise à l’échelle flexible des écrans externes",
        enableCaption: "L’installation des tailles demande votre mot de passe administrateur et écrit un remplacement d’écran dans /Library/Displays. Il s’applique à tous les écrans du même modèle.",
        smallestSize: "Plus petite taille",
        smallestSizeCaption: "La liste va de cette taille jusqu’à la résolution native, ou jusqu’à 4096 points de large sur les écrans plus grands, par pas de 1 %. macOS peut omettre les plus grandes.",
        percentOfNativeFormat: "%d %% de la native",
        noDisplays: "Aucun écran externe redimensionnable n’est connecté.",
        unnamedDisplay: "Écran externe",
        nativeFormat: "Native %d × %d",
        stateNone: "Tailles par défaut de macOS.",
        stateVorssaintFormat: "Tailles HiDPI de Vorssaint : %d",
        stateForeignFormat: "Tailles définies par une autre app ou à la main. Tailles HiDPI : %d",
        install: "Installer les tailles HiDPI",
        update: "Mettre à jour",
        replace: "Remplacer",
        remove: "Supprimer",
        replaceCaption: "Le fichier actuel est conservé et remis en place quand vous supprimez les tailles de Vorssaint.",
        installedNote: "Terminé. Débranchez puis rebranchez l’écran, ou fermez la session, puis choisissez une taille dans Résolution, sous Écrans, ou dans Réglages Système › Moniteurs.",
        removedNote: "Supprimé. L’écran retrouve ses tailles précédentes après reconnexion.",
        failedNote: "Rien n’a été modifié.",
        installPromptFormat: "Vorssaint veut installer des tailles HiDPI pour %@.",
        removePromptFormat: "Vorssaint veut supprimer ses tailles HiDPI pour %@.",
        uninstallPrompt: "Vorssaint veut supprimer les tailles HiDPI installées pour vos écrans.",
        installedReconnectedNote: "Terminé. L’écran s’est reconnecté un instant et propose maintenant les nouvelles tailles.",
        removedReconnectedNote: "Supprimé. L’écran s’est reconnecté un instant et a retrouvé ses tailles précédentes.",
        replaceBlockedFormat: "Vorssaint conserve un fichier remplacé par modèle, et un plus ancien se trouve déjà ici : %@. Déplacez-le pour remplacer le fichier actuel.",
        uninstallFailed: "Impossible de supprimer les tailles HiDPI des écrans, Vorssaint est donc toujours installé. Réessayez et acceptez la demande de mot de passe.",
        cannotExtend: "Ce moniteur a déjà un fichier de réglages auquel Vorssaint ne peut pas ajouter de tailles."
    )

    static let it = DisplayScalingStrings(
        pageTitle: "Ridimensionamento flessibile",
        hubDescription: "Dà ai monitor esterni dimensioni HiDPI nitide a piccoli passi, così scegli esattamente quanto è grande l’interfaccia.",
        enable: "Mostra il ridimensionamento flessibile per i monitor esterni",
        enableCaption: "L’installazione delle dimensioni chiede la password di amministratore e scrive una sostituzione del monitor in /Library/Displays. Vale per tutti i monitor dello stesso modello.",
        smallestSize: "Dimensione minima",
        smallestSizeCaption: "L’elenco va da questa dimensione fino alla risoluzione nativa, o fino a 4096 punti di larghezza sugli schermi più grandi, un passo per ogni punto percentuale. macOS può escludere le più grandi.",
        percentOfNativeFormat: "%d%% della nativa",
        noDisplays: "Nessun monitor esterno ridimensionabile collegato.",
        unnamedDisplay: "Monitor esterno",
        nativeFormat: "Nativa %d × %d",
        stateNone: "Dimensioni predefinite di macOS.",
        stateVorssaintFormat: "Dimensioni HiDPI di Vorssaint: %d",
        stateForeignFormat: "Dimensioni impostate da un’altra app o a mano. Dimensioni HiDPI: %d",
        install: "Installa dimensioni HiDPI",
        update: "Aggiorna",
        replace: "Sostituisci",
        remove: "Rimuovi",
        replaceCaption: "Il file attuale viene conservato e rimesso al suo posto quando rimuovi le dimensioni di Vorssaint.",
        installedNote: "Fatto. Scollega e ricollega il monitor, o esci dalla sessione, e scegli una dimensione in Risoluzione, sotto Schermi, o in Impostazioni di Sistema › Schermi.",
        removedNote: "Rimosso. Il monitor torna alle dimensioni precedenti dopo la riconnessione.",
        failedNote: "Non è stato modificato nulla.",
        installPromptFormat: "Vorssaint vuole installare dimensioni HiDPI per %@.",
        removePromptFormat: "Vorssaint vuole rimuovere le sue dimensioni HiDPI per %@.",
        uninstallPrompt: "Vorssaint vuole rimuovere le dimensioni HiDPI installate per i tuoi monitor.",
        installedReconnectedNote: "Fatto. Il monitor si è ricollegato per un attimo e ora offre le nuove dimensioni.",
        removedReconnectedNote: "Rimosso. Il monitor si è ricollegato per un attimo ed è tornato alle dimensioni precedenti.",
        replaceBlockedFormat: "Vorssaint conserva un file sostituito per modello e uno precedente è già qui: %@. Spostalo altrove per sostituire il file attuale.",
        uninstallFailed: "Impossibile rimuovere le dimensioni HiDPI dei monitor, quindi Vorssaint è ancora installato. Riprova e consenti la richiesta della password.",
        cannotExtend: "Questo monitor ha già un file di impostazioni a cui Vorssaint non può aggiungere dimensioni."
    )

    static let ja = DisplayScalingStrings(
        pageTitle: "フレキシブルスケーリング",
        hubDescription: "外部モニタにくっきりした HiDPI サイズを細かい刻みで追加し、画面表示の大きさを細かく選べるようにします。",
        enable: "外部ディスプレイのフレキシブルスケーリングを表示",
        enableCaption: "サイズのインストールには管理者パスワードが必要で、/Library/Displays にディスプレイのオーバーライドを書き込みます。同じ機種のすべてのディスプレイに適用されます。",
        smallestSize: "最小サイズ",
        smallestSizeCaption: "このサイズからネイティブ解像度まで、より大きなディスプレイでは幅 4096 ポイントまで、1% 刻みで並びます。最も大きいサイズは macOS が表示しないことがあります。",
        percentOfNativeFormat: "ネイティブの %d%%",
        noDisplays: "スケーリングできる外部ディスプレイが接続されていません。",
        unnamedDisplay: "外部ディスプレイ",
        nativeFormat: "ネイティブ %d × %d",
        stateNone: "macOS の標準サイズ。",
        stateVorssaintFormat: "Vorssaint の HiDPI サイズ：%d",
        stateForeignFormat: "ほかのアプリか手動で設定されたサイズ。HiDPI サイズ：%d",
        install: "HiDPI サイズをインストール",
        update: "更新",
        replace: "置き換える",
        remove: "削除",
        replaceCaption: "現在のファイルは保管され、Vorssaint のサイズを削除すると元に戻ります。",
        installedNote: "完了しました。ディスプレイを抜き差しするかログアウトしてから、「ディスプレイ」の「解像度」またはシステム設定 › ディスプレイでサイズを選んでください。",
        removedNote: "削除しました。再接続するとディスプレイは以前のサイズに戻ります。",
        failedNote: "何も変更されませんでした。",
        installPromptFormat: "Vorssaint が %@ に HiDPI サイズをインストールしようとしています。",
        removePromptFormat: "Vorssaint が %@ の HiDPI サイズを削除しようとしています。",
        uninstallPrompt: "Vorssaint がディスプレイ用にインストールした HiDPI サイズを削除しようとしています。",
        installedReconnectedNote: "完了しました。ディスプレイが一瞬再接続され、新しいサイズを選べるようになりました。",
        removedReconnectedNote: "削除しました。ディスプレイが一瞬再接続され、以前のサイズに戻りました。",
        replaceBlockedFormat: "Vorssaint が保管する置き換え前のファイルは機種ごとに 1 つで、以前のものがすでに %@ にあります。現在のファイルを置き換えるには、それを別の場所に移してください。",
        uninstallFailed: "ディスプレイの HiDPI サイズを削除できなかったため、Vorssaint はインストールされたままです。もう一度試し、パスワードの要求を許可してください。",
        cannotExtend: "このモニタにはすでに設定ファイルがあり、Vorssaint からサイズを追加できません。"
    )

    static let ko = DisplayScalingStrings(
        pageTitle: "유연한 배율",
        hubDescription: "외장 모니터에 선명한 HiDPI 크기를 촘촘한 단계로 제공해, 화면 요소의 크기를 정확히 고를 수 있게 합니다.",
        enable: "외장 디스플레이의 유연한 배율 보기",
        enableCaption: "크기를 설치하면 관리자 암호를 묻고 /Library/Displays에 디스플레이 오버라이드를 기록합니다. 같은 모델의 모든 디스플레이에 적용됩니다.",
        smallestSize: "가장 작은 크기",
        smallestSizeCaption: "이 크기부터 기본 해상도까지, 더 큰 디스플레이에서는 너비 4096포인트까지 1% 단위로 나열됩니다. 가장 큰 크기는 macOS가 표시하지 않을 수 있습니다.",
        percentOfNativeFormat: "기본 해상도의 %d%%",
        noDisplays: "배율을 조정할 수 있는 외장 디스플레이가 연결되어 있지 않습니다.",
        unnamedDisplay: "외장 디스플레이",
        nativeFormat: "기본 %d × %d",
        stateNone: "macOS 기본 크기.",
        stateVorssaintFormat: "Vorssaint HiDPI 크기: %d",
        stateForeignFormat: "다른 앱이나 수동으로 설정된 크기. HiDPI 크기: %d",
        install: "HiDPI 크기 설치",
        update: "업데이트",
        replace: "교체",
        remove: "제거",
        replaceCaption: "현재 파일은 보관되며 Vorssaint의 크기를 제거하면 다시 돌아옵니다.",
        installedNote: "완료되었습니다. 디스플레이를 분리했다가 다시 연결하거나 로그아웃한 다음 디스플레이의 해상도 또는 시스템 설정 › 디스플레이에서 크기를 고르세요.",
        removedNote: "제거되었습니다. 다시 연결하면 디스플레이가 이전 크기로 돌아갑니다.",
        failedNote: "변경된 사항이 없습니다.",
        installPromptFormat: "Vorssaint가 %@에 HiDPI 크기를 설치하려고 합니다.",
        removePromptFormat: "Vorssaint가 %@의 HiDPI 크기를 제거하려고 합니다.",
        uninstallPrompt: "Vorssaint가 디스플레이용으로 설치한 HiDPI 크기를 제거하려고 합니다.",
        installedReconnectedNote: "완료되었습니다. 디스플레이가 잠시 다시 연결되어 이제 새 크기를 제공합니다.",
        removedReconnectedNote: "제거되었습니다. 디스플레이가 잠시 다시 연결되어 이전 크기로 돌아왔습니다.",
        replaceBlockedFormat: "Vorssaint는 모델마다 교체된 파일을 하나만 보관하며, 이전 파일이 이미 %@에 있습니다. 현재 파일을 교체하려면 그 파일을 다른 곳으로 옮기세요.",
        uninstallFailed: "디스플레이의 HiDPI 크기를 제거하지 못해 Vorssaint가 아직 설치되어 있습니다. 다시 시도하고 암호 요청을 허용하세요.",
        cannotExtend: "이 모니터에는 Vorssaint가 크기를 추가할 수 없는 설정 파일이 이미 있습니다."
    )

    static let zhHans = DisplayScalingStrings(
        pageTitle: "灵活缩放",
        hubDescription: "为外接显示器提供间隔很小的清晰 HiDPI 尺寸，让你精确选择界面显示的大小。",
        enable: "显示外接显示器的灵活缩放",
        enableCaption: "安装尺寸需要输入管理员密码，并会在 /Library/Displays 中写入显示器覆盖文件。它适用于同一型号的所有显示器。",
        smallestSize: "最小尺寸",
        smallestSizeCaption: "列表从这个尺寸一直到原生分辨率，较大的显示器则到 4096 点宽，每 1% 一档。macOS 可能不提供最大的几个尺寸。",
        percentOfNativeFormat: "原生的 %d%%",
        noDisplays: "没有连接可缩放的外接显示器。",
        unnamedDisplay: "外接显示器",
        nativeFormat: "原生 %d × %d",
        stateNone: "macOS 默认尺寸。",
        stateVorssaintFormat: "Vorssaint 的 HiDPI 尺寸：%d",
        stateForeignFormat: "尺寸由其他 App 或手动设置。HiDPI 尺寸：%d",
        install: "安装 HiDPI 尺寸",
        update: "更新",
        replace: "替换",
        remove: "移除",
        replaceCaption: "当前文件会被保留，移除 Vorssaint 的尺寸后会恢复。",
        installedNote: "完成。断开并重新连接显示器，或注销，然后在“显示器”的“分辨率”或“系统设置 › 显示器”中选择尺寸。",
        removedNote: "已移除。显示器重新连接后会恢复之前的尺寸。",
        failedNote: "未做任何更改。",
        installPromptFormat: "Vorssaint 想为 %@ 安装 HiDPI 尺寸。",
        removePromptFormat: "Vorssaint 想移除 %@ 的 HiDPI 尺寸。",
        uninstallPrompt: "Vorssaint 想移除它为你的显示器安装的 HiDPI 尺寸。",
        installedReconnectedNote: "完成。显示器已短暂重新连接，现在提供新的尺寸。",
        removedReconnectedNote: "已移除。显示器已短暂重新连接，恢复为之前的尺寸。",
        replaceBlockedFormat: "Vorssaint 为每个型号保留一个被替换的文件，较早的一个已在 %@。请将它移到别处，再替换当前文件。",
        uninstallFailed: "无法移除显示器的 HiDPI 尺寸，因此 Vorssaint 仍处于安装状态。请重试并允许密码请求。",
        cannotExtend: "此显示器已有一个设置文件，Vorssaint 无法向其中添加尺寸。"
    )

    static let zhTW = DisplayScalingStrings(
        pageTitle: "彈性縮放",
        hubDescription: "為外接顯示器提供間隔很小的清晰 HiDPI 尺寸，讓你精確選擇介面顯示的大小。",
        enable: "顯示外接顯示器的彈性縮放",
        enableCaption: "安裝尺寸需要輸入管理者密碼，並會在 /Library/Displays 寫入顯示器覆寫檔案。它適用於同一型號的所有顯示器。",
        smallestSize: "最小尺寸",
        smallestSizeCaption: "列表從這個尺寸一直到原生解析度，較大的顯示器則到 4096 點寬，每 1% 一級。macOS 可能不提供最大的幾個尺寸。",
        percentOfNativeFormat: "原生的 %d%%",
        noDisplays: "沒有連接可縮放的外接顯示器。",
        unnamedDisplay: "外接顯示器",
        nativeFormat: "原生 %d × %d",
        stateNone: "macOS 預設尺寸。",
        stateVorssaintFormat: "Vorssaint 的 HiDPI 尺寸：%d",
        stateForeignFormat: "尺寸由其他 App 或手動設定。HiDPI 尺寸：%d",
        install: "安裝 HiDPI 尺寸",
        update: "更新",
        replace: "取代",
        remove: "移除",
        replaceCaption: "目前的檔案會被保留，移除 Vorssaint 的尺寸後會復原。",
        installedNote: "完成。中斷並重新連接顯示器，或登出，然後在「顯示器」的「解析度」或「系統設定 › 顯示器」選擇尺寸。",
        removedNote: "已移除。顯示器重新連接後會恢復先前的尺寸。",
        failedNote: "沒有做任何變更。",
        installPromptFormat: "Vorssaint 想為 %@ 安裝 HiDPI 尺寸。",
        removePromptFormat: "Vorssaint 想移除 %@ 的 HiDPI 尺寸。",
        uninstallPrompt: "Vorssaint 想移除它為你的顯示器安裝的 HiDPI 尺寸。",
        installedReconnectedNote: "完成。顯示器已短暫重新連接，現在提供新的尺寸。",
        removedReconnectedNote: "已移除。顯示器已短暫重新連接，恢復為先前的尺寸。",
        replaceBlockedFormat: "Vorssaint 為每個型號保留一個被取代的檔案，較早的一個已在 %@。請將它移到別處，再取代目前的檔案。",
        uninstallFailed: "無法移除顯示器的 HiDPI 尺寸，因此 Vorssaint 仍處於安裝狀態。請再試一次並允許密碼要求。",
        cannotExtend: "此顯示器已有一個設定檔，Vorssaint 無法在其中加入尺寸。"
    )

    static let zhHK = DisplayScalingStrings(
        pageTitle: "彈性縮放",
        hubDescription: "為外接顯示器提供間隔很小的清晰 HiDPI 尺寸，讓你準確選擇介面顯示的大小。",
        enable: "顯示外接顯示器的彈性縮放",
        enableCaption: "安裝尺寸需要輸入管理員密碼，並會在 /Library/Displays 寫入顯示器覆寫檔案。它適用於同一型號的所有顯示器。",
        smallestSize: "最小尺寸",
        smallestSizeCaption: "列表由這個尺寸一直到原生解像度，較大的顯示器則到 4096 點闊，每 1% 一級。macOS 可能不提供最大的幾個尺寸。",
        percentOfNativeFormat: "原生的 %d%%",
        noDisplays: "未有連接可縮放的外接顯示器。",
        unnamedDisplay: "外接顯示器",
        nativeFormat: "原生 %d × %d",
        stateNone: "macOS 預設尺寸。",
        stateVorssaintFormat: "Vorssaint 的 HiDPI 尺寸：%d",
        stateForeignFormat: "尺寸由其他 App 或手動設定。HiDPI 尺寸：%d",
        install: "安裝 HiDPI 尺寸",
        update: "更新",
        replace: "取代",
        remove: "移除",
        replaceCaption: "目前的檔案會被保留，移除 Vorssaint 的尺寸後會還原。",
        installedNote: "完成。中斷並重新連接顯示器，或登出，然後在「顯示器」的「解像度」或「系統設定 › 顯示器」選擇尺寸。",
        removedNote: "已移除。顯示器重新連接後會回復之前的尺寸。",
        failedNote: "沒有作出任何更改。",
        installPromptFormat: "Vorssaint 想為 %@ 安裝 HiDPI 尺寸。",
        removePromptFormat: "Vorssaint 想移除 %@ 的 HiDPI 尺寸。",
        uninstallPrompt: "Vorssaint 想移除它為你的顯示器安裝的 HiDPI 尺寸。",
        installedReconnectedNote: "完成。顯示器已短暫重新連接，現在提供新的尺寸。",
        removedReconnectedNote: "已移除。顯示器已短暫重新連接，回復為之前的尺寸。",
        replaceBlockedFormat: "Vorssaint 為每個型號保留一個被取代的檔案，較早的一個已在 %@。請將它移到別處，再取代目前的檔案。",
        uninstallFailed: "無法移除顯示器的 HiDPI 尺寸，因此 Vorssaint 仍處於安裝狀態。請再試一次並允許密碼要求。",
        cannotExtend: "此顯示器已有一個設定檔，Vorssaint 無法在其中加入尺寸。"
    )

    static let uk = DisplayScalingStrings(
        pageTitle: "Гнучке масштабування",
        hubDescription: "Дає зовнішнім моніторам чіткі розміри HiDPI з дрібним кроком, щоб ви точно обрали розмір інтерфейсу.",
        enable: "Показувати гнучке масштабування для зовнішніх дисплеїв",
        enableCaption: "Встановлення розмірів запитує пароль адміністратора й записує перевизначення дисплея в /Library/Displays. Воно діє для всіх дисплеїв тієї самої моделі.",
        smallestSize: "Найменший розмір",
        smallestSizeCaption: "Список іде від цього розміру до рідної роздільності, а на більших дисплеях до ширини 4096 точок, з кроком в один відсоток. Найбільші розміри macOS може не запропонувати.",
        percentOfNativeFormat: "%d%% від рідної",
        noDisplays: "Не підключено зовнішній дисплей, який можна масштабувати.",
        unnamedDisplay: "Зовнішній дисплей",
        nativeFormat: "Рідна %d × %d",
        stateNone: "Стандартні розміри macOS.",
        stateVorssaintFormat: "Розміри HiDPI від Vorssaint: %d",
        stateForeignFormat: "Розміри задала інша програма або вручну. Розміри HiDPI: %d",
        install: "Встановити розміри HiDPI",
        update: "Оновити",
        replace: "Замінити",
        remove: "Видалити",
        replaceCaption: "Поточний файл зберігається й повертається, коли ви видалите розміри Vorssaint.",
        installedNote: "Готово. Від’єднайте та знову під’єднайте дисплей або вийдіть із системи й виберіть розмір у пункті «Роздільна здатність» розділу «Дисплеї» або в Системних параметрах › Дисплеї.",
        removedNote: "Видалено. Після повторного під’єднання дисплей повернеться до попередніх розмірів.",
        failedNote: "Нічого не змінено.",
        installPromptFormat: "Vorssaint хоче встановити розміри HiDPI для %@.",
        removePromptFormat: "Vorssaint хоче видалити свої розміри HiDPI для %@.",
        uninstallPrompt: "Vorssaint хоче видалити розміри HiDPI, які встановив для ваших дисплеїв.",
        installedReconnectedNote: "Готово. Дисплей ненадовго перепід’єднався й тепер пропонує нові розміри.",
        removedReconnectedNote: "Видалено. Дисплей ненадовго перепід’єднався й повернувся до попередніх розмірів.",
        replaceBlockedFormat: "Vorssaint зберігає по одному заміненому файлу на модель, і старіший уже лежить тут: %@. Перемістіть його, щоб замінити поточний файл.",
        uninstallFailed: "Не вдалося вилучити розміри HiDPI для дисплеїв, тому Vorssaint досі встановлено. Спробуйте ще раз і дозвольте запит пароля.",
        cannotExtend: "Для цього монітора вже є файл налаштувань, до якого Vorssaint не може додати розміри."
    )

    static let nl = DisplayScalingStrings(
        pageTitle: "Flexibele schaal",
        hubDescription: "Geeft externe monitoren scherpe HiDPI-groottes in kleine stappen, zodat je precies kiest hoe groot alles eruitziet.",
        enable: "Flexibele schaal tonen voor externe beeldschermen",
        enableCaption: "Voor het installeren van groottes is je beheerderswachtwoord nodig. Er komt een beeldschermoverride in /Library/Displays, die geldt voor elk beeldscherm van hetzelfde model.",
        smallestSize: "Kleinste grootte",
        smallestSizeCaption: "De lijst loopt van deze grootte tot de eigen resolutie, of tot 4096 punten breed op grotere beeldschermen, in stappen van één procent. macOS kan de grootste weglaten.",
        percentOfNativeFormat: "%d%% van eigen resolutie",
        noDisplays: "Er is geen extern beeldscherm aangesloten dat geschaald kan worden.",
        unnamedDisplay: "Extern beeldscherm",
        nativeFormat: "Eigen resolutie %d × %d",
        stateNone: "Standaardgroottes van macOS.",
        stateVorssaintFormat: "HiDPI-groottes van Vorssaint: %d",
        stateForeignFormat: "Groottes ingesteld door een andere app of met de hand. HiDPI-groottes: %d",
        install: "HiDPI-groottes installeren",
        update: "Bijwerken",
        replace: "Vervangen",
        remove: "Verwijderen",
        replaceCaption: "Het huidige bestand blijft bewaard en komt terug als je de groottes van Vorssaint verwijdert.",
        installedNote: "Klaar. Koppel het beeldscherm los en weer aan, of log uit, en kies een grootte bij Resolutie onder Beeldschermen of in Systeeminstellingen › Beeldschermen.",
        removedNote: "Verwijderd. Het beeldscherm krijgt zijn vorige groottes terug zodra het opnieuw verbindt.",
        failedNote: "Er is niets gewijzigd.",
        installPromptFormat: "Vorssaint wil HiDPI-groottes installeren voor %@.",
        removePromptFormat: "Vorssaint wil zijn HiDPI-groottes voor %@ verwijderen.",
        uninstallPrompt: "Vorssaint wil de HiDPI-groottes verwijderen die het voor je beeldschermen heeft geïnstalleerd.",
        installedReconnectedNote: "Klaar. Het beeldscherm was even losgekoppeld en biedt nu de nieuwe groottes.",
        removedReconnectedNote: "Verwijderd. Het beeldscherm was even losgekoppeld en heeft zijn vorige groottes terug.",
        replaceBlockedFormat: "Vorssaint bewaart één vervangen bestand per model, en er staat al een ouder bestand op %@. Verplaats het om het huidige bestand te vervangen.",
        uninstallFailed: "De HiDPI-groottes van de beeldschermen konden niet worden verwijderd, dus Vorssaint is nog geïnstalleerd. Probeer het opnieuw en sta het wachtwoordverzoek toe.",
        cannotExtend: "Voor deze monitor bestaat al een instellingenbestand waaraan Vorssaint geen groottes kan toevoegen."
    )

    static let ca = DisplayScalingStrings(
        pageTitle: "Escala flexible",
        hubDescription: "Dona als monitors externs mides HiDPI nítides en passos petits, perquè triïs exactament com de gran es veu la interfície.",
        enable: "Mostra l’escala flexible per a pantalles externes",
        enableCaption: "Instal·lar mides demana la contrasenya d’administrador i escriu una substitució de pantalla a /Library/Displays, que s’aplica a totes les pantalles del mateix model.",
        smallestSize: "Mida més petita",
        smallestSizeCaption: "La llista va d’aquesta mida fins a la resolució nativa, o fins a 4096 punts d’amplada en pantalles més grans, d’un en un per cent. El macOS pot ometre les més grans.",
        percentOfNativeFormat: "%d%% de la nativa",
        noDisplays: "No hi ha cap pantalla externa connectada que es pugui escalar.",
        unnamedDisplay: "Pantalla externa",
        nativeFormat: "Nativa %d × %d",
        stateNone: "Mides per defecte de macOS.",
        stateVorssaintFormat: "Mides HiDPI de Vorssaint: %d",
        stateForeignFormat: "Mides definides per una altra app o a mà. Mides HiDPI: %d",
        install: "Instal·la mides HiDPI",
        update: "Actualitza",
        replace: "Substitueix",
        remove: "Elimina",
        replaceCaption: "El fitxer actual es conserva i torna quan elimines les mides de Vorssaint.",
        installedNote: "Fet. Desconnecta i torna a connectar la pantalla, o tanca la sessió, i tria una mida a Resolució, a Pantalles, o a Configuració del Sistema › Pantalles.",
        removedNote: "Eliminat. La pantalla recupera les mides anteriors quan es torna a connectar.",
        failedNote: "No s’ha canviat res.",
        installPromptFormat: "Vorssaint vol instal·lar mides HiDPI per a %@.",
        removePromptFormat: "Vorssaint vol eliminar les seves mides HiDPI per a %@.",
        uninstallPrompt: "Vorssaint vol eliminar les mides HiDPI que va instal·lar per a les teves pantalles.",
        installedReconnectedNote: "Fet. La pantalla s’ha reconnectat un moment i ara ofereix les mides noves.",
        removedReconnectedNote: "Eliminat. La pantalla s’ha reconnectat un moment i torna a tenir les mides anteriors.",
        replaceBlockedFormat: "El Vorssaint conserva un fitxer substituït per model, i ja n’hi ha un de més antic a %@. Mou-lo a un altre lloc per substituir el fitxer actual.",
        uninstallFailed: "No s’han pogut eliminar les mides HiDPI de les pantalles, així que el Vorssaint continua instal·lat. Torna-ho a provar i permet la sol·licitud de contrasenya.",
        cannotExtend: "Aquest monitor ja té un fitxer de configuració al qual el Vorssaint no pot afegir mides."
    )

    static let cs = DisplayScalingStrings(
        pageTitle: "Flexibilní škálování",
        hubDescription: "Dá externím monitorům ostré velikosti HiDPI po malých krocích, takže si přesně vyberete, jak velké rozhraní bude.",
        enable: "Zobrazit flexibilní škálování pro externí displeje",
        enableCaption: "Instalace velikostí vyžaduje heslo správce a zapíše přepis displeje do /Library/Displays. Platí pro všechny displeje stejného modelu.",
        smallestSize: "Nejmenší velikost",
        smallestSizeCaption: "Seznam vede od této velikosti po nativní rozlišení, na větších displejích po šířku 4096 bodů, po jednom procentu. macOS může největší velikosti vynechat.",
        percentOfNativeFormat: "%d %% nativního",
        noDisplays: "Není připojen žádný externí displej, který lze škálovat.",
        unnamedDisplay: "Externí displej",
        nativeFormat: "Nativní %d × %d",
        stateNone: "Výchozí velikosti macOS.",
        stateVorssaintFormat: "Velikosti HiDPI od Vorssaintu: %d",
        stateForeignFormat: "Velikosti nastavené jinou aplikací nebo ručně. Velikosti HiDPI: %d",
        install: "Nainstalovat velikosti HiDPI",
        update: "Aktualizovat",
        replace: "Nahradit",
        remove: "Odstranit",
        replaceCaption: "Stávající soubor zůstane zachován a vrátí se, když velikosti Vorssaintu odstraníte.",
        installedNote: "Hotovo. Odpojte a znovu připojte displej, nebo se odhlaste, a vyberte velikost v Rozlišení v části Displeje nebo v Nastavení systému › Monitory.",
        removedNote: "Odstraněno. Displej se po opětovném připojení vrátí k předchozím velikostem.",
        failedNote: "Nic se nezměnilo.",
        installPromptFormat: "Vorssaint chce nainstalovat velikosti HiDPI pro %@.",
        removePromptFormat: "Vorssaint chce odstranit své velikosti HiDPI pro %@.",
        uninstallPrompt: "Vorssaint chce odstranit velikosti HiDPI, které nainstaloval pro vaše displeje.",
        installedReconnectedNote: "Hotovo. Displej se na chvíli odpojil a nyní nabízí nové velikosti.",
        removedReconnectedNote: "Odstraněno. Displej se na chvíli odpojil a má zpět předchozí velikosti.",
        replaceBlockedFormat: "Vorssaint uchovává jeden nahrazený soubor na model a starší už čeká zde: %@. Chcete-li nahradit aktuální soubor, přesuňte ho jinam.",
        uninstallFailed: "Velikosti HiDPI pro displeje se nepodařilo odebrat, proto je Vorssaint stále nainstalovaný. Zkuste to znovu a povolte žádost o heslo.",
        cannotExtend: "Tento monitor už má soubor nastavení, do kterého Vorssaint nemůže přidat velikosti."
    )
}
