// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// US dollars per million tokens, from each provider's published API list.
struct AgentPrice: Equatable {
    let input: Double
    let output: Double
    let cacheRead: Double
    /// Short-lived cache writes. Providers that do not bill writes separately
    /// charge the input price.
    let cacheWrite: Double
    /// Long-lived cache writes.
    let cacheWriteLong: Double
    /// Premium for the fast tier, on every token category, where it is sold.
    var fastMultiplier: Double? = 1
    var ultrafast: AgentUltrafastPrice?
    /// A premium on the whole request once the prompt passes a threshold,
    /// for the models that charge one.
    var longContext: AgentLongContext?
}

/// Multipliers on Standard rates, chosen using the time of the response.
struct AgentUltrafastPrice: Equatable {
    let promotionalMultiplier: Double
    let listMultiplier: Double
    let listStartsAt: Date
}

enum AgentServiceTier: UInt8 {
    case standard = 0, fast, ultrafast, unknown
}

/// Past `above` prompt tokens, input and cache rates are multiplied by
/// `input` and output by `output`, on top of any fast tier.
struct AgentLongContext: Equatable {
    let above: Int
    let input: Double
    let output: Double
}

/// What one response bills, beyond its model.
struct AgentBillable: Equatable {
    var tokens = AgentTokens()
    /// Session totals do not reveal individual prompt sizes. Price these at
    /// base rates instead of inferring a long-context request from their sum.
    var isAggregate = false
    /// The part of `tokens.cacheWrite` kept for an hour.
    var longCacheWrite = 0
    var serviceTier: AgentServiceTier = .standard
    /// Log readers may have substituted a file time for a missing event timestamp.
    var hasEventTimestamp = true
    /// Another copy of this response can supply a tier that its log omitted.
    var assumesStandardTier = false
    /// Inference pinned to the United States.
    var domestic = false
    var webSearches = 0
}

/// Every price the island knows, kept out of the code: a copy ships with the
/// app, and a newer one published with the project replaces it, so a model
/// launched after a release gets its API value without an update. Fields a
/// later list adds are ignored; a list that breaks these rules is refused as a
/// whole, and the last good one stays.
struct AgentPriceList: Equatable {
    struct Model: Equatable {
        let id: String
        let price: AgentPrice
    }

    struct Plan: Equatable {
        /// Found inside the plan the agents record, like "max_20x".
        let match: String
        let name: String
        let monthly: Double?
    }

    /// Only a list written for this reader is used; a later, incompatible
    /// one waits for an app that understands it.
    static let schema = 1
    static let maximumSize = 256 << 10
    private static let maximumModels = 500

    /// The day the list was last reviewed; the newer of two lists wins.
    let updated: Date
    let claude: [Model]
    var codex: [Model]
    let claudePlans: [Plan]
    let codexPlans: [Plan]
    let webSearch: Double
    let usOnlyMultiplier: Double
    let gemini: [Model]
    /// These trailing Codex entries carry explicit tier availability. Older lists omit the section.
    var tieredModelCount: Int?

    init(updated: Date, claude: [Model], codex: [Model], claudePlans: [Plan], codexPlans: [Plan],
         webSearch: Double, usOnlyMultiplier: Double, gemini: [Model] = [], tieredModelCount: Int? = nil) {
        self.updated = updated
        self.claude = claude
        self.codex = codex
        self.claudePlans = claudePlans
        self.codexPlans = codexPlans
        self.webSearch = webSearch
        self.usOnlyMultiplier = usOnlyMultiplier
        self.gemini = gemini
        self.tieredModelCount = tieredModelCount
    }

    static let empty = AgentPriceList(updated: .distantPast, claude: [], codex: [], claudePlans: [], codexPlans: [],
                                      webSearch: 0, usOnlyMultiplier: 1, gemini: [])

    static func decode(_ data: Data) -> AgentPriceList? {
        guard data.count <= maximumSize,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              number(json["schema"], in: 1...1_000) == Double(schema),
              let updated = (json["updated"] as? String).flatMap(day),
              let claude = json["claude"] as? [String: Any], let codex = json["codex"] as? [String: Any],
              let claudeModels = models(claude["models"], prefix: "claude-"),
              let regular = codex["models"] as? [[String: Any]], !regular.isEmpty,
              let claudePlans = plans(claude["plans"]), let codexPlans = plans(codex["plans"]),
              let webSearch = number(claude["webSearch"], in: 0...1),
              let usOnly = number(claude["usOnlyMultiplier"], in: 1...3) else { return nil }
        let geminiModels: [Model]
        if json["gemini"] == nil {
            geminiModels = []
        } else {
            guard let gemini = json["gemini"] as? [String: Any],
                  let decoded = models(gemini["models"], prefix: "gemini-") else { return nil }
            geminiModels = decoded
        }
        let tiered = codex["tieredModels"] as? [[String: Any]]
        guard codex["tieredModels"] == nil || tiered != nil,
              let codexModels = models(regular, prefix: nil, tiered: tiered ?? []) else { return nil }
        return AgentPriceList(updated: updated, claude: claudeModels, codex: codexModels,
                              claudePlans: claudePlans, codexPlans: codexPlans, webSearch: webSearch,
                              usOnlyMultiplier: usOnly, gemini: geminiModels, tieredModelCount: tiered?.count)
    }

    /// The newer of the list inside the app and the last one downloaded. On
    /// the same day the download wins, since it may carry a correction.
    static func newer(_ shipped: AgentPriceList?, _ downloaded: AgentPriceList?) -> AgentPriceList? {
        guard var downloaded else { return shipped }
        guard let shipped else { return downloaded }
        guard downloaded.updated >= shipped.updated else { return shipped }
        // A legacy cache can carry corrections from the same day but lack the
        // new section. An explicitly empty section withdraws the tiered models.
        if downloaded.tieredModelCount == nil, let count = shipped.tieredModelCount {
            let tiered = shipped.codex.suffix(count)
            let ids = Set(tiered.map(\.id))
            let regular = downloaded.codex.filter { !ids.contains($0.id) }
            guard regular.count + count <= maximumModels else { return downloaded }
            downloaded.codex = regular + tiered
            downloaded.tieredModelCount = count
        }
        // A list without Gemini keeps the shipped Gemini prices.
        if downloaded.gemini.isEmpty && !shipped.gemini.isEmpty {
            return AgentPriceList(updated: downloaded.updated, claude: downloaded.claude, codex: downloaded.codex,
                                  claudePlans: downloaded.claudePlans, codexPlans: downloaded.codexPlans,
                                  webSearch: downloaded.webSearch, usOnlyMultiplier: downloaded.usOnlyMultiplier,
                                  gemini: shipped.gemini, tieredModelCount: downloaded.tieredModelCount)
        }
        return downloaded
    }

    private static func models(_ value: Any?, prefix: String?, tiered: [[String: Any]] = []) -> [Model]? {
        guard let regular = value as? [[String: Any]], (1...maximumModels).contains(regular.count + tiered.count) else { return nil }
        var result: [Model] = []
        var seen = Set<String>()
        for (index, entry) in (regular + tiered).enumerated() {
            guard let id = entry["id"] as? String, identifier(id, length: 64), seen.insert(id).inserted,
                  prefix.map(id.hasPrefix) ?? (!id.hasPrefix("claude-") && !id.hasPrefix("gemini-")),
                  let input = number(entry["input"], in: 0...1_000),
                  let output = number(entry["output"], in: 0...1_000),
                  let cacheRead = number(entry["cacheRead"], in: 0...1_000) else { return nil }
            // Fields left out fall back to plain input pricing, the way
            // providers without separate cache writes bill them.
            let cacheWrite = entry["cacheWrite"] == nil ? input : number(entry["cacheWrite"], in: 0...1_000)
            let cacheWriteLong = entry["cacheWriteLong"] == nil ? cacheWrite : number(entry["cacheWriteLong"], in: 0...1_000)
            guard let cacheWrite, let cacheWriteLong else { return nil }
            // Older model entries use Standard as their fallback for Fast.
            // Tier-aware entries only offer the tiers with a published rate.
            var fast: Double? = index < regular.count ? 1 : nil
            if let value = entry["fastMultiplier"] {
                guard let rate = number(value, in: 1...10) else { return nil }
                fast = rate
            }
            var ultrafast: AgentUltrafastPrice?
            if let value = entry["ultrafast"] {
                let timestamp = ISO8601DateFormatter()
                guard index >= regular.count, let schedule = value as? [String: Any],
                      let promo = number(schedule["promotionalMultiplier"], in: 1...10),
                      let list = number(schedule["listMultiplier"], in: 1...10),
                      let start = schedule["listStartsAt"] as? String,
                      let date = timestamp.date(from: start), timestamp.string(from: date) == start else { return nil }
                ultrafast = AgentUltrafastPrice(promotionalMultiplier: promo, listMultiplier: list, listStartsAt: date)
            }
            var long: AgentLongContext?
            if let value = entry["longContext"] {
                guard let object = value as? [String: Any],
                      let above = number(object["above"], in: 1_000...10_000_000),
                      let longInput = number(object["inputMultiplier"], in: 1...10),
                      let longOutput = number(object["outputMultiplier"], in: 1...10) else { return nil }
                long = AgentLongContext(above: Int(above), input: longInput, output: longOutput)
            }
            result.append(Model(id: id, price: AgentPrice(input: input, output: output, cacheRead: cacheRead,
                                                          cacheWrite: cacheWrite, cacheWriteLong: cacheWriteLong,
                                                          fastMultiplier: fast, ultrafast: ultrafast,
                                                          longContext: long)))
        }
        return result
    }

    private static func plans(_ value: Any?) -> [Plan]? {
        guard let entries = value as? [[String: Any]], entries.count <= 50 else { return nil }
        var result: [Plan] = []
        for entry in entries {
            guard let match = entry["match"] as? String, identifier(match, length: 40),
                  let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  (1...24).contains(name.count) else { return nil }
            let monthly = entry["monthly"] == nil ? nil : number(entry["monthly"], in: 0...100_000)
            guard entry["monthly"] == nil || monthly != nil else { return nil }
            result.append(Plan(match: match, name: name, monthly: monthly))
        }
        return result
    }

    /// Lowercase letters, digits, dots, dashes and underscores: the shape of
    /// every model and plan the agents record.
    private static func identifier(_ text: String, length: Int) -> Bool {
        (1...length).contains(text.count) && text.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" || $0 == "_"
        }
    }

    /// A finite number inside `range`; a JSON true or false is not one.
    private static func number(_ value: Any?, in range: ClosedRange<Double>) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite && range.contains(double) ? double : nil
    }

    /// "2026-09-22", read as that day in UTC.
    private static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (2024...2100).contains(parts[0]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }
}

/// Costs are what the same traffic would bill through the API. A plan pays a
/// flat price instead, so the island presents them as API value.
enum AgentPricing {
    private static let lock = NSLock()
    private static var installed = AgentPriceList.empty

    /// The list prices come from, safe to read from any thread.
    static var list: AgentPriceList { lock.withLock { installed } }

    /// Makes `list` the one prices come from; false when nothing changes.
    @discardableResult
    static func install(_ list: AgentPriceList) -> Bool {
        lock.withLock {
            guard installed != list else { return false }
            installed = list
            return true
        }
    }

    /// Provider prefixes, snapshot dates and context tags vary by where the
    /// model runs; the family name in the middle does not.
    static func normalized(_ model: String) -> String {
        var id = model.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while id.hasSuffix(")"), let open = id.range(of: " (", options: .backwards) {
            id = String(id[..<open.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if id.hasPrefix("gemini ") { id = id.replacingOccurrences(of: " ", with: "-") }
        if id.hasPrefix("claude ") { id = id.replacingOccurrences(of: " ", with: "-") }
        if let range = id.range(of: "claude-") { id = String(id[range.lowerBound...]) }
        // Copilot names Claude point releases with a dot where Anthropic's
        // own logs and the public price list use a dash.
        if id.hasPrefix("claude-") { id = id.replacingOccurrences(of: ".", with: "-") }
        if let range = id.range(of: "gemini-") { id = String(id[range.lowerBound...]) }
        if let slash = id.lastIndex(of: "/") { id = String(id[id.index(after: slash)...]) }
        for marker in ["@", "["] {
            if let index = id.firstIndex(of: Character(marker)) { id = String(id[..<index]) }
        }
        return id
    }

    /// Words that make a variant a model of its own, with its own price.
    static let siblings = ["mini", "nano", "pro", "lite", "research", "search", "audio", "realtime",
                           "transcribe", "tts", "cyber", "image", "live", "preview", "law"]

    /// The longest matching family wins, so a point release the list names
    /// never inherits the price of the version it extends.
    static func price(for model: String, in list: AgentPriceList = AgentPricing.list) -> AgentPrice? {
        let id = normalized(model)
        let table = id.hasPrefix("claude-") ? list.claude : (id.hasPrefix("gemini-") ? list.gemini : list.codex)
        guard let match = table.filter({ matches(id, family: $0.id) })
            .max(by: { $0.id.count < $1.id.count }) else { return nil }
        // A smaller, larger or specialized sibling the list does not name is
        // priced very differently from its family; better no figure than a
        // wrong one.
        let rest = id.dropFirst(match.id.count)
        if siblings.contains(where: { rest.contains($0) }) { return nil }
        return match.price
    }

    /// A family matches at a word boundary: "gpt-5" is not "gpt-5.1", and a
    /// number after it names another version, so "claude-opus-5" is not a
    /// later "claude-opus-5-6". A snapshot date after it is the same model.
    private static func matches(_ id: String, family: String) -> Bool {
        guard id.hasPrefix(family) else { return false }
        let rest = id.dropFirst(family.count)
        guard let next = rest.first else { return true }
        guard next == "-" || next == "_" || next == ":" else { return false }
        let number = rest.dropFirst().prefix { $0.isNumber }
        return number.isEmpty || number.count >= 4
    }

    static func cost(_ billable: AgentBillable, model: String, at date: Date? = nil) -> (cost: Double?, savings: Double) {
        // Activity-only records establish a date, not unpriced token usage.
        if billable.isAggregate && billable.tokens.total == 0 { return (0, 0) }
        let list = self.list
        guard let price = price(for: model, in: list) else { return (nil, 0) }
        let tokens = billable.tokens
        let long = min(max(0, billable.longCacheWrite), tokens.cacheWrite)
        var multiplier: Double
        switch billable.serviceTier {
        case .standard: multiplier = 1
        case .fast:
            guard let fast = price.fastMultiplier else { return (nil, 0) }
            multiplier = fast
        case .ultrafast:
            guard billable.hasEventTimestamp, let date, let ultrafast = price.ultrafast else { return (nil, 0) }
            multiplier = date < ultrafast.listStartsAt ? ultrafast.promotionalMultiplier : ultrafast.listMultiplier
        case .unknown: return (nil, 0)
        }
        if billable.domestic { multiplier *= list.usOnlyMultiplier }
        var inputRate = multiplier
        var outputRate = multiplier
        if !billable.isAggregate, let long = price.longContext, tokens.prompt > long.above {
            inputRate *= long.input
            outputRate *= long.output
        }
        let cost = (Double(tokens.input) * price.input * inputRate
                    + Double(tokens.cacheWrite - long) * price.cacheWrite * inputRate
                    + Double(long) * price.cacheWriteLong * inputRate
                    + Double(tokens.cacheRead) * price.cacheRead * inputRate
                    + Double(tokens.output) * price.output * outputRate) / 1_000_000
            + Double(max(0, billable.webSearches)) * list.webSearch
        let savings = Double(tokens.cacheRead) * max(0, price.input - price.cacheRead) * inputRate / 1_000_000
        return (cost, savings)
    }

    /// Readable model names: "claude-opus-5-5" reads "Opus 5.5" and
    /// "gpt-6-astra" reads "GPT-6 Astra" and "gemini-4-argon-b" reads
    /// "Gemini 4 Argon B". Built from the name itself, so a model no list
    /// knows yet still reads well.
    static func displayName(_ model: String) -> String {
        let id = normalized(model)
        guard !id.isEmpty else { return "" }
        if id.hasPrefix("claude-") {
            // A router's tag after a colon, like ":thinking", is a mode of the same model.
            let family = id.split(separator: ":", maxSplits: 1).first.map(String.init) ?? id
            var parts = family.dropFirst(7).split(separator: "-").map(String.init)
            // Snapshot dates and version suffixes add nothing to a name.
            parts.removeAll { $0.count >= 6 && $0.allSatisfy(\.isNumber) }
            parts.removeAll { $0.hasPrefix("v") && $0.dropFirst().first?.isNumber == true }
            parts.removeAll { $0 == "latest" }
            let words = parts.filter { !$0.allSatisfy({ $0.isNumber || $0 == "." }) }
            let versions = parts.filter { $0.allSatisfy({ $0.isNumber || $0 == "." }) }
            let version = versions.joined(separator: ".")
            let name = [words.first?.capitalized ?? "", version] + words.dropFirst().map(\.capitalized)
            return name.filter { !$0.isEmpty }.joined(separator: " ")
        }
        if id.hasPrefix("gemini-") {
            let family = id.split(separator: ":", maxSplits: 1).first.map(String.init) ?? id
            var parts = family.dropFirst(7).split(separator: "-").map(String.init)
            if let preview = parts.firstIndex(of: "preview") {
                if preview + 2 < parts.count,
                   parts[preview + 1].allSatisfy(\.isNumber), (1...4).contains(parts[preview + 1].count),
                   parts[preview + 2].allSatisfy(\.isNumber), (1...4).contains(parts[preview + 2].count) {
                    parts.removeSubrange(preview...preview + 2)
                } else if preview + 1 < parts.count,
                          parts[preview + 1].allSatisfy(\.isNumber), parts[preview + 1].count >= 4 {
                    parts.removeSubrange(preview...preview + 1)
                } else {
                    parts.remove(at: preview)
                }
            }
            parts.removeAll { $0 == "preview" || $0 == "latest" || $0 == "exp" }
            parts.removeAll { $0.count >= 4 && $0.allSatisfy(\.isNumber) }
            if parts.count >= 3, let year = Int(parts[parts.count - 3]), (2000...2100).contains(year),
               parts.suffix(2).allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isNumber) }) {
                parts.removeLast(3)
            }
            guard !parts.isEmpty else { return "Gemini" }
            var formatted: [String] = []
            var index = 0
            while index < parts.count {
                let part = parts[index]
                if part == "flash", index + 1 < parts.count, parts[index + 1] == "lite" {
                    formatted.append("Flash-Lite")
                    index += 2
                } else if part.allSatisfy({ $0.isNumber || $0 == "." }) {
                    formatted.append(part)
                    index += 1
                } else {
                    formatted.append(part.capitalized)
                    index += 1
                }
            }
            return (["Gemini"] + formatted).joined(separator: " ")
        }
        guard id.hasPrefix("gpt-") else { return id }
        var parts = id.dropFirst(4).split(separator: "-").map(String.init)
        // An alias names whatever it points to today.
        parts.removeAll { $0 == "latest" }
        // A dated snapshot, "-2026-10-01" or "-20261001", is the same model.
        parts.removeAll { $0.count >= 6 && $0.allSatisfy(\.isNumber) }
        if parts.count >= 4, let year = Int(parts[parts.count - 3]), (2000...2100).contains(year),
           parts.suffix(2).allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isNumber) }) {
            parts.removeLast(3)
        }
        guard let first = parts.first else { return "GPT" }
        let head = first.first?.isNumber == true ? "GPT-" + first : "GPT " + first.capitalized
        return ([head] + parts.dropFirst().map(\.capitalized)).joined(separator: " ")
    }
}

/// Subscriptions, recognized from what the agents keep on disk.
enum AgentPlans {
    static func claude(organizationType: String?, rateLimitTier: String?,
                       list: AgentPriceList = AgentPricing.list) -> AgentPlan? {
        let type = (organizationType ?? "").lowercased()
        let recorded = (rateLimitTier ?? "").lowercased() + " " + type
        if let plan = list.claudePlans.first(where: { recorded.contains($0.match) }) {
            return AgentPlan(name: plan.name, monthlyPrice: plan.monthly)
        }
        // A plan newer than the list still shows its own name.
        let name = type.replacingOccurrences(of: "claude_", with: "").replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : AgentPlan(name: name.capitalized, monthlyPrice: nil)
    }

    static func codex(planType: String?, list: AgentPriceList = AgentPricing.list) -> AgentPlan? {
        guard let raw = planType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else { return nil }
        if let plan = list.codexPlans.first(where: { $0.match == raw }) {
            return AgentPlan(name: plan.name, monthlyPrice: plan.monthly)
        }
        return AgentPlan(name: raw.prefix(1).uppercased() + raw.dropFirst(), monthlyPrice: nil)
    }
}
