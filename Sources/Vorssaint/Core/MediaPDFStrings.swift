// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MediaPDFStrings {
    let toolTitle: String
    let filesSelectedFormat: String
    let quality: String
    let best: String
    let high: String
    let balanced: String
    let small: String
    let compress: String
    let signatureWarning: String
    let engineMissing: String
    let encrypted: String
    let invalid: String
    let pageMismatch: String
    let expected: String
    let estimating: String

    static func localized(_ language: AppLanguage) -> MediaPDFStrings {
        switch language {
        case .enUS:
            return .init(toolTitle: "Compress PDF", filesSelectedFormat: "%d PDFs selected",
                         quality: "Quality", best: "Best", high: "High", balanced: "Balanced", small: "Small",
                         compress: "Compress", signatureWarning: "Compression invalidates digital signatures.",
                         engineMissing: "Ghostscript is required. Install it with Homebrew: brew install ghostscript",
                         encrypted: "This PDF is encrypted or password protected.", invalid: "This PDF could not be read.",
                         pageMismatch: "The compressed PDF did not preserve every page.",
                         expected: "Estimated result", estimating: "Estimating at this quality…")
        case .ko:
            return .init(toolTitle: "PDF 압축", filesSelectedFormat: "PDF %d개 선택됨",
                         quality: "품질", best: "최고", high: "높음", balanced: "균형", small: "최소 용량",
                         compress: "압축", signatureWarning: "압축하면 디지털 서명이 무효화됩니다.",
                         engineMissing: "Ghostscript가 필요합니다. Homebrew에서 설치하세요: brew install ghostscript",
                         encrypted: "암호화되었거나 암호로 보호된 PDF입니다.", invalid: "PDF를 읽을 수 없습니다.",
                         pageMismatch: "압축본에 원본의 모든 페이지가 보존되지 않았습니다.",
                         expected: "예상 결과", estimating: "선택한 품질로 계산 중…")
        case .ptBR:
            return .init(toolTitle: "Comprimir PDF", filesSelectedFormat: "%d PDFs selecionados", quality: "Qualidade",
                         best: "Máxima", high: "Alta", balanced: "Equilibrada", small: "Menor",
                         compress: "Comprimir", signatureWarning: "A compressão invalida assinaturas digitais.",
                         engineMissing: "O Ghostscript é necessário. Instale com: brew install ghostscript",
                         encrypted: "Este PDF está criptografado ou protegido por senha.", invalid: "Não foi possível ler este PDF.",
                         pageMismatch: "O PDF comprimido não preservou todas as páginas.", expected: "Resultado estimado", estimating: "Estimando nesta qualidade…")
        case .tr:
            return .init(toolTitle: "PDF Sıkıştır", filesSelectedFormat: "%d PDF seçildi", quality: "Kalite",
                         best: "En iyi", high: "Yüksek", balanced: "Dengeli", small: "Küçük",
                         compress: "Sıkıştır", signatureWarning: "Sıkıştırma dijital imzaları geçersiz kılar.",
                         engineMissing: "Ghostscript gerekli. Şununla kurun: brew install ghostscript",
                         encrypted: "Bu PDF şifrelenmiş veya parola korumalı.", invalid: "Bu PDF okunamadı.",
                         pageMismatch: "Sıkıştırılmış PDF tüm sayfaları korumadı.", expected: "Tahmini sonuç", estimating: "Bu kalitede hesaplanıyor…")
        case .ru:
            return .init(toolTitle: "Сжать PDF", filesSelectedFormat: "Выбрано PDF: %d", quality: "Качество",
                         best: "Лучшее", high: "Высокое", balanced: "Баланс", small: "Малый",
                         compress: "Сжать", signatureWarning: "Сжатие аннулирует цифровые подписи.",
                         engineMissing: "Требуется Ghostscript. Установите: brew install ghostscript",
                         encrypted: "PDF зашифрован или защищён паролем.", invalid: "Не удалось прочитать PDF.",
                         pageMismatch: "В сжатом PDF сохранены не все страницы.", expected: "Ожидаемый результат", estimating: "Оценка для этого качества…")
        case .uk:
            return .init(toolTitle: "Стиснути PDF", filesSelectedFormat: "Вибрано PDF: %d", quality: "Якість",
                         best: "Найкраща", high: "Висока", balanced: "Баланс", small: "Мала",
                         compress: "Стиснути", signatureWarning: "Стиснення анулює цифрові підписи.",
                         engineMissing: "Потрібен Ghostscript. Встановіть: brew install ghostscript",
                         encrypted: "PDF зашифровано або захищено паролем.", invalid: "Не вдалося прочитати PDF.",
                         pageMismatch: "У стиснутому PDF збереглися не всі сторінки.", expected: "Очікуваний результат", estimating: "Оцінка для цієї якості…")
        case .sk:
            return .init(toolTitle: "Komprimovať PDF", filesSelectedFormat: "Vybrané PDF: %d", quality: "Kvalita",
                         best: "Najlepšia", high: "Vysoká", balanced: "Vyvážená", small: "Malá",
                         compress: "Komprimovať", signatureWarning: "Kompresia zneplatní digitálne podpisy.",
                         engineMissing: "Vyžaduje sa Ghostscript. Nainštalujte ho: brew install ghostscript",
                         encrypted: "Toto PDF je šifrované alebo chránené heslom.", invalid: "Toto PDF sa nepodarilo prečítať.",
                         pageMismatch: "Komprimované PDF nezachovalo všetky strany.", expected: "Odhadovaný výsledok", estimating: "Odhad pri tejto kvalite…")
        case .es:
            return .init(toolTitle: "Comprimir PDF", filesSelectedFormat: "%d PDF seleccionados", quality: "Calidad",
                         best: "Máxima", high: "Alta", balanced: "Equilibrada", small: "Pequeño",
                         compress: "Comprimir", signatureWarning: "La compresión invalida las firmas digitales.",
                         engineMissing: "Se necesita Ghostscript. Instálalo con: brew install ghostscript",
                         encrypted: "Este PDF está cifrado o protegido con contraseña.", invalid: "No se pudo leer este PDF.",
                         pageMismatch: "El PDF comprimido no conservó todas las páginas.", expected: "Resultado estimado", estimating: "Estimando con esta calidad…")
        case .de:
            return .init(toolTitle: "PDF komprimieren", filesSelectedFormat: "%d PDFs ausgewählt", quality: "Qualität",
                         best: "Beste", high: "Hoch", balanced: "Ausgewogen", small: "Klein",
                         compress: "Komprimieren", signatureWarning: "Die Komprimierung macht digitale Signaturen ungültig.",
                         engineMissing: "Ghostscript wird benötigt. Installation: brew install ghostscript",
                         encrypted: "Diese PDF ist verschlüsselt oder passwortgeschützt.", invalid: "Diese PDF konnte nicht gelesen werden.",
                         pageMismatch: "Die komprimierte PDF enthält nicht alle Seiten.", expected: "Geschätztes Ergebnis", estimating: "Wird mit dieser Qualität geschätzt…")
        case .fr:
            return .init(toolTitle: "Compresser le PDF", filesSelectedFormat: "%d PDF sélectionnés", quality: "Qualité",
                         best: "Maximale", high: "Élevée", balanced: "Équilibrée", small: "Petit",
                         compress: "Compresser", signatureWarning: "La compression invalide les signatures numériques.",
                         engineMissing: "Ghostscript est requis. Installez-le avec : brew install ghostscript",
                         encrypted: "Ce PDF est chiffré ou protégé par mot de passe.", invalid: "Impossible de lire ce PDF.",
                         pageMismatch: "Le PDF compressé n’a pas conservé toutes les pages.", expected: "Résultat estimé", estimating: "Estimation à cette qualité…")
        case .it:
            return .init(toolTitle: "Comprimi PDF", filesSelectedFormat: "%d PDF selezionati", quality: "Qualità",
                         best: "Massima", high: "Alta", balanced: "Bilanciata", small: "Piccolo",
                         compress: "Comprimi", signatureWarning: "La compressione invalida le firme digitali.",
                         engineMissing: "È richiesto Ghostscript. Installalo con: brew install ghostscript",
                         encrypted: "Questo PDF è cifrato o protetto da password.", invalid: "Impossibile leggere questo PDF.",
                         pageMismatch: "Il PDF compresso non ha conservato tutte le pagine.", expected: "Risultato stimato", estimating: "Stima con questa qualità…")
        case .ja:
            return .init(toolTitle: "PDFを圧縮", filesSelectedFormat: "%d個のPDFを選択", quality: "品質",
                         best: "最高", high: "高", balanced: "バランス", small: "最小",
                         compress: "圧縮", signatureWarning: "圧縮するとデジタル署名は無効になります。",
                         engineMissing: "Ghostscriptが必要です。インストール: brew install ghostscript",
                         encrypted: "このPDFは暗号化またはパスワード保護されています。", invalid: "このPDFを読み込めませんでした。",
                         pageMismatch: "圧縮後のPDFにすべてのページが保持されませんでした。", expected: "推定結果", estimating: "この品質で計算中…")
        case .zhHans:
            return .init(toolTitle: "压缩 PDF", filesSelectedFormat: "已选择 %d 个 PDF", quality: "质量",
                         best: "最佳", high: "高", balanced: "均衡", small: "最小",
                         compress: "压缩", signatureWarning: "压缩会使数字签名失效。",
                         engineMissing: "需要 Ghostscript。请安装：brew install ghostscript",
                         encrypted: "此 PDF 已加密或受密码保护。", invalid: "无法读取此 PDF。",
                         pageMismatch: "压缩后的 PDF 未保留全部页面。", expected: "预计结果", estimating: "正在按此质量估算…")
        case .zhTW:
            return .init(toolTitle: "壓縮 PDF", filesSelectedFormat: "已選取 %d 個 PDF", quality: "品質",
                         best: "最佳", high: "高", balanced: "均衡", small: "最小",
                         compress: "壓縮", signatureWarning: "壓縮會使數位簽章失效。",
                         engineMissing: "需要 Ghostscript。請安裝：brew install ghostscript",
                         encrypted: "此 PDF 已加密或受密碼保護。", invalid: "無法讀取此 PDF。",
                         pageMismatch: "壓縮後的 PDF 未保留全部頁面。", expected: "預估結果", estimating: "正在以此品質估算…")
        case .zhHK:
            return .init(toolTitle: "壓縮 PDF", filesSelectedFormat: "已選取 %d 個 PDF", quality: "品質",
                         best: "最佳", high: "高", balanced: "均衡", small: "最小",
                         compress: "壓縮", signatureWarning: "壓縮會令數碼簽署失效。",
                         engineMissing: "需要 Ghostscript。請安裝：brew install ghostscript",
                         encrypted: "此 PDF 已加密或受密碼保護。", invalid: "無法讀取此 PDF。",
                         pageMismatch: "壓縮後的 PDF 未保留全部頁面。", expected: "預計結果", estimating: "正在以此品質估算…")
        }
    }
}
