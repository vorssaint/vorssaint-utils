// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct RecorderProjectStrings {
    let projects: String
    let versions: String
    let recovered: String
    let noSignal: String
    let silence: String
    let refresh: String
    let empty: String
    let saveBeforeClosing: String
    let closeWithoutSaving: String
    let save: String
    let open: String
    let export: String
    let autosave: String
    let replace: String
    let voiceover: String
    let alignment: String
    let saveFailed: String
    let openFailed: String

    static func localized(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return Self(
                projects: "Projects",
                versions: "Versions",
                recovered: "Recovered recording",
                noSignal: "No audio data",
                silence: "Silence",
                refresh: "Refresh",
                empty: "Save a recording with ⌘S in the editor to see it here.",
                saveBeforeClosing: "Save the editable project before closing?",
                closeWithoutSaving: "Close without saving",
                save: "Save Project",
                open: "Open Project",
                export: "Export",
                autosave: "The project includes unedited media. Changes are saved automatically.",
                replace: "Replace audio…",
                voiceover: "Record voiceover…",
                alignment: "Audio starts at the beginning of the original video. Cuts apply to both.",
                saveFailed: "Couldn’t save the project. Try a new name or check free space.",
                openFailed: "Couldn’t open the project. Check its files.")
        case .ru:
            return Self(
                projects: "Проекты",
                versions: "Версии",
                recovered: "Восстановленная запись",
                noSignal: "Нет аудиоданных",
                silence: "Тишина",
                refresh: "Обновить",
                empty: "Чтобы здесь появился проект, нажми ⌘S в редакторе записи.",
                saveBeforeClosing: "Сохранить проект для дальнейшего монтажа?",
                closeWithoutSaving: "Закрыть без сохранения",
                save: "Сохранить проект",
                open: "Открыть проект",
                export: "Экспорт",
                autosave: "Проект содержит исходные файлы. Изменения сохраняются автоматически.",
                replace: "Заменить звук…",
                voiceover: "Записать озвучку…",
                alignment: "Звук начинается с начала исходного видео. Вырезанные фрагменты пропускаются и в звуке.",
                saveFailed: "Не удалось сохранить проект. Проверьте свободное место или смените имя.",
                openFailed: "Не удалось открыть проект. Проверьте его файлы.")
        case .nl:
            return Self(
                projects: "Projecten",
                versions: "Versies",
                recovered: "Herstelde opname",
                noSignal: "Geen audiogegevens",
                silence: "Stilte",
                refresh: "Vernieuwen",
                empty: "Bewaar een opname met ⌘S in de editor om ze hier te zien.",
                saveBeforeClosing: "Het bewerkbare project bewaren voor het sluiten?",
                closeWithoutSaving: "Sluit zonder te bewaren",
                save: "Project bewaren",
                open: "Project openen",
                export: "Exporteer",
                autosave: "Het project bevat de originele media. Wijzigingen worden automatisch bewaard.",
                replace: "Audio vervangen…",
                voiceover: "Voice-over opnemen…",
                alignment: "Audio begint aan het begin van de bronvideo. Knippen geldt voor beide.",
                saveFailed: "Bewaren mislukt. Kies een andere naam of controleer de vrije ruimte.",
                openFailed: "Openen mislukt. Controleer de projectbestanden.")
        case .ptBR:
            return Self(
                projects: "Projetos",
                versions: "Versões",
                recovered: "Gravação recuperada",
                noSignal: "Sem dados de áudio",
                silence: "Silêncio",
                refresh: "Atualizar",
                empty: "Salve uma gravação com ⌘S no editor para vê-la aqui.",
                saveBeforeClosing: "Salvar o projeto editável antes de fechar?",
                closeWithoutSaving: "Fechar sem salvar",
                save: "Salvar projeto",
                open: "Abrir projeto",
                export: "Exportar",
                autosave: "O projeto inclui a mídia original. As alterações são salvas automaticamente.",
                replace: "Substituir áudio…",
                voiceover: "Gravar narração…",
                alignment: "O áudio começa no início do vídeo original. Os cortes se aplicam aos dois.",
                saveFailed: "Falha ao salvar. Tente outro nome ou verifique o espaço livre.",
                openFailed: "Não foi possível abrir o projeto. Verifique os arquivos.")
        case .tr:
            return Self(
                projects: "Projeler",
                versions: "Sürümler",
                recovered: "Kurtarılan kayıt",
                noSignal: "Ses verisi yok",
                silence: "Sessizlik",
                refresh: "Yenile",
                empty: "Burada görmek için düzenleyicide ⌘S ile bir kayıt kaydedin.",
                saveBeforeClosing: "Kapatmadan önce düzenlenebilir proje kaydedilsin mi?",
                closeWithoutSaving: "Kaydetmeden kapat",
                save: "Projeyi kaydet",
                open: "Proje aç",
                export: "Dışa aktar",
                autosave: "Proje özgün medyayı içerir. Değişiklikler otomatik kaydedilir.",
                replace: "Sesi değiştir…",
                voiceover: "Seslendirme kaydet…",
                alignment: "Ses özgün videonun başında başlar. Kesimler ikisine de uygulanır.",
                saveFailed: "Kaydedilemedi. Yeni bir ad deneyin veya boş alanı kontrol edin.",
                openFailed: "Proje açılamadı. Dosyalarını kontrol edin.")
        case .es:
            return Self(
                projects: "Proyectos",
                versions: "Versiones",
                recovered: "Grabación recuperada",
                noSignal: "Sin datos de audio",
                silence: "Silencio",
                refresh: "Actualizar",
                empty: "Guarda una grabación con ⌘S en el editor para verla aquí.",
                saveBeforeClosing: "¿Guardar el proyecto editable antes de cerrar?",
                closeWithoutSaving: "Cerrar sin guardar",
                save: "Guardar proyecto",
                open: "Abrir proyecto",
                export: "Exportar",
                autosave: "El proyecto incluye los archivos originales. Los cambios se guardan automáticamente.",
                replace: "Reemplazar audio…",
                voiceover: "Grabar narración…",
                alignment: "El audio empieza al inicio del vídeo original. Los cortes se aplican a ambos.",
                saveFailed: "No se pudo guardar. Prueba otro nombre o comprueba el espacio libre.",
                openFailed: "No se pudo abrir el proyecto. Comprueba los archivos.")
        case .sk:
            return Self(
                projects: "Projekty",
                versions: "Verzie",
                recovered: "Obnovená nahrávka",
                noSignal: "Žiadne zvukové údaje",
                silence: "Ticho",
                refresh: "Obnoviť",
                empty: "Uložte nahrávku v editore pomocou ⌘S a zobrazí sa tu.",
                saveBeforeClosing: "Uložiť upraviteľný projekt pred zatvorením?",
                closeWithoutSaving: "Zavrieť bez uloženia",
                save: "Uložiť projekt",
                open: "Otvoriť projekt",
                export: "Exportovať",
                autosave: "Projekt obsahuje pôvodné médiá. Zmeny sa ukladajú automaticky.",
                replace: "Nahradiť zvuk…",
                voiceover: "Nahrať komentár…",
                alignment: "Zvuk sa začne na začiatku pôvodného videa. Strihy platia pre oba záznamy.",
                saveFailed: "Uloženie zlyhalo. Skúste iný názov alebo skontrolujte voľné miesto.",
                openFailed: "Projekt sa nedá otvoriť. Skontrolujte súbory.")
        case .cs:
            return Self(
                projects: "Projekty",
                versions: "Verze",
                recovered: "Obnovená nahrávka",
                noSignal: "Žádná zvuková data",
                silence: "Ticho",
                refresh: "Obnovit",
                empty: "Uložte nahrávku v editoru pomocí ⌘S a zobrazí se zde.",
                saveBeforeClosing: "Uložit upravitelný projekt před zavřením?",
                closeWithoutSaving: "Zavřít bez uložení",
                save: "Uložit projekt",
                open: "Otevřít projekt",
                export: "Exportovat",
                autosave: "Projekt obsahuje původní média. Změny se ukládají automaticky.",
                replace: "Nahradit zvuk…",
                voiceover: "Nahrát komentář…",
                alignment: "Zvuk začíná na začátku původního videa. Střihy platí pro oba záznamy.",
                saveFailed: "Uložení selhalo. Zkuste jiný název nebo zkontrolujte volné místo.",
                openFailed: "Projekt nelze otevřít. Zkontrolujte soubory.")
        case .de:
            return Self(
                projects: "Projekte",
                versions: "Versionen",
                recovered: "Wiederhergestellte Aufnahme",
                noSignal: "Keine Audiodaten",
                silence: "Stille",
                refresh: "Aktualisieren",
                empty: "Sichere eine Aufnahme im Editor mit ⌘S, damit sie hier erscheint.",
                saveBeforeClosing: "Bearbeitbares Projekt vor dem Schließen sichern?",
                closeWithoutSaving: "Ohne Sichern schließen",
                save: "Projekt sichern",
                open: "Projekt öffnen",
                export: "Exportieren",
                autosave: "Das Projekt enthält die Originalmedien. Änderungen werden automatisch gesichert.",
                replace: "Ton ersetzen…",
                voiceover: "Kommentar aufnehmen…",
                alignment: "Der Ton beginnt am Anfang des Originalvideos. Schnitte gelten für beide Spuren.",
                saveFailed: "Sichern fehlgeschlagen. Anderen Namen wählen oder freien Speicher prüfen.",
                openFailed: "Projekt konnte nicht geöffnet werden. Dateien prüfen.")
        case .fr:
            return Self(
                projects: "Projets",
                versions: "Versions",
                recovered: "Enregistrement récupéré",
                noSignal: "Aucune donnée audio",
                silence: "Silence",
                refresh: "Actualiser",
                empty: "Enregistrez une vidéo avec ⌘S dans l’éditeur pour la voir ici.",
                saveBeforeClosing: "Enregistrer le projet modifiable avant de fermer ?",
                closeWithoutSaving: "Fermer sans enregistrer",
                save: "Enregistrer le projet",
                open: "Ouvrir un projet",
                export: "Exporter",
                autosave: "Le projet contient les médias originaux. Les modifications sont enregistrées automatiquement.",
                replace: "Remplacer le son…",
                voiceover: "Enregistrer une voix off…",
                alignment: "Le son commence au début de la vidéo originale. Les coupes s’appliquent aux deux.",
                saveFailed: "Échec de l’enregistrement. Essayez un autre nom ou vérifiez l’espace libre.",
                openFailed: "Impossible d’ouvrir le projet. Vérifiez les fichiers.")
        case .it:
            return Self(
                projects: "Progetti",
                versions: "Versioni",
                recovered: "Registrazione recuperata",
                noSignal: "Nessun dato audio",
                silence: "Silenzio",
                refresh: "Aggiorna",
                empty: "Salva una registrazione con ⌘S nell’editor per vederla qui.",
                saveBeforeClosing: "Salvare il progetto modificabile prima di chiudere?",
                closeWithoutSaving: "Chiudi senza salvare",
                save: "Salva progetto",
                open: "Apri progetto",
                export: "Esporta",
                autosave: "Il progetto include i file originali. Le modifiche vengono salvate automaticamente.",
                replace: "Sostituisci audio…",
                voiceover: "Registra voce fuori campo…",
                alignment: "L’audio inizia all’inizio del video originale. I tagli si applicano a entrambi.",
                saveFailed: "Salvataggio non riuscito. Prova un altro nome o verifica lo spazio libero.",
                openFailed: "Impossibile aprire il progetto. Controlla i file.")
        case .ja:
            return Self(
                projects: "プロジェクト",
                versions: "バージョン",
                recovered: "復元された収録",
                noSignal: "音声データなし",
                silence: "無音",
                refresh: "更新",
                empty: "エディタで⌘Sを押して収録を保存すると、ここに表示されます。",
                saveBeforeClosing: "閉じる前に編集可能なプロジェクトを保存しますか？",
                closeWithoutSaving: "保存せずに閉じる",
                save: "プロジェクトを保存",
                open: "プロジェクトを開く",
                export: "書き出す",
                autosave: "プロジェクトには元の素材が含まれます。変更は自動保存されます。",
                replace: "音声を置き換える…",
                voiceover: "ナレーションを録音…",
                alignment: "音声は元の動画の先頭から始まります。カットは両方に適用されます。",
                saveFailed: "保存できません。別の名前を試すか空き容量を確認してください。",
                openFailed: "プロジェクトを開けません。ファイルを確認してください。")
        case .ko:
            return Self(
                projects: "프로젝트",
                versions: "버전",
                recovered: "복구된 녹화",
                noSignal: "오디오 데이터 없음",
                silence: "무음",
                refresh: "새로 고침",
                empty: "편집기에서 ⌘S로 녹화를 저장하면 여기에 표시됩니다.",
                saveBeforeClosing: "닫기 전에 편집 가능한 프로젝트를 저장할까요?",
                closeWithoutSaving: "저장하지 않고 닫기",
                save: "프로젝트 저장",
                open: "프로젝트 열기",
                export: "내보내기",
                autosave: "프로젝트에 원본 미디어가 포함됩니다. 변경 사항은 자동으로 저장됩니다.",
                replace: "오디오 교체…",
                voiceover: "내레이션 녹음…",
                alignment: "오디오는 원본 동영상의 처음부터 시작합니다. 잘라내기는 양쪽에 적용됩니다.",
                saveFailed: "저장할 수 없습니다. 다른 이름을 사용하거나 여유 공간을 확인하세요.",
                openFailed: "프로젝트를 열 수 없습니다. 파일을 확인하세요.")
        case .uk:
            return Self(
                projects: "Проєкти",
                versions: "Версії",
                recovered: "Відновлений запис",
                noSignal: "Немає аудіоданих",
                silence: "Тиша",
                refresh: "Оновити",
                empty: "Щоб побачити запис тут, збережіть його в редакторі за допомогою ⌘S.",
                saveBeforeClosing: "Зберегти проєкт для подальшого монтажу?",
                closeWithoutSaving: "Закрити без збереження",
                save: "Зберегти проєкт",
                open: "Відкрити проєкт",
                export: "Експорт",
                autosave: "Проєкт містить оригінали. Зміни зберігаються автоматично.",
                replace: "Замінити звук…",
                voiceover: "Записати озвучення…",
                alignment: "Звук починається з початку оригінального відео. Вирізані фрагменти пропускаються в обох доріжках.",
                saveFailed: "Не вдалося зберегти проєкт. Змініть назву або перевірте вільне місце.",
                openFailed: "Не вдалося відкрити проєкт. Перевірте файли.")
        case .zhHans:
            return Self(
                projects: "项目",
                versions: "版本",
                recovered: "已恢复的录制",
                noSignal: "没有音频数据",
                silence: "静音",
                refresh: "刷新",
                empty: "在编辑器中按 ⌘S 存储录制内容，即可在此查看。",
                saveBeforeClosing: "关闭前要存储可编辑的项目吗？",
                closeWithoutSaving: "不存储并关闭",
                save: "存储项目",
                open: "打开项目",
                export: "导出",
                autosave: "项目包含原始媒体。更改会自动存储。",
                replace: "替换音频…",
                voiceover: "录制旁白…",
                alignment: "音频从原始视频开头播放。剪切同时应用于视频和音频。",
                saveFailed: "无法存储项目。请尝试其他名称或检查可用空间。",
                openFailed: "无法打开项目。请检查文件。")
        case .zhTW:
            return Self(
                projects: "專案",
                versions: "版本",
                recovered: "已復原的錄製內容",
                noSignal: "沒有音訊資料",
                silence: "靜音",
                refresh: "重新整理",
                empty: "在編輯器中按 ⌘S 儲存錄製內容，即可在此查看。",
                saveBeforeClosing: "關閉前要儲存可編輯的專案嗎？",
                closeWithoutSaving: "不儲存並關閉",
                save: "儲存專案",
                open: "打開專案",
                export: "輸出",
                autosave: "專案包含原始媒體。系統會自動儲存變更。",
                replace: "取代音訊…",
                voiceover: "錄製旁白…",
                alignment: "音訊從原始影片開頭播放。剪輯會同時套用至影片和音訊。",
                saveFailed: "無法儲存專案。請嘗試其他名稱或檢查可用空間。",
                openFailed: "無法打開專案。請檢查檔案。")
        case .zhHK:
            return Self(
                projects: "項目",
                versions: "版本",
                recovered: "已還原的錄製內容",
                noSignal: "沒有音訊資料",
                silence: "靜音",
                refresh: "重新整理",
                empty: "在編輯器中按 ⌘S 儲存錄製內容，即可在此查看。",
                saveBeforeClosing: "關閉前要儲存可編輯的項目嗎？",
                closeWithoutSaving: "不儲存並關閉",
                save: "儲存項目",
                open: "開啟項目",
                export: "輸出",
                autosave: "項目包含原始媒體。系統會自動儲存更改。",
                replace: "取代音訊…",
                voiceover: "錄製旁白…",
                alignment: "音訊從原始影片開頭播放。剪輯會同時套用至影片及音訊。",
                saveFailed: "無法儲存項目。請嘗試其他名稱或檢查可用空間。",
                openFailed: "無法開啟項目。請檢查檔案。")
        case .ca:
            return Self(
                projects: "Projectes",
                versions: "Versions",
                recovered: "Gravació recuperada",
                noSignal: "Sense dades d’àudio",
                silence: "Silenci",
                refresh: "Actualitza",
                empty: "Desa una gravació amb ⌘S a l’editor per veure-la aquí.",
                saveBeforeClosing: "Vols desar el projecte editable abans de tancar-lo?",
                closeWithoutSaving: "Tanca sense desar",
                save: "Desa el projecte",
                open: "Obre un projecte",
                export: "Exporta",
                autosave: "El projecte inclou els fitxers originals. Els canvis es desen automàticament.",
                replace: "Substitueix l’àudio…",
                voiceover: "Enregistra una narració…",
                alignment: "L’àudio comença a l’inici del vídeo original. Els talls s’apliquen a tots dos.",
                saveFailed: "No s’ha pogut desar. Prova un altre nom o comprova l’espai lliure.",
                openFailed: "No s’ha pogut obrir el projecte. Comprova els fitxers.")
        }
    }
}
