import Foundation

/// Official Claude Code MCP integration (SAFE_LOOP S2): gives the person's own Claude Code CLI AstroHunter's tools and
/// search guide so Claude subscriptions stay strictly inside Anthropic's official harness. AstroHunter never spawns
/// `claude -p` subprocesses over a consumer subscription.
enum ClaudeCode {
    /// Whether Claude Code has AstroHunter's tool server.
    static func connected(_ claude: String) async -> Bool {
        await Shell.run(claude, ["mcp", "get", "astrohunter"], env: ClaudeHarness.cleanEnvironment(), timeout: 15).code == 0
    }

    private static var skillFile: URL { Paths.homeURL.appendingPathComponent(".claude/skills/astrohunter/SKILL.md") }

    /// Give Claude Code, for this person, AstroHunter's tool server and its search guide as a skill. Returns a problem in
    /// words, or nil. A guide already there is kept, unless it is AstroHunter's own.
    static func connect(_ claude: String, tools: String, skill: String) async -> String? {
        let add = await Shell.run(claude, ["mcp", "add", "--scope", "user", "astrohunter",
                                           "-e", "ASTROHUNTER_PROJECTS_HOME=\(Paths.projectsHome.path)",
                                           "-e", "ASTROHUNTER_GITHUB_HOME=\(Paths.githubHome.path)",
                                           "-e", "ASTROHUNTER_KEYS=\(Keys.file.path)", "--", tools],
                                  env: ClaudeHarness.cleanEnvironment(), timeout: 20)
        guard add.code == 0 else { return "Claude Code did not take the tools: " + add.out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200) }
        let existing = (try? String(contentsOf: skillFile, encoding: .utf8)) ?? ""
        if !skill.isEmpty, existing.isEmpty || existing.contains("name: astrohunter") {
            try? FileManager.default.createDirectory(at: skillFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? skill.write(to: skillFile, atomically: true, encoding: .utf8)
        }
        return nil
    }

    /// Take the tool server out of Claude Code, and move AstroHunter's guide to the Trash.
    static func disconnect(_ claude: String) async -> String? {
        let remove = await Shell.run(claude, ["mcp", "remove", "--scope", "user", "astrohunter"],
                                     env: ClaudeHarness.cleanEnvironment(), timeout: 20)
        if ((try? String(contentsOf: skillFile, encoding: .utf8)) ?? "").contains("name: astrohunter") {
            try? FileManager.default.trashItem(at: skillFile.deletingLastPathComponent(), resultingItemURL: nil)
        }
        return remove.code == 0 ? nil : "Claude Code did not remove the tools: " + remove.out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
    }
}

/// Official direct HTTPS checks for Anthropic, OpenAI, and local vision models (SAFE_LOOP S3), used by Settings › Check
/// so a person can verify their API key and model answer on one NEOWISE picture without a proxy or CLI wrapper.
enum DirectAPI {
    static func describe(model: String, picture: String) async -> (ok: Bool, text: String) {
        guard let data = FileManager.default.contents(atPath: picture) else { return (false, "The test picture is missing.") }
        let b64 = data.base64EncodedString()
        let question = "This is a NEOWISE infrared picture of a patch of sky. In one short sentence, what does it show?"
        if ModelInfo.viaAnthropicAPI(model) {
            let key = Keys.read("anthropic_api_key")
            guard !key.isEmpty else { return (false, "Add an Anthropic API key under Claude first.") }
            var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 45)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            let body: [String: Any] = [
                "model": String(model.dropFirst("anthropic/".count)),
                "max_tokens": 180,
                "messages": [["role": "user", "content": [
                    ["type": "text", "text": question],
                    ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]],
                ]]],
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            do {
                let (reply, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: reply)) as? JSON ?? [:]
                guard status == 200 else {
                    let message = ((json["error"] as? JSON)?["message"] as? String) ?? "Anthropic answered \(status)."
                    return (false, message)
                }
                let text = (json["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return (!text.isEmpty, text.isEmpty ? "No answer." : text)
            } catch {
                return (false, error.localizedDescription)
            }
        }
        if ModelInfo.viaOpenAIAPI(model) {
            let key = Keys.read("openai_api_key")
            guard !key.isEmpty else { return (false, "Add an OpenAI API key first.") }
            var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 45)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            let body: [String: Any] = [
                "model": String(model.dropFirst("openai/".count)),
                "input": [["role": "user", "content": [
                    ["type": "input_text", "text": question],
                    ["type": "input_image", "image_url": "data:image/jpeg;base64," + b64],
                ]]],
                "stream": false,
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            do {
                let (reply, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: reply)) as? JSON ?? [:]
                guard status == 200 else {
                    let message = ((json["error"] as? JSON)?["message"] as? String) ?? "OpenAI answered \(status)."
                    return (false, message)
                }
                let text = ((json["output_text"] as? String) ?? (json["output"] as? [JSON] ?? []).flatMap { $0["content"] as? [JSON] ?? [] }.compactMap { $0["text"] as? String }.joined())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (!text.isEmpty, text.isEmpty ? "No answer." : text)
            } catch {
                return (false, error.localizedDescription)
            }
        }
        if ModelInfo.viaLocalAPI(model) {
            guard let base = Keys.allowedLocalURL(Keys.read("local_base_url")),
                  let url = URL(string: base.absoluteString + "/chat/completions") else {
                return (false, "Set a local vision server URL first (such as http://127.0.0.1:11434/v1).")
            }
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = [
                "model": String(model.dropFirst("local/".count)),
                "messages": [["role": "user", "content": [
                    ["type": "text", "text": question],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + b64]],
                ]]],
                "stream": false,
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            do {
                let (reply, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: reply)) as? JSON ?? [:]
                guard status == 200 else {
                    let message = ((json["error"] as? JSON)?["message"] as? String) ?? "Local server answered \(status)."
                    return (false, message)
                }
                let text = (((json["choices"] as? [JSON])?.first?["message"] as? JSON)?["content"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (!text.isEmpty, text.isEmpty ? "No answer." : text)
            } catch {
                return (false, "Could not reach the local server: \(error.localizedDescription)")
            }
        }
        return (false, "Unsupported direct model.")
    }
}
