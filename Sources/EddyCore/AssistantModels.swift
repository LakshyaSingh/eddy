import Foundation

/// How hard a model should think, in its maker's own words.
public struct EffortLevel: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    init(id: String, name: String? = nil) {
        self.id = id
        self.name = name ?? (id == "xhigh" ? "Extra High" : id.capitalized)
    }
}

extension Assistant {
    /// The models as a menu shows them: Claude's by family, the others by company. One group without a name if there are few.
    public func groups(_ models: [Model]) -> [(name: String, models: [Model])] {
        let all = models.filter { !$0.id.isEmpty }
        guard all.count > 6 else { return all.isEmpty ? [] : [("", all)] }
        var out: [(name: String, models: [Model])] = []
        for m in all {
            let name = self == .claude ? Pricing.family(m.id) : Pricing.maker(m.id).rawValue
            let title = name.isEmpty ? "Other" : name
            guard let at = out.firstIndex(where: { $0.name == title }) else { out.append((title, [m])); continue }
            // Versions of one family stay together.
            let last = out[at].models.lastIndex { Pricing.family($0.id) == Pricing.family(m.id) }
            out[at].models.insert(m, at: last.map { $0 + 1 } ?? out[at].models.endIndex)
        }
        return out
    }

    /// The tool's own choice of model takes the levels that all of its models know.
    static func withDefault(_ models: [Model], current: String? = nil) -> [Model] {
        let able = models.filter { !$0.efforts.isEmpty }
        let one = models.first { $0.id == current }
        let shared = one?.efforts ?? able.first?.efforts.filter { e in able.allSatisfy { $0.efforts.contains(e) } } ?? []
        return [Model(id: "", name: "Default", efforts: shared, usual: one?.usual)] + models
    }

    // MARK: Claude

    /// Claude Code keeps the list behind its own model menu on this Mac. Without it, the models known when this was written.
    static func claudeModels(home: String) -> [Model] {
        let folder = URL(filePath: home).appending(path: ".claude/cache/model-catalog")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // The list for your account comes before the general one, and a newer one before an older one.
        let found = files.filter { $0.pathExtension == "json" }.compactMap { f in (try? Data(contentsOf: f)).flatMap(claudeCatalog) }
            .max { (!$0.general ? 1 : 0, $0.time) < (!$1.general ? 1 : 0, $1.time) }
        return found?.models ?? known
    }

    static func claudeCatalog(_ data: Data) -> (models: [Model], general: Bool, time: Double)? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var config: [String: Any]?, general = false
        if let c = d["catalog"] as? [String: Any] {
            if c["surface"] as? String == "cc" { config = c["config"] as? [String: Any] }
        } else if let text = d["documentBytes"] as? String, let bytes = Data(base64Encoded: text), let doc = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] {
            general = true
            let all = ((doc["surfaces"] as? [String: Any])?["cc"] as? [String: Any])?["model_selector_config"] as? [[String: Any]]
            config = all?.first { $0["id"] as? String == "cc" } ?? all?.first
        }
        // Some copies hold only the names of the models, not what they can do.
        let models = (config?["models"] as? [[String: Any]] ?? []).compactMap { m -> Model? in
            guard let id = m["id"] as? String, id.hasPrefix("claude-"), let name = m["name"] as? String, m["disabled"] as? Bool != true else { return nil }
            let run = m["runtime"] as? [String: Any]
            let options = (m["thinking"] as? [String: Any])?["effort_options"] as? [[String: Any]] ?? []
            let levels = (run?["effort_levels"] as? [String] ?? options.compactMap { $0["id"] as? String }).map { l in
                EffortLevel(id: l, name: options.first { $0["id"] as? String == l }?["name"] as? String)
            }
            return Model(id: id, name: name, efforts: levels, usual: run?["default_effort"] as? String)
        }
        return models.isEmpty ? nil : (models, general, number(d["fetchedAt"]) ?? 0)
    }

    private static let known: [Model] = {
        let levels = ["low", "medium", "high", "xhigh", "max"].map { EffortLevel(id: $0, name: $0 == "xhigh" ? "Extra" : nil) }
        func model(_ id: String, _ usual: String?, _ levels: [EffortLevel]) -> Model { Model(id: id, name: Pricing.displayName(id), efforts: levels, usual: usual) }
        return [model("claude-opus-5-6", "medium", levels), model("claude-opus-5-5", "medium", levels), model("claude-opus-5", "high", levels), model("claude-opus-4-8", "high", levels),
                model("claude-sonnet-5-6", "medium", levels), model("claude-sonnet-5-5", "medium", levels), model("claude-sonnet-5", "high", levels),
                model("claude-haiku-5-5", "medium", levels), model("claude-haiku-4-5", nil, []),
                model("claude-fable-5-2", "medium", levels), model("claude-fable-5-1", "high", levels), model("claude-fable-5", "high", levels)]
    }()

    /// Eddy once offered “Opus” and not its versions. That choice now means the first one in the list.
    public static func current(_ chosen: String, in models: [Model]) -> String {
        if models.contains(where: { $0.id == chosen }) { return chosen }
        guard ["opus", "sonnet", "haiku", "fable"].contains(chosen) else { return "" }
        return models.first { $0.id.hasPrefix("claude-\(chosen)-") }?.id ?? ""
    }

    // MARK: Codex

    static func codexModels(_ text: String) -> [Model] {
        guard let json = PromptText.json(in: text), let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return [] }
        return (d["models"] as? [[String: Any]] ?? []).filter { $0["visibility"] as? String == "list" }.compactMap { m in
            guard let id = m["slug"] as? String else { return nil }
            let levels = (m["supported_reasoning_levels"] as? [[String: Any]] ?? []).compactMap { ($0["effort"] as? String).map { EffortLevel(id: $0) } }
            return Model(id: id, name: m["display_name"] as? String ?? id, efforts: levels, usual: m["default_reasoning_level"] as? String)
        }
    }

    // MARK: Grok

    /// Grok's plain list has no effort levels. It tells them to apps that greet it, before any session starts or prompt is sent.
    static let grokHello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1,"clientCapabilities":{}}}"# + "\n"

    static func grokMenu(_ text: String) -> (models: [Model], current: String?) {
        for line in text.split(separator: "\n") {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let meta = (d["result"] as? [String: Any])?["_meta"] as? [String: Any],
                  let state = meta["modelState"] as? [String: Any] else { continue }
            let models = (state["availableModels"] as? [[String: Any]] ?? []).compactMap { m -> Model? in
                guard let id = m["modelId"] as? String, id != "default" else { return nil }
                let more = m["_meta"] as? [String: Any], list = more?["reasoningEfforts"] as? [[String: Any]] ?? []
                let levels = list.compactMap { e in (e["id"] as? String).map { EffortLevel(id: $0, name: e["label"] as? String) } }
                let name = Pricing.maker(id) == .other ? m["name"] as? String : nil
                return Model(id: id, name: name ?? Pricing.displayName(id), efforts: levels, usual: list.first { $0["default"] as? Bool == true }?["id"] as? String)
            }
            return (models, state["currentModelId"] as? String)
        }
        return ([], nil)
    }

    /// Lines such as `  * grok-4.7 (default)`.
    static func grokModels(_ text: String) -> [Model] {
        guard let start = text.range(of: "Available models:") else { return [] }
        return text[start.upperBound...].split(separator: "\n").compactMap { line in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("*") || l.hasPrefix("-"), let id = l.dropFirst().split(separator: " ").first.map(String.init), id != "default" else { return nil }
            return Model(id: id, name: Pricing.displayName(id))
        }
    }
}
