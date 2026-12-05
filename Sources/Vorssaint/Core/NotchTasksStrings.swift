// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Tasks page: the input line, the groups, and the empty state.
struct NotchTasksStrings {
    let title: String
    let description: String
    let addPlaceholder: String
    let empty: String
    let overdue: String
    let today: String
    let tomorrow: String
    let later: String
    let noDate: String
}

extension FeatureStrings {
    static func notchTasks(_ language: AppLanguage) -> NotchTasksStrings {
        switch language {
        case .enUS: return NotchTasksStrings(
            title: "Tasks",
            description: "Write a line, press Return, tick the circle. A paper task list in the Dynamic Island.",
            addPlaceholder: "Add a task…",
            empty: "Nothing due. Write a line above.",
            overdue: "Overdue",
            today: "Today",
            tomorrow: "Tomorrow",
            later: "Later",
            noDate: "No date"
        )
        case .es: return NotchTasksStrings(
            title: "Tareas",
            description: "Escribe una línea, pulsa Retorno, marca el círculo. Una lista de tareas en papel en la Dynamic Island.",
            addPlaceholder: "Añade una tarea…",
            empty: "Nada pendiente. Escribe una línea arriba.",
            overdue: "Vencidas",
            today: "Hoy",
            tomorrow: "Mañana",
            later: "Más tarde",
            noDate: "Sin fecha"
        )
        case .ptBR: return NotchTasksStrings(
            title: "Tarefas",
            description: "Escreva uma linha, pressione Return, marque o círculo. Uma lista de tarefas de papel na Dynamic Island.",
            addPlaceholder: "Adicionar uma tarefa…",
            empty: "Nada pendente. Escreva uma linha acima.",
            overdue: "Atrasadas",
            today: "Hoje",
            tomorrow: "Amanhã",
            later: "Depois",
            noDate: "Sem data"
        )
        case .de: return NotchTasksStrings(
            title: "Aufgaben",
            description: "Eine Zeile schreiben, Return drücken, den Kreis abhaken. Eine Aufgabenliste aus Papier in der Dynamic Island.",
            addPlaceholder: "Aufgabe hinzufügen…",
            empty: "Nichts fällig. Schreibe oben eine Zeile.",
            overdue: "Überfällig",
            today: "Heute",
            tomorrow: "Morgen",
            later: "Später",
            noDate: "Kein Datum"
        )
        case .fr: return NotchTasksStrings(
            title: "Tâches",
            description: "Écrivez une ligne, appuyez sur Retour, cochez le cercle. Une liste de tâches en papier dans la Dynamic Island.",
            addPlaceholder: "Ajouter une tâche…",
            empty: "Rien à faire. Écrivez une ligne ci-dessus.",
            overdue: "En retard",
            today: "Aujourd’hui",
            tomorrow: "Demain",
            later: "Plus tard",
            noDate: "Sans date"
        )
        case .it: return NotchTasksStrings(
            title: "Attività",
            description: "Scrivi una riga, premi Invio, spunta il cerchio. Un elenco di attività di carta nella Dynamic Island.",
            addPlaceholder: "Aggiungi un’attività…",
            empty: "Niente in scadenza. Scrivi una riga qui sopra.",
            overdue: "In ritardo",
            today: "Oggi",
            tomorrow: "Domani",
            later: "Più tardi",
            noDate: "Senza data"
        )
        case .tr: return NotchTasksStrings(
            title: "Görevler",
            description: "Bir satır yaz, Return tuşuna bas, daireyi işaretle. Dynamic Island içinde kağıt gibi bir görev listesi.",
            addPlaceholder: "Görev ekle…",
            empty: "Yapılacak bir şey yok. Yukarıya bir satır yaz.",
            overdue: "Gecikmiş",
            today: "Bugün",
            tomorrow: "Yarın",
            later: "Sonra",
            noDate: "Tarihsiz"
        )
        case .ru: return NotchTasksStrings(
            title: "Задачи",
            description: "Напишите строку, нажмите Return, отметьте кружок. Бумажный список задач в Dynamic Island.",
            addPlaceholder: "Добавить задачу…",
            empty: "Ничего не запланировано. Напишите строку выше.",
            overdue: "Просрочено",
            today: "Сегодня",
            tomorrow: "Завтра",
            later: "Позже",
            noDate: "Без даты"
        )
        case .sk: return NotchTasksStrings(
            title: "Úlohy",
            description: "Napíšte riadok, stlačte Return, odškrtnite krúžok. Papierový zoznam úloh v Dynamic Island.",
            addPlaceholder: "Pridať úlohu…",
            empty: "Nič nečaká. Napíšte riadok vyššie.",
            overdue: "Po termíne",
            today: "Dnes",
            tomorrow: "Zajtra",
            later: "Neskôr",
            noDate: "Bez dátumu"
        )
        case .ja: return NotchTasksStrings(
            title: "タスク",
            description: "1行書いて、Returnを押して、丸にチェック。Dynamic Islandの中の紙のタスクリスト。",
            addPlaceholder: "タスクを追加…",
            empty: "予定はありません。上に1行書いてください。",
            overdue: "期限切れ",
            today: "今日",
            tomorrow: "明日",
            later: "後で",
            noDate: "日付なし"
        )
        case .ko: return NotchTasksStrings(
            title: "작업",
            description: "한 줄 쓰고 Return을 누르고 동그라미에 표시하세요. Dynamic Island 속 종이 작업 목록입니다.",
            addPlaceholder: "작업 추가…",
            empty: "할 일이 없습니다. 위에 한 줄 쓰세요.",
            overdue: "기한 지남",
            today: "오늘",
            tomorrow: "내일",
            later: "나중에",
            noDate: "날짜 없음"
        )
        case .uk: return NotchTasksStrings(
            title: "Задачі",
            description: "Напишіть рядок, натисніть Return, позначте кружечок. Паперовий список задач у Dynamic Island.",
            addPlaceholder: "Додати задачу…",
            empty: "Нічого не заплановано. Напишіть рядок вище.",
            overdue: "Прострочено",
            today: "Сьогодні",
            tomorrow: "Завтра",
            later: "Пізніше",
            noDate: "Без дати"
        )
        case .zhHans: return NotchTasksStrings(
            title: "任务",
            description: "写一行，按 Return，勾选圆圈。灵动岛中的纸质任务清单。",
            addPlaceholder: "添加任务…",
            empty: "暂无事项。在上方写一行吧。",
            overdue: "已逾期",
            today: "今天",
            tomorrow: "明天",
            later: "稍后",
            noDate: "无日期"
        )
        case .zhTW: return NotchTasksStrings(
            title: "任務",
            description: "寫一行，按 Return，勾選圓圈。動態島中的紙本任務清單。",
            addPlaceholder: "加入任務…",
            empty: "目前沒有事項。在上方寫一行吧。",
            overdue: "已逾期",
            today: "今天",
            tomorrow: "明天",
            later: "稍後",
            noDate: "無日期"
        )
        case .zhHK: return NotchTasksStrings(
            title: "任務",
            description: "寫一行，按 Return，剔選圓圈。動態島入面嘅紙質任務清單。",
            addPlaceholder: "加入任務…",
            empty: "暫時冇嘢做。在上面寫一行啦。",
            overdue: "已逾期",
            today: "今日",
            tomorrow: "聽日",
            later: "稍後",
            noDate: "冇日期"
        )
        }
    }
}
