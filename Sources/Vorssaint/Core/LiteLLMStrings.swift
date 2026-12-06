// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

struct LiteLLMStrings {
    let name: String
    let key: String
    let connect: String
    let disconnect: String
    let failure: String
    let spent: String
    let reset: String

    static func forLanguage(_ language: AppLanguage) -> Self {
        switch language {
        case .enUS:
            return Self(name: "Display name (optional)", key: "Virtual key",
                        connect: "Test and connect", disconnect: "Disconnect gateway",
                        failure: "Budget unavailable", spent: "Spent", reset: "Resets")
        case .fr:
            return Self(name: "Nom affiché (facultatif)", key: "Clé virtuelle",
                        connect: "Tester et connecter", disconnect: "Déconnecter la passerelle",
                        failure: "Budget indisponible", spent: "Dépensé", reset: "Renouvellement")
        case .de:
            return Self(name: "Anzeigename (optional)", key: "Virtueller Schlüssel",
                        connect: "Testen und verbinden", disconnect: "Gateway trennen",
                        failure: "Budget nicht verfügbar", spent: "Ausgegeben", reset: "Zurücksetzung")
        case .es:
            return Self(name: "Nombre visible (opcional)", key: "Clave virtual",
                        connect: "Probar y conectar", disconnect: "Desconectar la pasarela",
                        failure: "Presupuesto no disponible", spent: "Gastado", reset: "Se restablece")
        case .it:
            return Self(name: "Nome visualizzato (facoltativo)", key: "Chiave virtuale",
                        connect: "Verifica e connetti", disconnect: "Disconnetti il gateway",
                        failure: "Budget non disponibile", spent: "Spesa", reset: "Ripristino")
        case .ptBR:
            return Self(name: "Nome de exibição (opcional)", key: "Chave virtual",
                        connect: "Testar e conectar", disconnect: "Desconectar gateway",
                        failure: "Orçamento indisponível", spent: "Gasto", reset: "Renovação")
        case .uk:
            return Self(name: "Назва (необов’язково)", key: "Віртуальний ключ",
                        connect: "Перевірити й підключити", disconnect: "Відключити шлюз",
                        failure: "Бюджет недоступний", spent: "Витрачено", reset: "Скидання")
        case .ru:
            return Self(name: "Название (необязательно)", key: "Виртуальный ключ",
                        connect: "Проверить и подключить", disconnect: "Отключить шлюз",
                        failure: "Бюджет недоступен", spent: "Потрачено", reset: "Сброс")
        case .tr:
            return Self(name: "Görünen ad (isteğe bağlı)", key: "Sanal anahtar",
                        connect: "Test et ve bağlan", disconnect: "Ağ geçidi bağlantısını kes",
                        failure: "Bütçe kullanılamıyor", spent: "Harcanan", reset: "Sıfırlanma")
        case .sk:
            return Self(name: "Zobrazovaný názov (voliteľné)", key: "Virtuálny kľúč",
                        connect: "Otestovať a pripojiť", disconnect: "Odpojiť bránu",
                        failure: "Rozpočet nie je dostupný", spent: "Minuté", reset: "Obnovenie")
        case .ja:
            return Self(name: "表示名（任意）", key: "仮想キー",
                        connect: "テストして接続", disconnect: "ゲートウェイを切断",
                        failure: "予算を取得できません", spent: "使用額", reset: "リセット")
        case .ko:
            return Self(name: "표시 이름(선택 사항)", key: "가상 키",
                        connect: "테스트 후 연결", disconnect: "게이트웨이 연결 해제",
                        failure: "예산을 가져올 수 없음", spent: "사용 금액", reset: "초기화")
        case .zhHans:
            return Self(name: "显示名称（可选）", key: "虚拟密钥",
                        connect: "测试并连接", disconnect: "断开网关连接",
                        failure: "预算不可用", spent: "已花费", reset: "重置时间")
        case .zhTW:
            return Self(name: "顯示名稱（選填）", key: "虛擬金鑰",
                        connect: "測試並連線", disconnect: "中斷閘道連線",
                        failure: "無法取得預算", spent: "已花費", reset: "重設時間")
        case .zhHK:
            return Self(name: "顯示名稱（選填）", key: "虛擬密鑰",
                        connect: "測試並連接", disconnect: "中斷閘道連接",
                        failure: "無法取得預算", spent: "已花費", reset: "重設時間")
        }
    }
}
