// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct FinderFolderDropStrings {
    let title: String
    let description: String
    let shortcutLabel: String
    let shortcutHelp: String
    let empty: String
    let unavailable: String
}

extension FeatureStrings {
    static func finderFolderDrop(_ language: AppLanguage) -> FinderFolderDropStrings {
        switch language {
        case .enUS:
            return .init(title: "Folder drop menus", description: "Browse nested folders while dragging files. Release to move, or hold Option to copy. Requires Finder Automation access.", shortcutLabel: "Open folder while dragging", shortcutHelp: "Record a shortcut. Keep the mouse button held while dragging a file over the destination folder, then press the shortcut to open its contents. Hover over subfolders to go deeper; Escape closes the menus. Reset uses Control–Option–Command–F.", empty: "No subfolders", unavailable: "The folder could not be accessed or the files could not be transferred.")
        case .nl:
            return .init(title: "Sleepmenu’s voor mappen", description: "Blader door submappen terwijl je bestanden sleept. Laat los om te verplaatsen of houd Option ingedrukt om te kopiëren. Vereist automatiseringstoegang tot Finder.", shortcutLabel: "Map openen tijdens slepen", shortcutHelp: "Neem een sneltoets op. Houd de muisknop ingedrukt terwijl je een bestand boven de doelmap sleept en druk op de sneltoets om de inhoud te openen. Beweeg over submappen om verder te gaan; Escape sluit de menu’s. Herstellen gebruikt Control–Option–Command–F.", empty: "Geen submappen", unavailable: "De map kon niet worden geopend of de bestanden konden niet worden overgezet.")
        case .ptBR:
            return .init(title: "Menus de pastas ao arrastar", description: "Explore pastas aninhadas enquanto arrasta arquivos. Solte para mover ou segure Option para copiar. Requer acesso de Automação ao Finder.", shortcutLabel: "Abrir pasta ao arrastar", shortcutHelp: "Grave um atalho. Mantenha o botão do mouse pressionado ao arrastar um arquivo sobre a pasta de destino e pressione o atalho para abrir seu conteúdo. Passe sobre subpastas para avançar; Escape fecha os menus. Redefinir usa Control–Option–Command–F.", empty: "Nenhuma subpasta", unavailable: "Não foi possível acessar a pasta ou transferir os arquivos.")
        case .tr:
            return .init(title: "Klasör bırakma menüleri", description: "Dosya sürüklerken iç içe klasörlere göz atın. Taşımak için bırakın veya kopyalamak için Option tuşunu basılı tutun. Finder Otomasyon erişimi gerektirir.", shortcutLabel: "Sürüklerken klasörü aç", shortcutHelp: "Bir kestirme kaydedin. Dosyayı hedef klasörün üzerine sürüklerken fare düğmesini basılı tutun ve içeriği açmak için kestirmeye basın. Daha derine gitmek için alt klasörlerin üzerinde bekleyin; Escape menüleri kapatır. Sıfırla, Control–Option–Command–F kullanır.", empty: "Alt klasör yok", unavailable: "Klasöre erişilemedi veya dosyalar aktarılamadı.")
        case .ru:
            return .init(title: "Меню папок при перетаскивании", description: "Просматривайте вложенные папки при перетаскивании файлов. Отпустите для перемещения или удерживайте Option для копирования. Требуется разрешение автоматизации Finder.", shortcutLabel: "Открыть папку при перетаскивании", shortcutHelp: "Запишите сочетание клавиш. Удерживая кнопку мыши, перетащите файл на папку назначения и нажмите сочетание, чтобы открыть её содержимое. Наводите указатель на вложенные папки для перехода глубже; Escape закрывает меню. Сброс задаёт Control–Option–Command–F.", empty: "Нет вложенных папок", unavailable: "Не удалось открыть папку или перенести файлы.")
        case .es:
            return .init(title: "Menús de carpetas al arrastrar", description: "Explora carpetas anidadas mientras arrastras archivos. Suelta para mover o mantén Opción para copiar. Requiere acceso de Automatización al Finder.", shortcutLabel: "Abrir carpeta al arrastrar", shortcutHelp: "Graba un atajo. Mantén pulsado el botón del ratón mientras arrastras un archivo sobre la carpeta de destino y pulsa el atajo para abrir su contenido. Pasa sobre las subcarpetas para avanzar; Escape cierra los menús. Restablecer usa Control–Opción–Comando–F.", empty: "Sin subcarpetas", unavailable: "No se pudo acceder a la carpeta o transferir los archivos.")
        case .ca:
            return .init(title: "Menús de carpetes en arrossegar", description: "Explora carpetes imbricades mentre arrossegues arxius. Deixa anar per moure o mantén Opció per copiar. Requereix accés d’Automatització al Finder.", shortcutLabel: "Obre la carpeta en arrossegar", shortcutHelp: "Enregistra una drecera. Mantén premut el botó del ratolí mentre arrossegues un arxiu sobre la carpeta de destinació i prem la drecera per obrir-ne el contingut. Passa sobre les subcarpetes per avançar; Escape tanca els menús. Restableix fa servir Control–Opció–Ordre–F.", empty: "Sense subcarpetes", unavailable: "No s’ha pogut accedir a la carpeta o transferir els arxius.")
        case .sk:
            return .init(title: "Ponuky priečinkov pri ťahaní", description: "Prehliadajte vnorené priečinky pri ťahaní súborov. Pustením presuniete, s klávesom Option skopírujete. Vyžaduje prístup k automatizácii Findera.", shortcutLabel: "Otvoriť priečinok pri ťahaní", shortcutHelp: "Nahrajte skratku. Pri ťahaní súboru nad cieľový priečinok držte tlačidlo myši a stlačením skratky otvorte jeho obsah. Podržaním kurzora nad podpriečinkami prejdete hlbšie; Escape zatvorí ponuky. Obnovenie nastaví Control–Option–Command–F.", empty: "Žiadne podpriečinky", unavailable: "Priečinok sa nepodarilo otvoriť alebo súbory preniesť.")
        case .cs:
            return .init(title: "Nabídky složek při přetahování", description: "Procházejte vnořené složky při přetahování souborů. Puštěním přesunete, s klávesou Option zkopírujete. Vyžaduje přístup k automatizaci Finderu.", shortcutLabel: "Otevřít složku při přetahování", shortcutHelp: "Nahrajte zkratku. Při přetahování souboru nad cílovou složku držte tlačítko myši a stisknutím zkratky otevřete její obsah. Podržením kurzoru nad podsložkami přejdete hlouběji; Escape zavře nabídky. Obnovení nastaví Control–Option–Command–F.", empty: "Žádné podsložky", unavailable: "Složku se nepodařilo otevřít nebo soubory přenést.")
        case .de:
            return .init(title: "Ordnermenüs beim Ziehen", description: "Durchsuche verschachtelte Ordner beim Ziehen von Dateien. Loslassen verschiebt, mit Wahltaste wird kopiert. Benötigt Finder-Automatisierungszugriff.", shortcutLabel: "Ordner beim Ziehen öffnen", shortcutHelp: "Zeichne einen Kurzbefehl auf. Halte die Maustaste gedrückt, während du eine Datei über den Zielordner ziehst, und drücke den Kurzbefehl, um seinen Inhalt zu öffnen. Verweile über Unterordnern, um tiefer zu navigieren; Escape schließt die Menüs. Zurücksetzen verwendet Control–Option–Command–F.", empty: "Keine Unterordner", unavailable: "Der Ordner konnte nicht geöffnet oder die Dateien konnten nicht übertragen werden.")
        case .fr:
            return .init(title: "Menus de dossiers par glisser", description: "Parcourez les dossiers imbriqués en faisant glisser des fichiers. Relâchez pour déplacer ou maintenez Option pour copier. Nécessite l’autorisation Automatisation du Finder.", shortcutLabel: "Ouvrir un dossier en faisant glisser", shortcutHelp: "Enregistrez un raccourci. Maintenez le bouton de la souris enfoncé en faisant glisser un fichier sur le dossier de destination, puis utilisez le raccourci pour ouvrir son contenu. Survolez les sous-dossiers pour avancer ; Échap ferme les menus. Réinitialiser utilise Contrôle–Option–Commande–F.", empty: "Aucun sous-dossier", unavailable: "Impossible d’accéder au dossier ou de transférer les fichiers.")
        case .it:
            return .init(title: "Menu cartelle durante il trascinamento", description: "Esplora le cartelle annidate mentre trascini file. Rilascia per spostare o tieni premuto Opzione per copiare. Richiede l’accesso Automazione al Finder.", shortcutLabel: "Apri cartella durante il trascinamento", shortcutHelp: "Registra una scorciatoia. Tieni premuto il pulsante del mouse mentre trascini un file sulla cartella di destinazione e premi la scorciatoia per aprirne il contenuto. Passa sulle sottocartelle per scendere di livello; Escape chiude i menu. Ripristina usa Control–Opzione–Comando–F.", empty: "Nessuna sottocartella", unavailable: "Impossibile accedere alla cartella o trasferire i file.")
        case .ja:
            return .init(title: "ドラッグ中のフォルダメニュー", description: "ファイルをドラッグしながら階層内のフォルダを参照できます。離すと移動し、Optionを押しながら離すとコピーします。Finderのオートメーション権限が必要です。", shortcutLabel: "ドラッグ中にフォルダを開く", shortcutHelp: "ショートカットを記録します。マウスボタンを押したままファイルを移動先フォルダの上にドラッグし、ショートカットを押すと内容が開きます。サブフォルダにポインタを合わせるとさらに下の階層へ進み、Escapeでメニューを閉じます。リセットするとControl–Option–Command–Fになります。", empty: "サブフォルダがありません", unavailable: "フォルダにアクセスできないか、ファイルを転送できませんでした。")
        case .ko:
            return .init(title: "드래그 중 폴더 메뉴", description: "파일을 드래그하면서 중첩 폴더를 탐색합니다. 놓으면 이동하고 Option을 누른 채 놓으면 복사합니다. Finder 자동화 권한이 필요합니다.", shortcutLabel: "드래그 중 폴더 열기", shortcutHelp: "단축키를 기록하세요. 마우스 버튼을 누른 채 파일을 대상 폴더 위로 드래그하고 단축키를 누르면 내용이 열립니다. 하위 폴더 위에 포인터를 올리면 더 깊이 탐색하고 Escape로 메뉴를 닫습니다. 재설정하면 Control–Option–Command–F를 사용합니다.", empty: "하위 폴더 없음", unavailable: "폴더에 접근하거나 파일을 전송할 수 없습니다.")
        case .zhHans:
            return .init(title: "拖放文件夹菜单", description: "拖动文件时浏览多层文件夹。松开以移动，按住 Option 再松开以复制。需要访达自动化权限。", shortcutLabel: "拖动时打开文件夹", shortcutHelp: "录制快捷键。按住鼠标按钮，将文件拖到目标文件夹上，再按快捷键打开内容。悬停在子文件夹上可进入更深层级，按 Escape 关闭菜单。重置后使用 Control–Option–Command–F。", empty: "没有子文件夹", unavailable: "无法访问文件夹或传输文件。")
        case .zhTW:
            return .init(title: "拖放檔案夾選單", description: "拖曳檔案時瀏覽多層檔案夾。放開以搬移，按住 Option 再放開以拷貝。需要 Finder 自動化權限。", shortcutLabel: "拖曳時開啟檔案夾", shortcutHelp: "錄製快速鍵。按住滑鼠按鈕，將檔案拖到目標檔案夾上，再按快速鍵開啟內容。停留在子檔案夾上可進入更深層級，按 Escape 關閉選單。重設後使用 Control–Option–Command–F。", empty: "沒有子檔案夾", unavailable: "無法存取檔案夾或傳輸檔案。")
        case .zhHK:
            return .init(title: "拖放資料夾選單", description: "拖移檔案時瀏覽多層資料夾。放開以移動，按住 Option 再放開以複製。需要 Finder 自動化權限。", shortcutLabel: "拖移時開啟資料夾", shortcutHelp: "錄製快捷鍵。按住滑鼠按鈕，將檔案拖到目標資料夾上，再按快捷鍵開啟內容。停留在子資料夾上可進入更深層級，按 Escape 關閉選單。重設後使用 Control–Option–Command–F。", empty: "沒有子資料夾", unavailable: "無法存取資料夾或傳送檔案。")
        case .uk:
            return .init(title: "Меню папок під час перетягування", description: "Переглядайте вкладені папки під час перетягування файлів. Відпустіть для переміщення або утримуйте Option для копіювання. Потрібен дозвіл автоматизації Finder.", shortcutLabel: "Відкрити папку під час перетягування", shortcutHelp: "Запишіть клавіатурне скорочення. Утримуючи кнопку миші, перетягніть файл на папку призначення та натисніть скорочення, щоб відкрити її вміст. Наводьте вказівник на вкладені папки для переходу глибше; Escape закриває меню. Скидання встановлює Control–Option–Command–F.", empty: "Немає вкладених папок", unavailable: "Не вдалося відкрити папку або перенести файли.")
        }
    }
}
