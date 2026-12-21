// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct NotchNotificationStrings {
    let title: String
    let description: String
    let privacy: String
    let empty: String
    let waiting: String
    let open: String
    let dismiss: String
    let clearAll: String
    let unavailable: String
    let hideSystemBanner: String
    let hideSystemBannerHint: String
}

extension FeatureStrings {
    static func notchNotifications(_ language: AppLanguage) -> NotchNotificationStrings {
        switch language {
        case .enUS: return NotchNotificationStrings(
            title: "Notifications",
            description: "New system notifications in the Dynamic Island.",
            privacy: "Show new visible banners only. Messages stay in memory and are cleared when you lock this Mac or turn this off.",
            empty: "New notifications will appear here",
            waiting: "Waiting for the system notification service",
            open: "Open",
            dismiss: "Dismiss",
            clearAll: "Clear All",
            unavailable: "This notification can no longer accept this action.",
            hideSystemBanner: "Hide the system banner",
            hideSystemBannerHint: "Hide the original while the Dynamic Island shows it. To mirror an app’s notifications, keep its desktop alerts on in macOS.")
        case .nl: return NotchNotificationStrings(
            title: "Meldingen",
            description: "Nieuwe systeemmeldingen in Dynamic Island.",
            privacy: "Toon alleen nieuwe zichtbare stroken. Berichten blijven in het geheugen en worden gewist als je deze Mac vergrendelt of dit uitschakelt.",
            empty: "Nieuwe meldingen verschijnen hier",
            waiting: "Wachten op de systeemmeldingsdienst",
            open: "Open",
            dismiss: "Sluit",
            clearAll: "Wis alles",
            unavailable: "Deze melding kan deze actie niet meer verwerken.",
            hideSystemBanner: "Verberg de systeemstrook",
            hideSystemBannerHint: "Verberg het origineel zolang Dynamic Island de melding toont. Laat de bureaubladmeldingen van een app in macOS ingeschakeld om de meldingen hier weer te geven.")
        case .ptBR: return NotchNotificationStrings(
            title: "Notificações",
            description: "Novas notificações do sistema no Dynamic Island.",
            privacy: "Mostre apenas os novos avisos visíveis. As mensagens ficam na memória e somem ao bloquear este Mac ou desligar o recurso.",
            empty: "As novas notificações vão aparecer aqui",
            waiting: "Aguardando as notificações do sistema",
            open: "Abrir",
            dismiss: "Dispensar",
            clearAll: "Limpar tudo",
            unavailable: "Esta notificação não aceita mais esta ação.",
            hideSystemBanner: "Esconder aviso do sistema",
            hideSystemBannerHint: "Esconde o aviso original enquanto o Dynamic Island o mostra. Para ver os avisos de um app na ilha, mantenha os alertas desse app ativados na mesa do macOS.")
        case .es: return NotchNotificationStrings(
            title: "Notificaciones",
            description: "Nuevas notificaciones del sistema en el Dynamic Island.",
            privacy: "Muestra solo los avisos nuevos visibles. Los mensajes se guardan en memoria y se borran al bloquear este Mac o desactivar la función.",
            empty: "Las nuevas notificaciones aparecerán aquí",
            waiting: "Esperando las notificaciones del sistema",
            open: "Abrir",
            dismiss: "Descartar",
            clearAll: "Borrar todo",
            unavailable: "Esta notificación ya no admite esta acción.",
            hideSystemBanner: "Ocultar el aviso del sistema",
            hideSystemBannerHint: "Oculta el aviso original mientras el Dynamic Island lo muestra. Para ver las notificaciones de una app en la isla, mantén activados sus avisos en el escritorio de macOS.")
        case .ca: return NotchNotificationStrings(
            title: "Notificacions",
            description: "Les notificacions noves del sistema a la Dynamic Island.",
            privacy: "Mostra només els bàners nous visibles. Els missatges es mantenen a la memòria i s’esborren quan bloqueges aquest Mac o desactives aquesta opció.",
            empty: "Les notificacions noves apareixeran aquí",
            waiting: "S’està esperant el servei de notificacions del sistema",
            open: "Obre",
            dismiss: "Tanca",
            clearAll: "Esborra-ho tot",
            unavailable: "Aquesta notificació ja no admet aquesta acció.",
            hideSystemBanner: "Oculta el bàner del sistema",
            hideSystemBannerHint: "Oculta l’original mentre la Dynamic Island el mostra. Per veure-hi les notificacions d’una app, mantén activats al macOS els seus avisos a l’escriptori.")
        case .sk: return NotchNotificationStrings(
            title: "Hlásenia",
            description: "Nové systémové hlásenia v Dynamic Island.",
            privacy: "Zobrazuje iba nové viditeľné hlásenia. Správy zostávajú v pamäti a vymažú sa pri uzamknutí tohto Macu alebo pri vypnutí tejto funkcie.",
            empty: "Nové hlásenia sa zobrazia tu",
            waiting: "Čaká sa na systémovú službu hlásení",
            open: "Otvoriť",
            dismiss: "Zavrieť",
            clearAll: "Vymazať všetko",
            unavailable: "Toto hlásenie už túto akciu neumožňuje.",
            hideSystemBanner: "Skryť systémové hlásenie",
            hideSystemBannerHint: "Skryje pôvodné hlásenie, kým ho zobrazuje Dynamic Island. Pre apky, ktorých hlásenia chcete zrkadliť, nechajte v macOS zapnuté hlásenia na ploche.")
        case .cs: return NotchNotificationStrings(
            title: "Oznámení",
            description: "Nová systémová oznámení v Dynamic Island.",
            privacy: "Zobrazuje pouze nová viditelná oznámení. Zprávy zůstávají v paměti a smažou se při zamčení tohoto Macu nebo při vypnutí této funkce.",
            empty: "Nová oznámení se zobrazí zde",
            waiting: "Čeká se na systémovou službu oznámení",
            open: "Otevřít",
            dismiss: "Zavřít",
            clearAll: "Smazat vše",
            unavailable: "Toto oznámení už tuto akci neumožňuje.",
            hideSystemBanner: "Skrýt systémové oznámení",
            hideSystemBannerHint: "Skryje původní oznámení, dokud ho zobrazuje Dynamic Island. U aplikací, jejichž oznámení chcete zrcadlit, nechte v macOS zapnutá oznámení na ploše.")
        case .de: return NotchNotificationStrings(
            title: "Mitteilungen",
            description: "Neue Systemmitteilungen im Dynamic Island.",
            privacy: "Zeigt nur neue sichtbare Hinweise. Nachrichten bleiben im Arbeitsspeicher und werden beim Sperren oder Ausschalten gelöscht.",
            empty: "Neue Mitteilungen erscheinen hier",
            waiting: "Warten auf den Mitteilungsdienst des Systems",
            open: "Öffnen",
            dismiss: "Verwerfen",
            clearAll: "Alle löschen",
            unavailable: "Diese Mitteilung unterstützt diese Aktion nicht mehr.",
            hideSystemBanner: "Systemhinweis ausblenden",
            hideSystemBannerHint: "Blendet den ursprünglichen Hinweis aus, solange die Dynamic Island ihn zeigt. Lass in macOS die Hinweise auf dem Schreibtisch für Apps aktiviert, deren Mitteilungen du hier sehen möchtest.")
        case .fr: return NotchNotificationStrings(
            title: "Notifications",
            description: "Les nouvelles notifications système dans le Dynamic Island.",
            privacy: "Affiche uniquement les nouvelles alertes visibles. Les messages restent en mémoire et sont effacés au verrouillage ou à la désactivation.",
            empty: "Les nouvelles notifications apparaîtront ici",
            waiting: "En attente du service de notifications système",
            open: "Ouvrir",
            dismiss: "Ignorer",
            clearAll: "Tout effacer",
            unavailable: "Cette notification ne permet plus cette action.",
            hideSystemBanner: "Masquer la bannière système",
            hideSystemBannerHint: "Masque la bannière d’origine pendant que la Dynamic Island l’affiche. Pour y voir les notifications d’une app, laissez ses alertes sur le bureau activées dans macOS.")
        case .it: return NotchNotificationStrings(
            title: "Notifiche",
            description: "Nuove notifiche di sistema nel Dynamic Island.",
            privacy: "Mostra solo i nuovi avvisi visibili. I messaggi restano in memoria e vengono cancellati al blocco o alla disattivazione.",
            empty: "Le nuove notifiche appariranno qui",
            waiting: "In attesa del servizio notifiche di sistema",
            open: "Apri",
            dismiss: "Ignora",
            clearAll: "Cancella tutto",
            unavailable: "Questa notifica non consente più questa azione.",
            hideSystemBanner: "Nascondi l’avviso di sistema",
            hideSystemBannerHint: "Nasconde l’avviso originale mentre il Dynamic Island lo mostra. Per vedere le notifiche di un’app nell’isola, lascia attivi i suoi avvisi sulla scrivania di macOS.")
        case .ru: return NotchNotificationStrings(
            title: "Уведомления",
            description: "Новые системные уведомления в вырезе экрана.",
            privacy: "Только новые видимые уведомления. Сообщения хранятся в памяти и удаляются при блокировке Mac или отключении функции.",
            empty: "Здесь появятся новые уведомления",
            waiting: "Ожидание службы системных уведомлений",
            open: "Открыть",
            dismiss: "Убрать",
            clearAll: "Очистить все",
            unavailable: "Это уведомление больше не поддерживает данное действие.",
            hideSystemBanner: "Скрывать системное уведомление",
            hideSystemBannerHint: "Скрывает исходное уведомление, пока его показывает Dynamic Island. Чтобы видеть здесь уведомления приложения, оставьте включённым их показ на рабочем столе macOS.")
        case .tr: return NotchNotificationStrings(
            title: "Bildirimler",
            description: "Yeni sistem bildirimleri çentikte.",
            privacy: "Yalnızca yeni ve görünür bildirimleri gösterir. Mesajlar bellekte kalır ve Mac kilitlendiğinde veya özellik kapatıldığında silinir.",
            empty: "Yeni bildirimler burada görünecek",
            waiting: "Sistem bildirim hizmeti bekleniyor",
            open: "Aç",
            dismiss: "Kapat",
            clearAll: "Tümünü temizle",
            unavailable: "Bu bildirim artık bu işlemi desteklemiyor.",
            hideSystemBanner: "Sistem bildirimini gizle",
            hideSystemBannerHint: "Dynamic Island gösterirken asıl bildirimi gizler. Bir uygulamanın bildirimlerini adada görmek için macOS’te o uygulamanın masaüstü uyarılarını açık bırakın.")
        case .ja: return NotchNotificationStrings(
            title: "通知",
            description: "新しいシステム通知をDynamic Islandに表示します。",
            privacy: "新しく表示された通知のみを表示します。メッセージはメモリ内に保持され、Macのロック時や機能をオフにしたときに消去されます。",
            empty: "新しい通知がここに表示されます",
            waiting: "システムの通知サービスを待機中",
            open: "開く",
            dismiss: "閉じる",
            clearAll: "すべて消去",
            unavailable: "この通知では、この操作を実行できなくなりました。",
            hideSystemBanner: "システムの通知を隠す",
            hideSystemBannerHint: "Dynamic Islandに表示している間、元の通知を隠します。通知を表示したいアプリは、macOSの通知設定でデスクトップへの通知をオンにしてください。")
        case .ko: return NotchNotificationStrings(
            title: "알림",
            description: "새 시스템 알림을 Dynamic Island에서 확인하세요.",
            privacy: "새로 표시된 알림만 보여줍니다. 메시지는 메모리에 보관되며 Mac을 잠그거나 기능을 끄면 지워집니다.",
            empty: "새 알림이 여기에 표시됩니다",
            waiting: "시스템 알림 서비스를 기다리는 중",
            open: "열기",
            dismiss: "닫기",
            clearAll: "모두 지우기",
            unavailable: "이 알림에서는 더 이상 이 동작을 사용할 수 없습니다.",
            hideSystemBanner: "시스템 알림 숨기기",
            hideSystemBannerHint: "Dynamic Island에 표시되는 동안 원래 알림을 숨깁니다. 앱 알림을 Dynamic Island에서 보려면 macOS 알림 설정에서 해당 앱의 데스크탑 알림을 켜 두세요.")
        case .zhHans: return NotchNotificationStrings(
            title: "通知",
            description: "在Dynamic Island中查看新的系统通知。",
            privacy: "仅显示新出现的通知。消息只保存在内存中，锁定此 Mac 或关闭功能时会清除。",
            empty: "新通知将显示在这里",
            waiting: "正在等待系统通知服务",
            open: "打开",
            dismiss: "忽略",
            clearAll: "全部清除",
            unavailable: "此通知已无法执行此操作。",
            hideSystemBanner: "隐藏系统通知",
            hideSystemBannerHint: "在Dynamic Island中显示时隐藏原通知。要在岛上查看某个应用的通知，请在 macOS 的通知设置中为该应用开启桌面提醒。")
        case .zhTW: return NotchNotificationStrings(
            title: "通知",
            description: "在Dynamic Island中查看新的系統通知。",
            privacy: "只顯示新出現的通知。訊息僅保留在記憶體中，鎖定這部 Mac 或關閉功能時會清除。",
            empty: "新通知會顯示在這裡",
            waiting: "正在等待系統通知服務",
            open: "打開",
            dismiss: "關閉",
            clearAll: "全部清除",
            unavailable: "此通知已無法執行此操作。",
            hideSystemBanner: "隱藏系統通知",
            hideSystemBannerHint: "在Dynamic Island中顯示時隱藏原通知。若要在島上查看某個 App 的通知，請在 macOS 的通知設定中為該 App 開啟桌面提示。")
        case .zhHK: return NotchNotificationStrings(
            title: "通知",
            description: "在Dynamic Island中查看新的系統通知。",
            privacy: "只顯示新出現的通知。訊息只保留在記憶體中，鎖定此 Mac 或關閉功能時會清除。",
            empty: "新通知會顯示在這裏",
            waiting: "正在等候系統通知服務",
            open: "開啟",
            dismiss: "關閉",
            clearAll: "全部清除",
            unavailable: "此通知已無法執行此操作。",
            hideSystemBanner: "隱藏系統通知",
            hideSystemBannerHint: "在Dynamic Island顯示時隱藏原通知。如要在島上查看某個 App 的通知，請在 macOS 的通知設定中為該 App 開啟桌面提示。")
        case .uk: return NotchNotificationStrings(
            title: "Сповіщення",
            description: "Нові системні сповіщення у Dynamic Island.",
            privacy: "Показує лише нові видимі банери. Повідомлення залишаються в пам’яті та очищаються, коли ви блокуєте цей Mac або вимикаєте цю функцію.",
            empty: "Нові сповіщення з’являться тут",
            waiting: "Очікування на службу системних сповіщень",
            open: "Відкрити",
            dismiss: "Відхилити",
            clearAll: "Очистити все",
            unavailable: "Це сповіщення більше не підтримує цю дію.",
            hideSystemBanner: "Приховувати системний банер",
            hideSystemBannerHint: "Приховує оригінальний банер, поки його показує Dynamic Island. Щоб бачити тут сповіщення програми, залиште для неї ввімкненими сповіщення на робочому столі macOS.")
        case .ar: return NotchNotificationStrings(
            title: "الإشعارات",
            description: "الإشعارات الجديدة من النظام في الجزيرة الديناميكية.",
            privacy: "تُعرض الرايات الظاهرة الجديدة فقط. وتبقى الرسائل في الذاكرة وتُمسح عند قفل هذا الـ Mac أو إيقاف هذه الميزة.",
            empty: "ستظهر الإشعارات الجديدة هنا",
            waiting: "في انتظار خدمة إشعارات النظام",
            open: "فتح",
            dismiss: "تجاهل",
            clearAll: "مسح الكل",
            unavailable: "لم يعد هذا الإشعار يقبل هذا الإجراء.",
            hideSystemBanner: "إخفاء راية النظام",
            hideSystemBannerHint: "يُخفي الراية الأصلية بينما تعرضها الجزيرة الديناميكية. ولعرض إشعارات تطبيق ما هنا، أبقِ تنبيهاته على سطح المكتب مفعّلة في macOS.")
        case .fa: return NotchNotificationStrings(
            title: "اعلان‌ها",
            description: "اعلان‌های جدید سیستم در Dynamic Island.",
            privacy: "فقط بنرهای تازهٔ قابل‌مشاهده را نشان می‌دهد. پیام‌ها در حافظه می‌مانند و با قفل شدن این مک یا خاموش کردن این گزینه پاک می‌شوند.",
            empty: "اعلان‌های جدید اینجا ظاهر می‌شوند",
            waiting: "در انتظار سرویس اعلان سیستم",
            open: "باز کردن",
            dismiss: "رد کردن",
            clearAll: "پاک کردن همه",
            unavailable: "این اعلان دیگر نمی‌تواند این کنش را بپذیرد.",
            hideSystemBanner: "پنهان کردن بنر سیستم",
            hideSystemBannerHint: "تا وقتی Dynamic Island آن را نشان می‌دهد، نسخهٔ اصلی را پنهان می‌کند. برای انعکاس اعلان‌های یک برنامه، هشدارهای میز کار آن را در macOS روشن نگه دارید.")
        }
    }
}
