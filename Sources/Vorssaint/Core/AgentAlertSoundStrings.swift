// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentAlertSoundStrings {
    let title: String
    let inputRequired: String
    let completed: String
    let sound: String
    let volume: String
    let custom: String
    let choose: String
    let preview: String
    let remove: String
    let help: String
    let invalid: String
    let previewFailed: String
    let missing: String
}

extension FeatureStrings {
    static func agentAlertSounds(_ language: AppLanguage) -> AgentAlertSoundStrings {
        switch language {
        case .enUS: return AgentAlertSoundStrings(
            title: "Agent sounds", inputRequired: "Question or permission needed", completed: "Task completed",
            sound: "Sound", volume: "Volume", custom: "Custom audio", choose: "Choose Audio…", preview: "Preview", remove: "Remove",
            help: "Monitored sessions can play a sound when a task of any duration finishes. Imported WAV, MP3, AIFF or M4A files stay on this Mac (up to 10 MB and 30 seconds).",
            invalid: "Could not import this file. Choose playable WAV, MP3, AIFF or M4A audio, up to 10 MB and 30 seconds.",
            previewFailed: "This sound could not be played.", missing: "Custom audio is unavailable on this Mac. The default sound will play until you choose a file.")
        case .nl: return AgentAlertSoundStrings(
            title: "Agentgeluiden", inputRequired: "Antwoord of toestemming nodig", completed: "Taak voltooid",
            sound: "Geluid", volume: "Volume", custom: "Eigen audio", choose: "Kies audiobestand…", preview: "Beluister", remove: "Verwijder",
            help: "Gevolgde sessies kunnen een geluid afspelen zodra een taak klaar is, ongeacht de duur. Geïmporteerde WAV-, MP3-, AIFF- en M4A-bestanden blijven op deze Mac (maximaal 10 MB en 30 seconden).",
            invalid: "Dit bestand kon niet worden geïmporteerd. Kies een afspeelbaar WAV-, MP3-, AIFF- of M4A-bestand van maximaal 10 MB en 30 seconden.",
            previewFailed: "Dit geluid kon niet worden afgespeeld.", missing: "Je eigen audiobestand is niet beschikbaar op deze Mac. Het standaardgeluid wordt afgespeeld totdat je een bestand kiest.")
        case .cs: return AgentAlertSoundStrings(
            title: "Zvuky agentů", inputRequired: "Je potřeba odpověď nebo oprávnění", completed: "Úloha dokončena",
            sound: "Zvuk", volume: "Hlasitost", custom: "Vlastní zvuk", choose: "Vybrat zvukový soubor…", preview: "Přehrát ukázku", remove: "Odebrat",
            help: "Sledované relace mohou přehrát zvuk při dokončení úlohy bez ohledu na její délku. Importované soubory WAV, MP3, AIFF nebo M4A zůstávají na tomto Macu (nejvýše 10 MB a 30 sekund).",
            invalid: "Soubor se nepodařilo importovat. Vyberte přehratelný soubor WAV, MP3, AIFF nebo M4A o velikosti nejvýše 10 MB a délce nejvýše 30 sekund.",
            previewFailed: "Zvuk se nepodařilo přehrát.", missing: "Vlastní zvuk na tomto Macu není k dispozici. Dokud nevyberete soubor, bude se přehrávat výchozí zvuk.")
        case .ca: return AgentAlertSoundStrings(
            title: "Sons dels agents", inputRequired: "Cal una resposta o un permís", completed: "Tasca completada",
            sound: "So", volume: "Volum", custom: "Àudio personalitzat", choose: "Tria un arxiu d’àudio…", preview: "Escolta", remove: "Elimina",
            help: "Les sessions que segueixes poden reproduir un so quan acaba una tasca, sigui quina sigui la seva durada. Els arxius WAV, MP3, AIFF o M4A importats es queden en aquest Mac (com a màxim 10 MB i 30 segons).",
            invalid: "No s’ha pogut importar l’arxiu. Tria un arxiu WAV, MP3, AIFF o M4A que es pugui reproduir i que no superi els 10 MB ni els 30 segons.",
            previewFailed: "No s’ha pogut reproduir aquest so.", missing: "L’àudio personalitzat no està disponible en aquest Mac. Fins que triïs un arxiu, sonarà el so per omissió.")
        case .fr: return AgentAlertSoundStrings(
            title: "Sons des agents", inputRequired: "Question ou autorisation requise", completed: "Tâche terminée",
            sound: "Son", volume: "Volume", custom: "Audio personnalisé", choose: "Choisir un fichier audio…", preview: "Écouter", remove: "Supprimer",
            help: "Pour les sessions suivies, le son de fin peut retentir quelle que soit la durée de la tâche. Les fichiers WAV, MP3, AIFF ou M4A importés restent sur ce Mac (10 Mo et 30 secondes maximum).",
            invalid: "Impossible d’importer ce fichier. Choisissez un fichier audio WAV, MP3, AIFF ou M4A lisible de 10 Mo et 30 secondes maximum.",
            previewFailed: "Impossible de lire ce son.", missing: "L’audio personnalisé est indisponible sur ce Mac. Le son par défaut sera utilisé en attendant votre sélection.")
        case .ptBR: return AgentAlertSoundStrings(
            title: "Sons dos agentes", inputRequired: "Pergunta ou permissão pendente", completed: "Tarefa concluída",
            sound: "Som", volume: "Volume", custom: "Áudio personalizado", choose: "Escolher áudio…", preview: "Ouvir", remove: "Remover",
            help: "As sessões monitoradas podem tocar um som ao concluir tarefas de qualquer duração. Arquivos WAV, MP3, AIFF ou M4A importados ficam neste Mac (até 10 MB e 30 segundos).",
            invalid: "Não foi possível importar este arquivo. Escolha um áudio WAV, MP3, AIFF ou M4A válido, de até 10 MB e 30 segundos.",
            previewFailed: "Não foi possível reproduzir este som.", missing: "O áudio personalizado não está disponível neste Mac. O som padrão será usado até você escolher um arquivo.")
        case .es: return AgentAlertSoundStrings(
            title: "Sonidos de agentes", inputRequired: "Pregunta o permiso pendiente", completed: "Tarea completada",
            sound: "Sonido", volume: "Volumen", custom: "Audio personalizado", choose: "Elegir audio…", preview: "Escuchar", remove: "Eliminar",
            help: "Las sesiones monitorizadas pueden emitir un sonido al finalizar tareas de cualquier duración. Los archivos WAV, MP3, AIFF o M4A importados permanecen en este Mac (hasta 10 MB y 30 segundos).",
            invalid: "No se pudo importar este archivo. Elige un audio WAV, MP3, AIFF o M4A válido, de hasta 10 MB y 30 segundos.",
            previewFailed: "No se pudo reproducir este sonido.", missing: "El audio personalizado no está disponible en este Mac. Se usará el sonido predeterminado hasta que elijas un archivo.")
        case .sk: return AgentAlertSoundStrings(
            title: "Zvuky agentov", inputRequired: "Čakajúca otázka alebo povolenie", completed: "Úloha dokončená",
            sound: "Zvuk", volume: "Hlasitosť", custom: "Vlastný zvuk", choose: "Vybrať zvuk…", preview: "Prehrať", remove: "Odstrániť",
            help: "V sledovaných reláciách môže zvuk zaznieť po dokončení úlohy ľubovoľnej dĺžky. Importované súbory WAV, MP3, AIFF alebo M4A zostávajú na tomto Macu (najviac 10 MB a 30 sekúnd).",
            invalid: "Súbor sa nepodarilo importovať. Vyberte platný zvuk WAV, MP3, AIFF alebo M4A do 10 MB a 30 sekúnd.",
            previewFailed: "Tento zvuk sa nepodarilo prehrať.", missing: "Vlastný zvuk na tomto Macu nie je dostupný. Kým vyberiete súbor, použije sa predvolený zvuk.")
        case .de: return AgentAlertSoundStrings(
            title: "Agententöne", inputRequired: "Frage oder Berechtigung ausstehend", completed: "Aufgabe abgeschlossen",
            sound: "Ton", volume: "Lautstärke", custom: "Eigener Ton", choose: "Audiodatei wählen…", preview: "Anhören", remove: "Entfernen",
            help: "Überwachte Sitzungen können beim Abschluss von Aufgaben jeder Dauer einen Ton abspielen. Importierte WAV-, MP3-, AIFF- oder M4A-Dateien bleiben auf diesem Mac (bis zu 10 MB und 30 Sekunden).",
            invalid: "Die Datei konnte nicht importiert werden. Wähle abspielbares WAV-, MP3-, AIFF- oder M4A-Audio mit höchstens 10 MB und 30 Sekunden.",
            previewFailed: "Dieser Ton konnte nicht abgespielt werden.", missing: "Der eigene Ton ist auf diesem Mac nicht verfügbar. Bis eine Datei gewählt wird, ertönt der Standardton.")
        case .it: return AgentAlertSoundStrings(
            title: "Suoni degli agenti", inputRequired: "Domanda o autorizzazione in attesa", completed: "Attività completata",
            sound: "Suono", volume: "Volume", custom: "Audio personalizzato", choose: "Scegli audio…", preview: "Ascolta", remove: "Rimuovi",
            help: "Le sessioni monitorate possono riprodurre un suono al termine di attività di qualsiasi durata. I file WAV, MP3, AIFF o M4A importati restano su questo Mac (fino a 10 MB e 30 secondi).",
            invalid: "Impossibile importare il file. Scegli un audio WAV, MP3, AIFF o M4A valido, fino a 10 MB e 30 secondi.",
            previewFailed: "Impossibile riprodurre questo suono.", missing: "L’audio personalizzato non è disponibile su questo Mac. Verrà usato il suono predefinito finché non scegli un file.")
        case .ja: return AgentAlertSoundStrings(
            title: "エージェントの通知音", inputRequired: "質問または許可の要求", completed: "タスク完了",
            sound: "通知音", volume: "音量", custom: "カスタム音声", choose: "音声を選択…", preview: "試聴", remove: "削除",
            help: "監視中のセッションでは、タスクの実行時間にかかわらず完了音を鳴らせます。読み込んだWAV、MP3、AIFF、M4AファイルはこのMacにのみ保存されます（最大10 MB、30秒）。",
            invalid: "このファイルを読み込めませんでした。再生可能なWAV、MP3、AIFF、M4A形式の音声を選択してください（最大10 MB、30秒）。",
            previewFailed: "この音声を再生できませんでした。", missing: "カスタム音声はこのMacでは利用できません。ファイルを選択するまで標準の通知音を使用します。")
        case .ko: return AgentAlertSoundStrings(
            title: "에이전트 알림음", inputRequired: "질문 또는 권한 요청", completed: "작업 완료",
            sound: "알림음", volume: "음량", custom: "사용자 지정 오디오", choose: "오디오 선택…", preview: "미리 듣기", remove: "제거",
            help: "모니터링 중인 세션에서는 작업 시간에 관계없이 완료 알림음을 재생할 수 있습니다. 가져온 WAV, MP3, AIFF 또는 M4A 파일은 이 Mac에만 저장됩니다(최대 10 MB, 30초).",
            invalid: "파일을 가져올 수 없습니다. 재생 가능한 WAV, MP3, AIFF 또는 M4A 오디오를 선택하세요(최대 10 MB, 30초).",
            previewFailed: "이 알림음을 재생할 수 없습니다.", missing: "이 Mac에서 사용자 지정 오디오를 찾을 수 없습니다. 파일을 선택할 때까지 기본 알림음이 사용됩니다.")
        case .zhHans: return AgentAlertSoundStrings(
            title: "智能体提示音", inputRequired: "等待回答或授权", completed: "任务完成",
            sound: "提示音", volume: "音量", custom: "自定义音频", choose: "选择音频…", preview: "试听", remove: "移除",
            help: "监控的会话可以在任意时长的任务完成时播放提示音。导入的 WAV、MP3、AIFF 或 M4A 文件仅保存在此 Mac 上（最大 10 MB、30 秒）。",
            invalid: "无法导入此文件。请选择可播放的 WAV、MP3、AIFF 或 M4A 音频，大小不超过 10 MB，时长不超过 30 秒。",
            previewFailed: "无法播放此提示音。", missing: "此 Mac 上没有可用的自定义音频。选择文件前将使用默认提示音。")
        case .zhTW: return AgentAlertSoundStrings(
            title: "代理程式提示音", inputRequired: "等待回答或授權", completed: "工作完成",
            sound: "提示音", volume: "音量", custom: "自訂音訊", choose: "選擇音訊…", preview: "試聽", remove: "移除",
            help: "監看的工作階段可在任何長度的工作完成時播放提示音。匯入的 WAV、MP3、AIFF 或 M4A 檔案僅儲存在此 Mac 上（最大 10 MB、30 秒）。",
            invalid: "無法匯入此檔案。請選擇可播放的 WAV、MP3、AIFF 或 M4A 音訊，大小不超過 10 MB，長度不超過 30 秒。",
            previewFailed: "無法播放此提示音。", missing: "此 Mac 上沒有可用的自訂音訊。選擇檔案前將使用預設提示音。")
        case .zhHK: return AgentAlertSoundStrings(
            title: "代理程式提示音", inputRequired: "等候回答或授權", completed: "工作完成",
            sound: "提示音", volume: "音量", custom: "自訂音訊", choose: "選擇音訊…", preview: "試聽", remove: "移除",
            help: "監察的工作階段可在任何長度的工作完成時播放提示音。匯入的 WAV、MP3、AIFF 或 M4A 檔案只儲存在此 Mac 上（最大 10 MB、30 秒）。",
            invalid: "無法匯入此檔案。請選擇可播放的 WAV、MP3、AIFF 或 M4A 音訊，大小不超過 10 MB，長度不超過 30 秒。",
            previewFailed: "無法播放此提示音。", missing: "此 Mac 上沒有可用的自訂音訊。選擇檔案前會使用預設提示音。")
        case .tr: return AgentAlertSoundStrings(
            title: "Ajan sesleri", inputRequired: "Soru veya izin bekleniyor", completed: "Görev tamamlandı",
            sound: "Ses", volume: "Ses düzeyi", custom: "Özel ses", choose: "Ses seç…", preview: "Dinle", remove: "Kaldır",
            help: "İzlenen oturumlarda, süresi ne olursa olsun bir görev tamamlandığında ses çalabilir. İçe aktarılan WAV, MP3, AIFF veya M4A dosyaları bu Mac’te kalır (en fazla 10 MB ve 30 saniye).",
            invalid: "Dosya içe aktarılamadı. En fazla 10 MB ve 30 saniyelik, oynatılabilir WAV, MP3, AIFF veya M4A ses dosyası seçin.",
            previewFailed: "Bu ses oynatılamadı.", missing: "Özel ses bu Mac’te bulunamıyor. Bir dosya seçene kadar varsayılan ses kullanılacak.")
        case .ru: return AgentAlertSoundStrings(
            title: "Звуки агентов", inputRequired: "Ожидается ответ или разрешение", completed: "Задача завершена",
            sound: "Звук", volume: "Громкость", custom: "Свой звук", choose: "Выбрать аудио…", preview: "Прослушать", remove: "Удалить",
            help: "В отслеживаемых сеансах звук может воспроизводиться по завершении задачи любой длительности. Импортированные файлы WAV, MP3, AIFF или M4A остаются на этом Mac (до 10 МБ и 30 секунд).",
            invalid: "Не удалось импортировать файл. Выберите воспроизводимый файл WAV, MP3, AIFF или M4A размером до 10 МБ и длительностью до 30 секунд.",
            previewFailed: "Не удалось воспроизвести этот звук.", missing: "Свой звук недоступен на этом Mac. Пока вы не выберете файл, будет использоваться стандартный звук.")
        case .uk: return AgentAlertSoundStrings(
            title: "Звуки агентів", inputRequired: "Очікується відповідь або дозвіл", completed: "Завдання завершено",
            sound: "Звук", volume: "Гучність", custom: "Власний звук", choose: "Вибрати аудіо…", preview: "Прослухати", remove: "Вилучити",
            help: "У відстежуваних сеансах звук може лунати після завершення завдання будь-якої тривалості. Імпортовані файли WAV, MP3, AIFF або M4A залишаються на цьому Mac (до 10 МБ і 30 секунд).",
            invalid: "Не вдалося імпортувати файл. Виберіть придатний до відтворення файл WAV, MP3, AIFF або M4A розміром до 10 МБ і тривалістю до 30 секунд.",
            previewFailed: "Не вдалося відтворити цей звук.", missing: "Власний звук недоступний на цьому Mac. Поки ви не виберете файл, використовуватиметься стандартний звук.")
        }
    }
}
