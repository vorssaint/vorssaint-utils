// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct AgentLockStrings {
    let name: String
    let hubDescription: String
    let lockNow: String
    let caption: String
    let setUpFirst: String
    let pinField: String
    let questionsCaption: String
    let question1: String
    let question2: String
    let question3: String
    let question4: String
    let question5: String
    let save: String
    let overlayTitle: String
    let overlayHint: String
    let enterPIN: String
    let wrongPIN: String
    let forgotPIN: String
    let answerHint: String
    let wrongAnswer: String
    let otherQuestion: String
    let back: String
    let newPIN: String
    let confirmPIN: String
    let mismatch: String
    let pausedFormat: String

    var questions: [String] { [question1, question2, question3, question4, question5] }

    static func make(_ language: AppLanguage) -> AgentLockStrings {
        FeatureStrings.agentLock(language)
    }
}

extension FeatureStrings {
    static func agentLock(_ language: AppLanguage) -> AgentLockStrings {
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

extension AgentLockStrings {
    static let enUS = AgentLockStrings(
        name: "Agent Lock",
        hubDescription: "Lock the screen with a PIN while agents keep working",
        lockNow: "Lock now",
        caption: "Covers every screen and locks the keyboard while apps and agents keep running. The Mac stays awake until you type your PIN.",
        setUpFirst: "Save a PIN and the answers below before locking.",
        pinField: "4-digit PIN",
        questionsCaption: "Answer at least one. If you forget the PIN, any answered question lets you choose a new one. Accents, capitals and spaces don’t matter.",
        question1: "Name of your first pet",
        question2: "City where you were born",
        question3: "Name of your first school",
        question4: "Your childhood nickname",
        question5: "First name of your best childhood friend",
        save: "Save PIN and answers",
        overlayTitle: "Locked while agents work",
        overlayHint: "Apps keep running and the Mac stays awake",
        enterPIN: "Type your PIN to unlock",
        wrongPIN: "Wrong PIN",
        forgotPIN: "Forgot PIN?",
        answerHint: "Type the answer and press Return",
        wrongAnswer: "That answer doesn’t match",
        otherQuestion: "Another question",
        back: "Back to PIN",
        newPIN: "Choose a new 4-digit PIN",
        confirmPIN: "Type the new PIN again",
        mismatch: "The PINs didn’t match. Choose a new one.",
        pausedFormat: "Too many tries. Try again in %d s"
    )

    static let nl = AgentLockStrings(
        name: "Agentvergrendeling",
        hubDescription: "Vergrendel het scherm met een pincode terwijl agents doorwerken",
        lockNow: "Nu vergrendelen",
        caption: "Bedekt elk scherm en vergrendelt het toetsenbord terwijl apps en agents blijven draaien. De Mac blijft wakker tot je je pincode typt.",
        setUpFirst: "Bewaar eerst een pincode en de antwoorden hieronder.",
        pinField: "Pincode van 4 cijfers",
        questionsCaption: "Beantwoord er minstens één. Ben je de pincode vergeten, dan kun je met elke beantwoorde vraag een nieuwe kiezen. Accenten, hoofdletters en spaties maken niet uit.",
        question1: "Naam van je eerste huisdier",
        question2: "Stad waar je bent geboren",
        question3: "Naam van je eerste school",
        question4: "Je bijnaam als kind",
        question5: "Voornaam van je beste jeugdvriend",
        save: "Pincode en antwoorden bewaren",
        overlayTitle: "Vergrendeld terwijl agents werken",
        overlayHint: "Apps blijven draaien en de Mac blijft wakker",
        enterPIN: "Typ je pincode om te ontgrendelen",
        wrongPIN: "Onjuiste pincode",
        forgotPIN: "Pincode vergeten?",
        answerHint: "Typ het antwoord en druk op Return",
        wrongAnswer: "Dat antwoord klopt niet",
        otherQuestion: "Andere vraag",
        back: "Terug naar pincode",
        newPIN: "Kies een nieuwe pincode van 4 cijfers",
        confirmPIN: "Typ de nieuwe pincode nogmaals",
        mismatch: "De pincodes kwamen niet overeen. Kies een nieuwe.",
        pausedFormat: "Te veel pogingen. Probeer het over %d s opnieuw"
    )

    static let ptBR = AgentLockStrings(
        name: "Bloqueio para agentes",
        hubDescription: "Bloqueia a tela com um PIN enquanto os agentes continuam trabalhando",
        lockNow: "Bloquear agora",
        caption: "Cobre todas as telas e bloqueia o teclado enquanto apps e agentes continuam rodando. O Mac fica acordado até você digitar o PIN.",
        setUpFirst: "Salve um PIN e as respostas abaixo antes de bloquear.",
        pinField: "PIN de 4 dígitos",
        questionsCaption: "Responda pelo menos uma. Se esquecer o PIN, qualquer pergunta respondida permite escolher outro. Acentos, maiúsculas e espaços não importam.",
        question1: "Nome do seu primeiro animal de estimação",
        question2: "Cidade onde você nasceu",
        question3: "Nome da sua primeira escola",
        question4: "Seu apelido de infância",
        question5: "Primeiro nome do seu melhor amigo de infância",
        save: "Salvar PIN e respostas",
        overlayTitle: "Bloqueado enquanto os agentes trabalham",
        overlayHint: "Os apps continuam rodando e o Mac fica acordado",
        enterPIN: "Digite o PIN para desbloquear",
        wrongPIN: "PIN incorreto",
        forgotPIN: "Esqueceu o PIN?",
        answerHint: "Digite a resposta e pressione Return",
        wrongAnswer: "Essa resposta não confere",
        otherQuestion: "Outra pergunta",
        back: "Voltar ao PIN",
        newPIN: "Escolha um novo PIN de 4 dígitos",
        confirmPIN: "Digite o novo PIN de novo",
        mismatch: "Os PINs não coincidem. Escolha outro.",
        pausedFormat: "Tentativas demais. Tente de novo em %d s"
    )

    static let tr = AgentLockStrings(
        name: "Ajan Kilidi",
        hubDescription: "Ajanlar çalışmaya devam ederken ekranı PIN ile kilitler",
        lockNow: "Şimdi kilitle",
        caption: "Uygulamalar ve ajanlar çalışmaya devam ederken tüm ekranları kaplar ve klavyeyi kilitler. PIN’inizi yazana kadar Mac uyanık kalır.",
        setUpFirst: "Kilitlemeden önce bir PIN ve aşağıdaki yanıtları kaydedin.",
        pinField: "4 haneli PIN",
        questionsCaption: "En az birini yanıtlayın. PIN’i unutursanız yanıtladığınız herhangi bir soruyla yenisini seçebilirsiniz. Aksanlar, büyük harfler ve boşluklar önemli değildir.",
        question1: "İlk evcil hayvanınızın adı",
        question2: "Doğduğunuz şehir",
        question3: "İlk okulunuzun adı",
        question4: "Çocukluk lakabınız",
        question5: "En iyi çocukluk arkadaşınızın adı",
        save: "PIN’i ve yanıtları kaydet",
        overlayTitle: "Ajanlar çalışırken kilitli",
        overlayHint: "Uygulamalar çalışmaya devam eder ve Mac uyanık kalır",
        enterPIN: "Kilidi açmak için PIN’inizi yazın",
        wrongPIN: "Yanlış PIN",
        forgotPIN: "PIN’i mi unuttunuz?",
        answerHint: "Yanıtı yazıp Return tuşuna basın",
        wrongAnswer: "Bu yanıt eşleşmiyor",
        otherQuestion: "Başka bir soru",
        back: "PIN’e dön",
        newPIN: "4 haneli yeni bir PIN seçin",
        confirmPIN: "Yeni PIN’i tekrar yazın",
        mismatch: "PIN’ler eşleşmedi. Yeni bir tane seçin.",
        pausedFormat: "Çok fazla deneme. %d sn sonra tekrar deneyin"
    )

    static let ru = AgentLockStrings(
        name: "Блокировка для агентов",
        hubDescription: "Блокирует экран PIN-кодом, пока агенты продолжают работу",
        lockNow: "Заблокировать сейчас",
        caption: "Закрывает все экраны и блокирует клавиатуру, пока приложения и агенты продолжают работать. Mac не уснёт, пока вы не введёте PIN-код.",
        setUpFirst: "Перед блокировкой сохраните PIN-код и ответы ниже.",
        pinField: "PIN-код из 4 цифр",
        questionsCaption: "Ответьте хотя бы на один вопрос. Если вы забудете PIN-код, любой вопрос с ответом позволит выбрать новый. Регистр, диакритика и пробелы не важны.",
        question1: "Кличка вашего первого питомца",
        question2: "Город, где вы родились",
        question3: "Название вашей первой школы",
        question4: "Ваше детское прозвище",
        question5: "Имя вашего лучшего друга детства",
        save: "Сохранить PIN-код и ответы",
        overlayTitle: "Заблокировано, пока работают агенты",
        overlayHint: "Приложения продолжают работать, Mac не уснёт",
        enterPIN: "Введите PIN-код для разблокировки",
        wrongPIN: "Неверный PIN-код",
        forgotPIN: "Забыли PIN-код?",
        answerHint: "Введите ответ и нажмите Return",
        wrongAnswer: "Ответ не совпадает",
        otherQuestion: "Другой вопрос",
        back: "Назад к PIN-коду",
        newPIN: "Выберите новый PIN-код из 4 цифр",
        confirmPIN: "Введите новый PIN-код ещё раз",
        mismatch: "PIN-коды не совпали. Выберите новый.",
        pausedFormat: "Слишком много попыток. Повторите через %d с"
    )

    static let es = AgentLockStrings(
        name: "Bloqueo para agentes",
        hubDescription: "Bloquea la pantalla con un PIN mientras los agentes siguen trabajando",
        lockNow: "Bloquear ahora",
        caption: "Cubre todas las pantallas y bloquea el teclado mientras las apps y los agentes siguen funcionando. El Mac no se duerme hasta que escribas tu PIN.",
        setUpFirst: "Guarda un PIN y las respuestas de abajo antes de bloquear.",
        pinField: "PIN de 4 dígitos",
        questionsCaption: "Responde al menos una. Si olvidas el PIN, cualquier pregunta respondida te permite elegir otro. Los acentos, las mayúsculas y los espacios no importan.",
        question1: "Nombre de tu primera mascota",
        question2: "Ciudad donde naciste",
        question3: "Nombre de tu primera escuela",
        question4: "Tu apodo de la infancia",
        question5: "Nombre de tu mejor amigo de la infancia",
        save: "Guardar PIN y respuestas",
        overlayTitle: "Bloqueado mientras trabajan los agentes",
        overlayHint: "Las apps siguen funcionando y el Mac no se duerme",
        enterPIN: "Escribe tu PIN para desbloquear",
        wrongPIN: "PIN incorrecto",
        forgotPIN: "¿Olvidaste el PIN?",
        answerHint: "Escribe la respuesta y pulsa Enter",
        wrongAnswer: "Esa respuesta no coincide",
        otherQuestion: "Otra pregunta",
        back: "Volver al PIN",
        newPIN: "Elige un PIN nuevo de 4 dígitos",
        confirmPIN: "Vuelve a escribir el PIN nuevo",
        mismatch: "Los PIN no coinciden. Elige uno nuevo.",
        pausedFormat: "Demasiados intentos. Vuelve a intentarlo en %d s"
    )

    static let ca = AgentLockStrings(
        name: "Bloqueig per a agents",
        hubDescription: "Bloqueja la pantalla amb un PIN mentre els agents continuen treballant",
        lockNow: "Bloqueja ara",
        caption: "Cobreix totes les pantalles i bloqueja el teclat mentre les apps i els agents continuen funcionant. El Mac no s’adorm fins que escriguis el PIN.",
        setUpFirst: "Desa un PIN i les respostes de sota abans de bloquejar.",
        pinField: "PIN de 4 xifres",
        questionsCaption: "Respon-ne almenys una. Si oblides el PIN, qualsevol pregunta resposta et permet triar-ne un de nou. Els accents, les majúscules i els espais no importen.",
        question1: "Nom de la teva primera mascota",
        question2: "Ciutat on vas néixer",
        question3: "Nom de la teva primera escola",
        question4: "El teu sobrenom d’infància",
        question5: "Nom del teu millor amic d’infància",
        save: "Desa el PIN i les respostes",
        overlayTitle: "Bloquejat mentre treballen els agents",
        overlayHint: "Les apps continuen funcionant i el Mac no s’adorm",
        enterPIN: "Escriu el PIN per desbloquejar",
        wrongPIN: "PIN incorrecte",
        forgotPIN: "Has oblidat el PIN?",
        answerHint: "Escriu la resposta i prem Retorn",
        wrongAnswer: "Aquesta resposta no coincideix",
        otherQuestion: "Una altra pregunta",
        back: "Torna al PIN",
        newPIN: "Tria un PIN nou de 4 xifres",
        confirmPIN: "Torna a escriure el PIN nou",
        mismatch: "Els PIN no coincideixen. Tria’n un de nou.",
        pausedFormat: "Massa intents. Torna-ho a provar d’aquí a %d s"
    )

    static let sk = AgentLockStrings(
        name: "Zámok pre agentov",
        hubDescription: "Uzamkne obrazovku PIN kódom, kým agenti pracujú ďalej",
        lockNow: "Zamknúť teraz",
        caption: "Zakryje všetky obrazovky a uzamkne klávesnicu, kým aplikácie a agenti bežia ďalej. Mac nezaspí, kým nezadáte PIN kód.",
        setUpFirst: "Pred zamknutím uložte PIN kód a odpovede nižšie.",
        pinField: "4-miestny PIN kód",
        questionsCaption: "Odpovedzte aspoň na jednu otázku. Ak PIN kód zabudnete, ktorákoľvek zodpovedaná otázka vám umožní zvoliť nový. Na diakritike, veľkých písmenách a medzerách nezáleží.",
        question1: "Meno vášho prvého domáceho zvieraťa",
        question2: "Mesto, kde ste sa narodili",
        question3: "Názov vašej prvej školy",
        question4: "Vaša prezývka z detstva",
        question5: "Krstné meno vášho najlepšieho kamaráta z detstva",
        save: "Uložiť PIN kód a odpovede",
        overlayTitle: "Zamknuté, kým pracujú agenti",
        overlayHint: "Aplikácie bežia ďalej a Mac nezaspí",
        enterPIN: "Na odomknutie zadajte PIN kód",
        wrongPIN: "Nesprávny PIN kód",
        forgotPIN: "Zabudli ste PIN kód?",
        answerHint: "Napíšte odpoveď a stlačte Return",
        wrongAnswer: "Táto odpoveď nesedí",
        otherQuestion: "Iná otázka",
        back: "Späť na PIN kód",
        newPIN: "Zvoľte nový 4-miestny PIN kód",
        confirmPIN: "Zadajte nový PIN kód ešte raz",
        mismatch: "PIN kódy sa nezhodujú. Zvoľte nový.",
        pausedFormat: "Príliš veľa pokusov. Skúste to znova o %d s"
    )

    static let cs = AgentLockStrings(
        name: "Zámek pro agenty",
        hubDescription: "Zamkne obrazovku PIN kódem, zatímco agenti pracují dál",
        lockNow: "Zamknout teď",
        caption: "Zakryje všechny obrazovky a zamkne klávesnici, zatímco aplikace a agenti běží dál. Mac neusne, dokud nezadáte PIN kód.",
        setUpFirst: "Před zamknutím uložte PIN kód a odpovědi níže.",
        pinField: "4místný PIN kód",
        questionsCaption: "Odpovězte alespoň na jednu otázku. Pokud PIN kód zapomenete, kterákoli zodpovězená otázka vám umožní zvolit nový. Na diakritice, velkých písmenech a mezerách nezáleží.",
        question1: "Jméno vašeho prvního domácího mazlíčka",
        question2: "Město, kde jste se narodili",
        question3: "Název vaší první školy",
        question4: "Vaše přezdívka z dětství",
        question5: "Křestní jméno vašeho nejlepšího kamaráda z dětství",
        save: "Uložit PIN kód a odpovědi",
        overlayTitle: "Zamčeno, zatímco pracují agenti",
        overlayHint: "Aplikace běží dál a Mac neusne",
        enterPIN: "Pro odemknutí zadejte PIN kód",
        wrongPIN: "Nesprávný PIN kód",
        forgotPIN: "Zapomněli jste PIN kód?",
        answerHint: "Napište odpověď a stiskněte Return",
        wrongAnswer: "Tato odpověď nesouhlasí",
        otherQuestion: "Jiná otázka",
        back: "Zpět na PIN kód",
        newPIN: "Zvolte nový 4místný PIN kód",
        confirmPIN: "Zadejte nový PIN kód znovu",
        mismatch: "PIN kódy se neshodují. Zvolte nový.",
        pausedFormat: "Příliš mnoho pokusů. Zkuste to znovu za %d s"
    )

    static let de = AgentLockStrings(
        name: "Agentensperre",
        hubDescription: "Sperrt den Bildschirm mit einer PIN, während Agenten weiterarbeiten",
        lockNow: "Jetzt sperren",
        caption: "Deckt alle Bildschirme ab und sperrt die Tastatur, während Apps und Agenten weiterlaufen. Der Mac bleibt wach, bis du deine PIN eingibst.",
        setUpFirst: "Speichere vor dem Sperren eine PIN und die Antworten unten.",
        pinField: "4-stellige PIN",
        questionsCaption: "Beantworte mindestens eine. Wenn du die PIN vergisst, kannst du mit jeder beantworteten Frage eine neue wählen. Akzente, Großschreibung und Leerzeichen spielen keine Rolle.",
        question1: "Name deines ersten Haustiers",
        question2: "Stadt, in der du geboren bist",
        question3: "Name deiner ersten Schule",
        question4: "Dein Spitzname als Kind",
        question5: "Vorname deines besten Freundes aus der Kindheit",
        save: "PIN und Antworten speichern",
        overlayTitle: "Gesperrt, während Agenten arbeiten",
        overlayHint: "Apps laufen weiter und der Mac bleibt wach",
        enterPIN: "Gib deine PIN ein, um zu entsperren",
        wrongPIN: "Falsche PIN",
        forgotPIN: "PIN vergessen?",
        answerHint: "Gib die Antwort ein und drücke Enter",
        wrongAnswer: "Diese Antwort stimmt nicht",
        otherQuestion: "Andere Frage",
        back: "Zurück zur PIN",
        newPIN: "Wähle eine neue 4-stellige PIN",
        confirmPIN: "Gib die neue PIN noch einmal ein",
        mismatch: "Die PINs stimmen nicht überein. Wähle eine neue.",
        pausedFormat: "Zu viele Versuche. Versuche es in %d s erneut"
    )

    static let fr = AgentLockStrings(
        name: "Verrou pour agents",
        hubDescription: "Verrouille l’écran avec un code pendant que les agents continuent de travailler",
        lockNow: "Verrouiller maintenant",
        caption: "Couvre tous les écrans et verrouille le clavier pendant que les apps et les agents continuent de tourner. Le Mac reste éveillé jusqu’à ce que vous saisissiez votre code.",
        setUpFirst: "Enregistrez un code et les réponses ci-dessous avant de verrouiller.",
        pinField: "Code à 4 chiffres",
        questionsCaption: "Répondez à au moins une question. Si vous oubliez le code, une seule bonne réponse permet d’en choisir un nouveau. Les accents, les majuscules et les espaces ne comptent pas.",
        question1: "Nom de votre premier animal de compagnie",
        question2: "Ville où vous êtes né",
        question3: "Nom de votre première école",
        question4: "Votre surnom d’enfance",
        question5: "Prénom de votre meilleur ami d’enfance",
        save: "Enregistrer le code et les réponses",
        overlayTitle: "Verrouillé pendant que les agents travaillent",
        overlayHint: "Les apps continuent de tourner et le Mac reste éveillé",
        enterPIN: "Saisissez votre code pour déverrouiller",
        wrongPIN: "Code incorrect",
        forgotPIN: "Code oublié\u{00A0}?",
        answerHint: "Saisissez la réponse et appuyez sur Retour",
        wrongAnswer: "Cette réponse ne correspond pas",
        otherQuestion: "Autre question",
        back: "Revenir au code",
        newPIN: "Choisissez un nouveau code à 4 chiffres",
        confirmPIN: "Saisissez à nouveau le nouveau code",
        mismatch: "Les codes ne correspondent pas. Choisissez-en un nouveau.",
        pausedFormat: "Trop de tentatives. Réessayez dans %d s"
    )

    static let it = AgentLockStrings(
        name: "Blocco per agenti",
        hubDescription: "Blocca lo schermo con un PIN mentre gli agenti continuano a lavorare",
        lockNow: "Blocca ora",
        caption: "Copre tutti gli schermi e blocca la tastiera mentre app e agenti continuano a funzionare. Il Mac resta attivo finché non digiti il PIN.",
        setUpFirst: "Prima di bloccare, salva un PIN e le risposte qui sotto.",
        pinField: "PIN di 4 cifre",
        questionsCaption: "Rispondi ad almeno una domanda. Se dimentichi il PIN, una sola risposta corretta ti permette di sceglierne uno nuovo. Accenti, maiuscole e spazi non contano.",
        question1: "Nome del tuo primo animale domestico",
        question2: "Città in cui sei nato",
        question3: "Nome della tua prima scuola",
        question4: "Il tuo soprannome da bambino",
        question5: "Nome del tuo migliore amico d’infanzia",
        save: "Salva PIN e risposte",
        overlayTitle: "Bloccato mentre gli agenti lavorano",
        overlayHint: "Le app continuano a funzionare e il Mac resta attivo",
        enterPIN: "Digita il PIN per sbloccare",
        wrongPIN: "PIN errato",
        forgotPIN: "PIN dimenticato?",
        answerHint: "Digita la risposta e premi Invio",
        wrongAnswer: "Questa risposta non corrisponde",
        otherQuestion: "Un’altra domanda",
        back: "Torna al PIN",
        newPIN: "Scegli un nuovo PIN di 4 cifre",
        confirmPIN: "Digita di nuovo il nuovo PIN",
        mismatch: "I PIN non corrispondono. Scegline uno nuovo.",
        pausedFormat: "Troppi tentativi. Riprova tra %d s"
    )

    static let ja = AgentLockStrings(
        name: "エージェントロック",
        hubDescription: "エージェントの作業を続けたまま画面をPINでロック",
        lockNow: "今すぐロック",
        caption: "アプリとエージェントを動かしたまま、すべての画面を覆ってキーボードをロックします。PINを入力するまでMacはスリープしません。",
        setUpFirst: "ロックする前に、PINと下の回答を保存してください。",
        pinField: "4桁のPIN",
        questionsCaption: "少なくとも1つ答えてください。PINを忘れても、答えた質問のどれか1つに正しく答えれば新しいPINを設定できます。ロック画面では入力メソッドを使えないため、回答はローマ字か数字で保存してください。",
        question1: "初めて飼ったペットの名前",
        question2: "生まれた都市",
        question3: "最初に通った学校の名前",
        question4: "子どもの頃のあだ名",
        question5: "子どもの頃の親友の名前",
        save: "PINと回答を保存",
        overlayTitle: "エージェントの作業中はロック中",
        overlayHint: "アプリは動作を続け、Macはスリープしません",
        enterPIN: "ロックを解除するにはPINを入力",
        wrongPIN: "PINが違います",
        forgotPIN: "PINを忘れた場合",
        answerHint: "回答を入力してReturnキーを押してください",
        wrongAnswer: "回答が一致しません",
        otherQuestion: "別の質問",
        back: "PINに戻る",
        newPIN: "新しい4桁のPINを選択",
        confirmPIN: "新しいPINをもう一度入力",
        mismatch: "PINが一致しませんでした。新しいPINを選択してください。",
        pausedFormat: "試行回数が多すぎます。%d秒後にもう一度お試しください"
    )

    static let ko = AgentLockStrings(
        name: "에이전트 잠금",
        hubDescription: "에이전트가 계속 작업하는 동안 PIN으로 화면 잠금",
        lockNow: "지금 잠그기",
        caption: "앱과 에이전트가 계속 실행되는 동안 모든 화면을 가리고 키보드를 잠급니다. PIN을 입력할 때까지 Mac은 잠자기 상태로 전환되지 않습니다.",
        setUpFirst: "잠그기 전에 PIN과 아래 답변을 저장하세요.",
        pinField: "4자리 PIN",
        questionsCaption: "질문에 하나 이상 답하세요. PIN을 잊어버려도 답한 질문 중 하나만 맞히면 새 PIN을 정할 수 있습니다. 잠금 화면에서는 입력기를 쓸 수 없으므로 답변은 영문자나 숫자로 저장하세요.",
        question1: "처음 키운 반려동물의 이름",
        question2: "태어난 도시",
        question3: "처음 다닌 학교 이름",
        question4: "어릴 적 별명",
        question5: "어릴 적 가장 친한 친구의 이름",
        save: "PIN 및 답변 저장",
        overlayTitle: "에이전트 작업 중 잠김",
        overlayHint: "앱은 계속 실행되고 Mac은 잠자기 상태로 전환되지 않습니다",
        enterPIN: "잠금을 해제하려면 PIN을 입력하세요",
        wrongPIN: "PIN이 올바르지 않습니다",
        forgotPIN: "PIN을 잊으셨나요?",
        answerHint: "답변을 입력하고 Return 키를 누르세요",
        wrongAnswer: "답변이 일치하지 않습니다",
        otherQuestion: "다른 질문",
        back: "PIN으로 돌아가기",
        newPIN: "새 4자리 PIN을 정하세요",
        confirmPIN: "새 PIN을 한 번 더 입력하세요",
        mismatch: "PIN이 일치하지 않습니다. 새 PIN을 정하세요.",
        pausedFormat: "시도 횟수가 너무 많습니다. %d초 후에 다시 시도하세요"
    )

    static let zhHans = AgentLockStrings(
        name: "智能体锁定",
        hubDescription: "智能体继续工作时，用 PIN 锁定屏幕",
        lockNow: "立即锁定",
        caption: "覆盖所有屏幕并锁定键盘，应用和智能体继续运行。在你输入 PIN 之前，Mac 不会进入睡眠。",
        setUpFirst: "锁定前，请先保存 PIN 和下方的答案。",
        pinField: "4 位数 PIN",
        questionsCaption: "至少回答一个问题。忘记 PIN 时，答对任意一个已回答的问题即可设置新的 PIN。锁定画面无法使用输入法，请用拼音字母或数字保存答案。",
        question1: "你的第一只宠物的名字",
        question2: "你出生的城市",
        question3: "你的第一所学校的名称",
        question4: "你的童年昵称",
        question5: "你童年最好朋友的名字",
        save: "保存 PIN 和答案",
        overlayTitle: "智能体工作期间已锁定",
        overlayHint: "应用继续运行，Mac 不会进入睡眠",
        enterPIN: "输入 PIN 以解锁",
        wrongPIN: "PIN 不正确",
        forgotPIN: "忘记 PIN？",
        answerHint: "输入答案后按回车键",
        wrongAnswer: "答案不匹配",
        otherQuestion: "换一个问题",
        back: "返回 PIN",
        newPIN: "设置新的 4 位数 PIN",
        confirmPIN: "再次输入新的 PIN",
        mismatch: "两次输入的 PIN 不一致。请重新设置。",
        pausedFormat: "尝试次数过多。请在 %d 秒后重试"
    )

    static let zhTW = AgentLockStrings(
        name: "代理鎖定",
        hubDescription: "代理繼續工作時，用 PIN 碼鎖定螢幕",
        lockNow: "立即鎖定",
        caption: "覆蓋所有螢幕並鎖定鍵盤，App 與代理會繼續執行。在你輸入 PIN 碼之前，Mac 不會進入睡眠。",
        setUpFirst: "鎖定前，請先儲存 PIN 碼和下方的答案。",
        pinField: "4 位數 PIN 碼",
        questionsCaption: "至少回答一個問題。忘記 PIN 碼時，答對任一已回答的問題即可設定新的 PIN 碼。鎖定畫面無法使用輸入法，請以英文字母或數字儲存答案。",
        question1: "你的第一隻寵物的名字",
        question2: "你出生的城市",
        question3: "你的第一所學校的名稱",
        question4: "你的童年綽號",
        question5: "你童年最好朋友的名字",
        save: "儲存 PIN 碼和答案",
        overlayTitle: "代理工作期間已鎖定",
        overlayHint: "App 會繼續執行，Mac 不會進入睡眠",
        enterPIN: "輸入 PIN 碼以解鎖",
        wrongPIN: "PIN 碼不正確",
        forgotPIN: "忘記 PIN 碼？",
        answerHint: "輸入答案後按 Return 鍵",
        wrongAnswer: "答案不相符",
        otherQuestion: "換一個問題",
        back: "返回 PIN 碼",
        newPIN: "設定新的 4 位數 PIN 碼",
        confirmPIN: "再次輸入新的 PIN 碼",
        mismatch: "兩次輸入的 PIN 碼不一致。請重新設定。",
        pausedFormat: "嘗試次數過多。請在 %d 秒後再試一次"
    )

    static let zhHK = AgentLockStrings(
        name: "代理鎖定",
        hubDescription: "代理繼續工作時，以 PIN 碼鎖定螢幕",
        lockNow: "立即鎖定",
        caption: "覆蓋所有螢幕並鎖定鍵盤，App 和代理會繼續運行。在你輸入 PIN 碼之前，Mac 不會進入睡眠。",
        setUpFirst: "鎖定前，請先儲存 PIN 碼和下面的答案。",
        pinField: "4 位數字 PIN 碼",
        questionsCaption: "至少回答一條問題。忘記 PIN 碼時，答對任何一條已回答的問題即可設定新的 PIN 碼。鎖定畫面無法使用輸入法，請以英文字母或數字儲存答案。",
        question1: "你第一隻寵物的名字",
        question2: "你出生的城市",
        question3: "你第一間學校的名稱",
        question4: "你的童年花名",
        question5: "你童年最好朋友的名字",
        save: "儲存 PIN 碼和答案",
        overlayTitle: "代理工作期間已鎖定",
        overlayHint: "App 會繼續運行，Mac 不會進入睡眠",
        enterPIN: "輸入 PIN 碼以解鎖",
        wrongPIN: "PIN 碼不正確",
        forgotPIN: "忘記 PIN 碼？",
        answerHint: "輸入答案後按 Return 鍵",
        wrongAnswer: "答案不符",
        otherQuestion: "換一條問題",
        back: "返回 PIN 碼",
        newPIN: "設定新的 4 位數字 PIN 碼",
        confirmPIN: "再次輸入新的 PIN 碼",
        mismatch: "兩次輸入的 PIN 碼不一致。請重新設定。",
        pausedFormat: "嘗試次數過多。請於 %d 秒後再試"
    )

    static let uk = AgentLockStrings(
        name: "Блокування для агентів",
        hubDescription: "Блокує екран PIN-кодом, поки агенти продовжують роботу",
        lockNow: "Заблокувати зараз",
        caption: "Закриває всі екрани й блокує клавіатуру, поки програми та агенти продовжують працювати. Mac не засне, доки ви не введете PIN-код.",
        setUpFirst: "Перед блокуванням збережіть PIN-код і відповіді нижче.",
        pinField: "PIN-код із 4 цифр",
        questionsCaption: "Дайте відповідь хоча б на одне запитання. Якщо ви забудете PIN-код, будь-яке запитання з відповіддю дасть змогу вибрати новий. Регістр, діакритика й пробіли не мають значення.",
        question1: "Кличка вашого першого улюбленця",
        question2: "Місто, де ви народилися",
        question3: "Назва вашої першої школи",
        question4: "Ваше дитяче прізвисько",
        question5: "Ім’я вашого найкращого друга дитинства",
        save: "Зберегти PIN-код і відповіді",
        overlayTitle: "Заблоковано, поки працюють агенти",
        overlayHint: "Програми працюють далі, Mac не засне",
        enterPIN: "Введіть PIN-код, щоб розблокувати",
        wrongPIN: "Неправильний PIN-код",
        forgotPIN: "Забули PIN-код?",
        answerHint: "Введіть відповідь і натисніть Return",
        wrongAnswer: "Відповідь не збігається",
        otherQuestion: "Інше запитання",
        back: "Назад до PIN-коду",
        newPIN: "Виберіть новий PIN-код із 4 цифр",
        confirmPIN: "Введіть новий PIN-код ще раз",
        mismatch: "PIN-коди не збіглися. Виберіть новий.",
        pausedFormat: "Забагато спроб. Повторіть через %d с"
    )
}
