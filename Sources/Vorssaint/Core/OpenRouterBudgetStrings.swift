// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct OpenRouterBudgetStrings {
    let explanation: String
    let connect: String
    let disconnect: String
    let apiKey: String
    let budget: String
    let unlimited: String
    let invalidKey: String
    let managementKey: String
    let unavailable: String
    let rateLimited: String
    let storage: String
    let key: String
    let member: String
    let workspace: String
    let organization: String

    func scope(_ scope: OpenRouterBudgetReading.Scope?) -> String {
        switch scope {
        case .keyLimit: return key
        case .member: return member
        case .workspace: return workspace
        case .organization: return organization
        case nil: return budget
        }
    }

    func error(_ failure: OpenRouterBudgetError) -> String {
        switch failure {
        case .invalidKey: return invalidKey
        case .managementKey: return managementKey
        case .storage: return storage
        case .rateLimited: return rateLimited
        case .unavailable, .invalidResponse: return unavailable
        }
    }
}

extension FeatureStrings {
    static func openRouterBudget(_ language: AppLanguage) -> OpenRouterBudgetStrings {
        switch language {
        case .enUS: return OpenRouterBudgetStrings(
            explanation: "Stores your key in Keychain and sends it only to OpenRouter to read its budget. Checks about every five minutes while the AI page is open. No model requests.",
            connect: "Test and connect",
            disconnect: "Disconnect",
            apiKey: "API key",
            budget: "Budget",
            unlimited: "No reported allowance",
            invalidKey: "Check your API key.",
            managementKey: "Use an ordinary API key, not a management key.",
            unavailable: "Could not read the budget. Try again.",
            rateLimited: "Rate limited. Try again later.",
            storage: "Could not access Keychain.",
            key: "Key budget",
            member: "Member budget",
            workspace: "Workspace budget",
            organization: "Organization budget")
        case .nl: return OpenRouterBudgetStrings(
            explanation: "Bewaart je sleutel in Sleutelhanger en stuurt die alleen naar OpenRouter om het budget te lezen. Controleert ongeveer elke vijf minuten zolang de AI-pagina open is. Geen modelaanvragen.",
            connect: "Test en verbind",
            disconnect: "Verbreek verbinding",
            apiKey: "API-sleutel",
            budget: "Budget",
            unlimited: "Geen opgegeven limiet",
            invalidKey: "Controleer je API-sleutel.",
            managementKey: "Gebruik een gewone API-sleutel, geen beheersleutel.",
            unavailable: "Budget niet beschikbaar. Probeer opnieuw.",
            rateLimited: "Te veel aanvragen. Probeer later opnieuw.",
            storage: "Geen toegang tot Sleutelhanger.",
            key: "Sleutelbudget",
            member: "Ledenbudget",
            workspace: "Werkruimtebudget",
            organization: "Organisatiebudget")
        case .ptBR: return OpenRouterBudgetStrings(
            explanation: "Armazena sua chave nas Chaves e a envia somente ao OpenRouter para ler o orçamento. Verifica a cada cinco minutos enquanto a página de IA está aberta. Não envia solicitações a modelos.",
            connect: "Testar e conectar",
            disconnect: "Desconectar",
            apiKey: "Chave de API",
            budget: "Orçamento",
            unlimited: "Sem limite informado",
            invalidKey: "Verifique sua chave de API.",
            managementKey: "Use uma chave de API comum, não uma chave de gerenciamento.",
            unavailable: "Não foi possível ler o orçamento. Tente novamente.",
            rateLimited: "Limite de solicitações atingido. Tente mais tarde.",
            storage: "Não foi possível acessar as Chaves.",
            key: "Orçamento da chave",
            member: "Orçamento do membro",
            workspace: "Orçamento do espaço de trabalho",
            organization: "Orçamento da organização")
        case .tr: return OpenRouterBudgetStrings(
            explanation: "Anahtarınızı Anahtar Zinciri’nde saklar ve bütçeyi okumak için yalnızca OpenRouter’a gönderir. YZ sayfası açıkken yaklaşık beş dakikada bir denetler. Modele istek göndermez.",
            connect: "Dene ve bağlan",
            disconnect: "Bağlantıyı kes",
            apiKey: "API anahtarı",
            budget: "Bütçe",
            unlimited: "Bildirilen sınır yok",
            invalidKey: "API anahtarınızı denetleyin.",
            managementKey: "Yönetim anahtarı yerine normal bir API anahtarı kullanın.",
            unavailable: "Bütçe okunamadı. Yeniden deneyin.",
            rateLimited: "İstek sınırına ulaşıldı. Daha sonra deneyin.",
            storage: "Anahtar Zinciri’ne erişilemedi.",
            key: "Anahtar bütçesi",
            member: "Üye bütçesi",
            workspace: "Çalışma alanı bütçesi",
            organization: "Kuruluş bütçesi")
        case .ru: return OpenRouterBudgetStrings(
            explanation: "Хранит ключ в Связке ключей и отправляет его только в OpenRouter для чтения бюджета. Проверяет примерно каждые пять минут, пока открыта страница ИИ. Запросы к моделям не отправляются.",
            connect: "Проверить и подключить",
            disconnect: "Отключить",
            apiKey: "Ключ API",
            budget: "Бюджет",
            unlimited: "Лимит не указан",
            invalidKey: "Проверьте ключ API.",
            managementKey: "Используйте обычный ключ API, а не ключ управления.",
            unavailable: "Не удалось прочитать бюджет. Повторите попытку.",
            rateLimited: "Слишком много запросов. Повторите позже.",
            storage: "Нет доступа к Связке ключей.",
            key: "Бюджет ключа",
            member: "Бюджет участника",
            workspace: "Бюджет рабочего пространства",
            organization: "Бюджет организации")
        case .es: return OpenRouterBudgetStrings(
            explanation: "Guarda la clave en el Llavero y la envía solo a OpenRouter para consultar su presupuesto. Comprueba cada cinco minutos mientras la página de IA está abierta. No envía solicitudes a modelos.",
            connect: "Probar y conectar",
            disconnect: "Desconectar",
            apiKey: "Clave de API",
            budget: "Presupuesto",
            unlimited: "Sin límite comunicado",
            invalidKey: "Comprueba tu clave de API.",
            managementKey: "Usa una clave de API normal, no una de administración.",
            unavailable: "No se pudo leer el presupuesto. Inténtalo de nuevo.",
            rateLimited: "Demasiadas solicitudes. Inténtalo más tarde.",
            storage: "No se pudo acceder al Llavero.",
            key: "Presupuesto de la clave",
            member: "Presupuesto del miembro",
            workspace: "Presupuesto del espacio de trabajo",
            organization: "Presupuesto de la organización")
        case .sk: return OpenRouterBudgetStrings(
            explanation: "Uloží kľúč do Kľúčenky a odošle ho iba službe OpenRouter na čítanie rozpočtu. Kontroluje približne každých päť minút, kým je otvorená stránka AI. Neposiela požiadavky modelom.",
            connect: "Otestovať a pripojiť",
            disconnect: "Odpojiť",
            apiKey: "Kľúč API",
            budget: "Rozpočet",
            unlimited: "Limit nie je uvedený",
            invalidKey: "Skontrolujte kľúč API.",
            managementKey: "Použite bežný kľúč API, nie správcovský.",
            unavailable: "Rozpočet sa nepodarilo načítať. Skúste znova.",
            rateLimited: "Príliš veľa požiadaviek. Skúste neskôr.",
            storage: "Prístup ku Kľúčenke zlyhal.",
            key: "Rozpočet kľúča",
            member: "Rozpočet člena",
            workspace: "Rozpočet pracovného priestoru",
            organization: "Rozpočet organizácie")
        case .cs: return OpenRouterBudgetStrings(
            explanation: "Uloží klíč do Klíčenky a odešle jej pouze službě OpenRouter pro čtení rozpočtu. Kontroluje přibližně každých pět minut, dokud je otevřená stránka AI. Neposílá požadavky modelům.",
            connect: "Otestovat a připojit",
            disconnect: "Odpojit",
            apiKey: "Klíč API",
            budget: "Rozpočet",
            unlimited: "Limit není uveden",
            invalidKey: "Zkontrolujte klíč API.",
            managementKey: "Použijte běžný klíč API, nikoli správcovský.",
            unavailable: "Rozpočet se nepodařilo načíst. Zkuste to znovu.",
            rateLimited: "Příliš mnoho požadavků. Zkuste to později.",
            storage: "Přístup ke Klíčence selhal.",
            key: "Rozpočet klíče",
            member: "Rozpočet člena",
            workspace: "Rozpočet pracovního prostoru",
            organization: "Rozpočet organizace")
        case .de: return OpenRouterBudgetStrings(
            explanation: "Speichert den Schlüssel im Schlüsselbund und sendet ihn nur an OpenRouter, um das Budget zu lesen. Prüft etwa alle fünf Minuten, solange die KI-Seite geöffnet ist. Keine Modellanfragen.",
            connect: "Testen und verbinden",
            disconnect: "Trennen",
            apiKey: "API-Schlüssel",
            budget: "Budget",
            unlimited: "Kein Limit gemeldet",
            invalidKey: "Prüfe deinen API-Schlüssel.",
            managementKey: "Verwende einen normalen API-Schlüssel, keinen Verwaltungsschlüssel.",
            unavailable: "Budget konnte nicht gelesen werden. Erneut versuchen.",
            rateLimited: "Zu viele Anfragen. Später erneut versuchen.",
            storage: "Kein Zugriff auf den Schlüsselbund.",
            key: "Schlüsselbudget",
            member: "Mitgliedsbudget",
            workspace: "Arbeitsbereichsbudget",
            organization: "Organisationsbudget")
        case .fr: return OpenRouterBudgetStrings(
            explanation: "Conserve la clé dans le Trousseau et l’envoie uniquement à OpenRouter pour lire son budget. Vérifie environ toutes les cinq minutes tant que la page IA est ouverte. Aucune requête aux modèles.",
            connect: "Tester et connecter",
            disconnect: "Déconnecter",
            apiKey: "Clé API",
            budget: "Budget",
            unlimited: "Aucune limite indiquée",
            invalidKey: "Vérifiez votre clé API.",
            managementKey: "Utilisez une clé API ordinaire, pas une clé de gestion.",
            unavailable: "Impossible de lire le budget. Réessayez.",
            rateLimited: "Trop de requêtes. Réessayez plus tard.",
            storage: "Impossible d’accéder au Trousseau.",
            key: "Budget de la clé",
            member: "Budget du membre",
            workspace: "Budget de l’espace de travail",
            organization: "Budget de l’organisation")
        case .it: return OpenRouterBudgetStrings(
            explanation: "Salva la chiave nel Portachiavi e la invia solo a OpenRouter per leggere il budget. Controlla circa ogni cinque minuti mentre la pagina IA è aperta. Nessuna richiesta ai modelli.",
            connect: "Verifica e connetti",
            disconnect: "Disconnetti",
            apiKey: "Chiave API",
            budget: "Budget",
            unlimited: "Nessun limite indicato",
            invalidKey: "Controlla la chiave API.",
            managementKey: "Usa una normale chiave API, non una chiave di gestione.",
            unavailable: "Impossibile leggere il budget. Riprova.",
            rateLimited: "Troppe richieste. Riprova più tardi.",
            storage: "Impossibile accedere al Portachiavi.",
            key: "Budget della chiave",
            member: "Budget del membro",
            workspace: "Budget dello spazio di lavoro",
            organization: "Budget dell’organizzazione")
        case .ja: return OpenRouterBudgetStrings(
            explanation: "キーをキーチェーンに保存し、予算を読み取るためにOpenRouterにのみ送信します。AIページを開いている間、約5分ごとに確認します。モデルへのリクエストは送信しません。",
            connect: "テストして接続",
            disconnect: "接続解除",
            apiKey: "APIキー",
            budget: "予算",
            unlimited: "上限の報告なし",
            invalidKey: "APIキーを確認してください。",
            managementKey: "管理キーではなく通常のAPIキーを使用してください。",
            unavailable: "予算を読み取れませんでした。再試行してください。",
            rateLimited: "リクエストが多すぎます。後で再試行してください。",
            storage: "キーチェーンにアクセスできませんでした。",
            key: "キーの予算",
            member: "メンバーの予算",
            workspace: "ワークスペースの予算",
            organization: "組織の予算")
        case .ko: return OpenRouterBudgetStrings(
            explanation: "키를 키체인에 저장하고 예산을 읽기 위해 OpenRouter에만 전송합니다. AI 페이지가 열려 있는 동안 약 5분마다 확인합니다. 모델 요청은 보내지 않습니다.",
            connect: "테스트 및 연결",
            disconnect: "연결 해제",
            apiKey: "API 키",
            budget: "예산",
            unlimited: "보고된 한도 없음",
            invalidKey: "API 키를 확인하세요.",
            managementKey: "관리 키가 아닌 일반 API 키를 사용하세요.",
            unavailable: "예산을 읽을 수 없습니다. 다시 시도하세요.",
            rateLimited: "요청이 너무 많습니다. 나중에 다시 시도하세요.",
            storage: "키체인에 접근할 수 없습니다.",
            key: "키 예산",
            member: "멤버 예산",
            workspace: "워크스페이스 예산",
            organization: "조직 예산")
        case .uk: return OpenRouterBudgetStrings(
            explanation: "Зберігає ключ у В’язці ключів і надсилає його лише до OpenRouter для читання бюджету. Перевіряє приблизно кожні п’ять хвилин, поки відкрита сторінка ШІ. Запити до моделей не надсилаються.",
            connect: "Перевірити й підключити",
            disconnect: "Відключити",
            apiKey: "Ключ API",
            budget: "Бюджет",
            unlimited: "Ліміт не вказано",
            invalidKey: "Перевірте ключ API.",
            managementKey: "Використовуйте звичайний ключ API, а не ключ керування.",
            unavailable: "Не вдалося прочитати бюджет. Спробуйте ще раз.",
            rateLimited: "Забагато запитів. Спробуйте пізніше.",
            storage: "Немає доступу до В’язки ключів.",
            key: "Бюджет ключа",
            member: "Бюджет учасника",
            workspace: "Бюджет робочого простору",
            organization: "Бюджет організації")
        case .zhHans: return OpenRouterBudgetStrings(
            explanation: "将密钥存储在钥匙串中，并仅发送给OpenRouter以读取预算。AI页面打开时约每五分钟检查一次。不发送模型请求。",
            connect: "测试并连接",
            disconnect: "断开连接",
            apiKey: "API密钥",
            budget: "预算",
            unlimited: "未报告额度",
            invalidKey: "请检查API密钥。",
            managementKey: "请使用普通API密钥，而不是管理密钥。",
            unavailable: "无法读取预算，请重试。",
            rateLimited: "请求过多，请稍后重试。",
            storage: "无法访问钥匙串。",
            key: "密钥预算",
            member: "成员预算",
            workspace: "工作区预算",
            organization: "组织预算")
        case .zhTW: return OpenRouterBudgetStrings(
            explanation: "將密鑰儲存在鑰匙圈中，並僅傳送給OpenRouter以讀取預算。AI頁面開啟時約每五分鐘檢查一次。不傳送模型請求。",
            connect: "測試並連線",
            disconnect: "中斷連線",
            apiKey: "API密鑰",
            budget: "預算",
            unlimited: "未回報額度",
            invalidKey: "請檢查API密鑰。",
            managementKey: "請使用一般API密鑰，而非管理密鑰。",
            unavailable: "無法讀取預算，請重試。",
            rateLimited: "請求過多，請稍後重試。",
            storage: "無法存取鑰匙圈。",
            key: "密鑰預算",
            member: "成員預算",
            workspace: "工作區預算",
            organization: "組織預算")
        case .zhHK: return OpenRouterBudgetStrings(
            explanation: "將密鑰儲存在鑰匙圈中，並只傳送至OpenRouter以讀取預算。AI頁面開啟時約每五分鐘檢查一次。不傳送模型請求。",
            connect: "測試並連線",
            disconnect: "中斷連線",
            apiKey: "API密鑰",
            budget: "預算",
            unlimited: "未有回報額度",
            invalidKey: "請檢查API密鑰。",
            managementKey: "請使用一般API密鑰，而非管理密鑰。",
            unavailable: "無法讀取預算，請重試。",
            rateLimited: "請求過多，請稍後重試。",
            storage: "無法存取鑰匙圈。",
            key: "密鑰預算",
            member: "成員預算",
            workspace: "工作區預算",
            organization: "機構預算")
        case .ca: return OpenRouterBudgetStrings(
            explanation: "Desa la clau al Clauer i l’envia només a OpenRouter per llegir-ne el pressupost. Comprova cada cinc minuts mentre la pàgina d’IA és oberta. No envia peticions als models.",
            connect: "Prova i connecta",
            disconnect: "Desconnecta",
            apiKey: "Clau API",
            budget: "Pressupost",
            unlimited: "Sense límit comunicat",
            invalidKey: "Comprova la clau API.",
            managementKey: "Fes servir una clau API normal, no una de gestió.",
            unavailable: "No s’ha pogut llegir el pressupost. Torna-ho a provar.",
            rateLimited: "Massa peticions. Torna-ho a provar més tard.",
            storage: "No s’ha pogut accedir al Clauer.",
            key: "Pressupost de la clau",
            member: "Pressupost del membre",
            workspace: "Pressupost de l’espai de treball",
            organization: "Pressupost de l’organització")
        }
    }
}
