import Foundation
import CryptoKit

// Tudo o que fala com o Claude Code, o Codex, as Chaves do Mac, a Anthropic e a OpenAI.
// Os tokens nunca saem deste Mac a não ser para a própria Anthropic ou OpenAI.

let HOME = FileManager.default.homeDirectoryForCurrentUser.path
/// Só para testes: põe pastas, ~/.claude.json e o item padrão das Chaves numa área separada.
let RAIZ_TESTE = ProcessInfo.processInfo.environment["CONTAS_IA_TESTE"]
let USUARIO = NSUserName()
let CLAUDE_CLIENT_ID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e" // o do próprio Claude Code
let CODEX_CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann"          // o do próprio Codex

private func executavel(_ caminhos: [String]) -> String? {
    caminhos.first { FileManager.default.isExecutableFile(atPath: $0) }
}

let CLAUDE: String = executavel(["\(HOME)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"])
    ?? "\(HOME)/.local/bin/claude"

/// A Anthropic só mostra os resets de limite para o próprio Claude Code: a leitura se identifica como ele.
let CLAUDE_UA: String = {
    let destino = (try? FileManager.default.destinationOfSymbolicLink(atPath: CLAUDE)) ?? ""
    let versao = (destino as NSString).lastPathComponent
    return "claude-cli/\(versao.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil ? versao : "2.1.336") (external, cli)"
}()

/// O Codex costuma vir do npm (fnm), então procura também nas versões do Node.
let CODEX: String? = {
    var c = ["\(HOME)/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
    let fnm = HOME + "/.local/share/fnm/node-versions"
    for v in ((try? FileManager.default.contentsOfDirectory(atPath: fnm)) ?? []).sorted(by: >) {
        c.append("\(fnm)/\(v)/installation/bin/codex")
    }
    return executavel(c)
}()

let PATH_ENV: String = {
    var p = ["\(HOME)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    if let CODEX { p.insert((CODEX as NSString).deletingLastPathComponent, at: 0) } // para achar o node
    return p.joined(separator: ":")
}()

enum Servico: String, CaseIterable, Identifiable {
    case claude, chatgpt, gemini, copilot, cursor, zai, kimi, minimax, openrouter, amp, factory
    var id: String { rawValue }

    var nome: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        case .copilot: "Copilot"
        case .cursor: "Cursor"
        case .zai: "GLM (Z.ai)"
        case .kimi: "Kimi"
        case .minimax: "MiniMax"
        case .openrouter: "OpenRouter"
        case .amp: "Amp"
        case .factory: "Droid (Factory)"
        }
    }
    var ferramenta: String {
        switch self {
        case .claude: "Claude Code"
        case .chatgpt: "Codex"
        case .gemini: "Gemini CLI"
        case .copilot: "GitHub CLI"
        case .cursor: "Cursor"
        default: "chave de API"
        }
    }
    /// Quem responde pelo uso (para as mensagens de erro).
    var empresa: String {
        switch self {
        case .claude: "Anthropic"
        case .chatgpt: "OpenAI"
        case .gemini: "Google"
        case .copilot: "GitHub"
        default: nome
        }
    }

    /// Como a conta entra: pasta própria (login oficial), conta do GitHub CLI, app instalado ou chave de API.
    enum Acesso { case pasta, github, app, chave }
    var acesso: Acesso {
        switch self {
        case .claude, .chatgpt, .gemini: .pasta
        case .copilot: .github
        case .cursor: .app
        default: .chave
        }
    }
    /// Claude e ChatGPT aparecem sempre; as outras só depois de adicionadas.
    var sempreVisivel: Bool { self == .claude || self == .chatgpt }

    var pasta: String {
        (RAIZ_TESTE ?? HOME) + (self == .claude ? "/.claude-contas" : self == .chatgpt ? "/.codex-contas" : "/.gemini-contas")
    }
}

struct Conta: Identifiable, Hashable {
    let servico: Servico
    /// "principal" ou o nome da pasta da conta extra.
    let chave: String
    var nome: String
    /// nil = a conta principal; senão, a pasta usada como CLAUDE_CONFIG_DIR / CODEX_HOME.
    let dir: String?

    /// Claude: é a conta que está no login padrão (a que todos os Terminais usam).
    var ativa = false

    var id: String { "\(servico.rawValue):\(chave)" }
    var extra: Bool { dir != nil }
    /// Dá para tirar do app (contas extras com pasta e as de Copilot, Cursor e chave).
    var removivel: Bool { dir != nil || servico.acesso != .pasta }

    /// Login padrão do Claude Code (Chaves "Claude Code-credentials" + ~/.claude.json).
    static let padraoClaude = Conta(servico: .claude, chave: "principal", nome: "", dir: nil)

    var ambiente: [String: String] {
        guard let dir, !ativa else { return [:] }
        switch servico {
        case .claude: return ["CLAUDE_CONFIG_DIR": dir]
        case .chatgpt: return ["CODEX_HOME": dir]
        case .gemini: return ["GEMINI_CLI_HOME": dir]
        default: return [:]
        }
    }

    /// Claude: o mesmo nome que o Claude Code dá ao item das Chaves (sha256 da pasta, 8 letras).
    var itemDasChaves: String {
        guard let dir else { return RAIZ_TESTE == nil ? "Claude Code-credentials" : "Claude Code-credentials-teste-contas-ia" }
        let h = SHA256.hash(data: Data(dir.precomposedStringWithCanonicalMapping.utf8)).map { String(format: "%02x", $0) }.joined()
        return "Claude Code-credentials-\(h.prefix(8))"
    }

    /// ChatGPT: onde o Codex guarda o login.
    var arquivoCodex: String { (dir ?? HOME + "/.codex") + "/auth.json" }

    /// Gemini: onde o CLI guarda o login.
    var arquivoGemini: String { (dir ?? HOME) + "/.gemini/oauth_creds.json" }

    var comandoEntrar: (String, [String])? {
        switch servico {
        case .claude: (CLAUDE, ["auth", "login"])
        case .chatgpt: CODEX.map { ($0, ["login"]) }
        case .copilot: GH.map { ($0, ["auth", "login", "-h", "github.com", "-w"]) }
        default: nil
        }
    }
    var comandoSair: (String, [String])? {
        switch servico {
        case .claude: (CLAUDE, ["auth", "logout"])
        case .chatgpt: CODEX.map { ($0, ["logout"]) }
        default: nil
        }
    }
}

struct Janela: Identifiable, Hashable, Codable {
    let id: String
    let rotulo: String
    let pct: Double
    let resetsAt: Date?
    /// ChatGPT: a janela só começa a contar no primeiro uso.
    var naoComecou = false
    /// Tamanho da janela (5h, 7 dias), para calcular o ritmo.
    var duracao: TimeInterval? = nil
}

struct Perfil { var email, org, plano: String? }

/// Um reset de limite que a conta ganhou (Claude: "grants"; ChatGPT: créditos de reset).
struct ResetLimite: Identifiable, Hashable, Codable {
    let id: String
    let nome: String
    let restantes: Int
    let total: Int
    let ate: Date?
    let usavelAgora: Bool
    /// Argumento do /limit-reset do Claude Code (fable, full, 5-hour, weekly); nil = ele pergunta.
    var tipo: String? = nil
}

struct Estado: Codable {
    var email, org, plano, tier: String?
    var janelas: [Janela] = []
    var limiteAtingido = false
    var resets: [ResetLimite] = []
    var resetsDisponiveis: Int?
    var resetsUsaveis: Int?
    var creditos: String?
    var erro: String?
    var precisaEntrar = false
    var lidoEm: Date?
    var antigo = false

    var temResetUsavel: Bool { resets.contains { $0.restantes > 0 && $0.usavelAgora } }

    func esgotada(em agora: Date = Date()) -> Bool {
        limiteAtingido || janelas.contains { $0.pct >= 100 && ($0.resetsAt ?? .distantFuture) > agora }
    }
    /// Quando a conta esgotada volta: o reset mais distante entre as janelas cheias.
    func voltaEm(_ agora: Date = Date()) -> Date? {
        janelas.filter { $0.pct >= 100 }.compactMap(\.resetsAt).filter { $0 > agora }.max()
    }
    func pct5h(_ agora: Date = Date()) -> Double? {
        guard let w = janelas.first else { return nil }
        return (w.resetsAt ?? .distantFuture) <= agora ? 0 : w.pct
    }
}

struct Falha: Error {
    let msg: String
    var precisaEntrar = false
    init(_ msg: String, precisaEntrar: Bool = false) { self.msg = msg; self.precisaEntrar = precisaEntrar }
}

private func num(_ a: Any?) -> Double? { (a as? NSNumber)?.doubleValue }

// MARK: - Processos

/// Roda um programa e devolve o código de saída e o que ele escreveu.
func rodar(_ exe: String, _ args: [String], env extra: [String: String] = [:], entrada: String? = nil) async -> (Int32, String) {
    await withCheckedContinuation { cont in
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.environment = ambienteLimpo(extra)
            let saida = Pipe(), ent = Pipe()
            p.standardOutput = saida
            p.standardError = FileHandle.nullDevice
            p.standardInput = ent
            do { try p.run() } catch { cont.resume(returning: (-1, "")); return }
            if let entrada { ent.fileHandleForWriting.write(Data(entrada.utf8)) }
            try? ent.fileHandleForWriting.close()
            let dados = saida.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            cont.resume(returning: (p.terminationStatus, String(decoding: dados, as: UTF8.self)))
        }
    }
}

func ambienteLimpo(_ extra: [String: String]) -> [String: String] {
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = PATH_ENV
    env.removeValue(forKey: "CLAUDE_CONFIG_DIR")
    env.removeValue(forKey: "CODEX_HOME")
    env.merge(extra) { $1 }
    return env
}

private func data(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

private func pedir(_ req: URLRequest) async throws -> (Int, Data) {
    let (d, r) = try await URLSession.shared.data(for: req)
    return ((r as? HTTPURLResponse)?.statusCode ?? 0, d)
}

func lerUso(_ c: Conta) async -> Estado {
    do {
        switch c.servico {
        case .claude: return try await usoClaude(c)
        case .chatgpt: return try await usoChatGPT(c)
        default: return try await usoOutra(c)
        }
    } catch let f as Falha {
        var e = Estado()
        e.erro = f.msg
        e.precisaEntrar = f.precisaEntrar
        return e
    } catch {
        var e = Estado()
        e.erro = "Sem conexão com \(c.servico.empresa)."
        return e
    }
}

// MARK: - Claude (login nas Chaves, pelo `security`: o mesmo que o Claude Code usa, não pede permissão)

func lerLoginClaude(_ c: Conta) async -> [String: Any]? {
    let (code, out) = await rodar("/usr/bin/security", ["find-generic-password", "-a", USUARIO, "-s", c.itemDasChaves, "-w"])
    guard code == 0 else { return nil }
    return try? JSONSerialization.jsonObject(with: Data(out.trimmingCharacters(in: .whitespacesAndNewlines).utf8)) as? [String: Any]
}

func gravarLoginClaude(_ c: Conta, _ obj: [String: Any]) async throws {
    let hex = try JSONSerialization.data(withJSONObject: obj).map { String(format: "%02x", $0) }.joined()
    // Pela entrada padrão, para o token não aparecer na lista de processos.
    _ = await rodar("/usr/bin/security", ["-i"], entrada: "add-generic-password -U -a \(USUARIO) -s \"\(c.itemDasChaves)\" -X \(hex)\n")
    let novo = (obj["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String
    let lido = ((await lerLoginClaude(c))?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String
    guard novo != nil, novo == lido else { throw Falha("Não consegui guardar o login renovado.", precisaEntrar: true) }
}

/// Só para contas extras: ficam paradas e o token (8h) vence. A principal o Claude Code renova sozinho.
func renovarClaude(_ c: Conta, _ login: inout [String: Any]) async throws -> String {
    guard var o = login["claudeAiOauth"] as? [String: Any], let rt = o["refreshToken"] as? String else {
        throw Falha("Sem login.", precisaEntrar: true)
    }
    var req = URLRequest(url: URL(string: "https://platform.claude.com/v1/oauth/token")!, timeoutInterval: 15)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: ["grant_type": "refresh_token", "refresh_token": rt, "client_id": CLAUDE_CLIENT_ID])
    let (code, d) = try await pedir(req)
    guard code == 200, let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let at = j["access_token"] as? String
    else { throw Falha("O login venceu: entre de novo.", precisaEntrar: true) }
    o["accessToken"] = at
    if let nrt = j["refresh_token"] as? String { o["refreshToken"] = nrt }
    if let e = num(j["expires_in"]) { o["expiresAt"] = Int64((Date().timeIntervalSince1970 + e) * 1000) }
    login["claudeAiOauth"] = o
    try await gravarLoginClaude(c, login)
    return at
}

func lerPerfilClaude(_ c: Conta) async -> Perfil? {
    let (_, out) = await rodar(CLAUDE, ["auth", "status", "--json"], env: c.ambiente)
    guard let j = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
          j["loggedIn"] as? Bool == true else { return nil }
    return Perfil(email: j["email"] as? String, org: j["orgName"] as? String, plano: j["subscriptionType"] as? String)
}

private func usoClaude(_ conta: Conta) async throws -> Estado {
    // A conta em uso é lida pelo login padrão (o Claude Code cuida de renovar); a cópia dela na pasta fica parada.
    let c = conta.ativa ? Conta.padraoClaude : conta
    var e = Estado()
    guard var login = await lerLoginClaude(c),
          let o = login["claudeAiOauth"] as? [String: Any],
          var token = o["accessToken"] as? String
    else { throw Falha("Sem login.", precisaEntrar: true) }
    e.plano = o["subscriptionType"] as? String
    e.tier = o["rateLimitTier"] as? String
    if (num(o["expiresAt"]) ?? .infinity) - Date().timeIntervalSince1970 * 1000 < 60_000 {
        guard c.extra else { throw Falha("Login vencido: use o Claude Code uma vez.") }
        token = try await renovarClaude(c, &login)
    }
    func req(_ t: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage?cedar_ember=1")!, timeoutInterval: 15)
        r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        r.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        r.setValue(CLAUDE_UA, forHTTPHeaderField: "User-Agent")
        return r
    }
    var (code, dados) = try await pedir(req(token))
    if code == 401 && c.extra { (code, dados) = try await pedir(req(try await renovarClaude(c, &login))) }
    try conferir(code, c)
    guard let j = try JSONSerialization.jsonObject(with: dados) as? [String: Any] else { throw Falha("Resposta inesperada da Anthropic.") }

    // A lista "limits" traz 5h, semana e as semanas por modelo; sem ela, as chaves antigas.
    if let lim = j["limits"] as? [[String: Any]], !lim.isEmpty {
        e.janelas = lim.compactMap { l in
            guard let kind = l["kind"] as? String, let p = num(l["percent_precise"]) ?? num(l["percent"]) else { return nil }
            let modelo = ((l["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
            let rot = kind == "session" ? "5 horas" : kind == "weekly_all" ? "Semana" : "Semana · \(modelo ?? "outro")"
            return Janela(id: kind + (modelo ?? ""), rotulo: rot, pct: p, resetsAt: (l["resets_at"] as? String).flatMap(data),
                          duracao: kind == "session" ? 18_000 : 604_800)
        }
    } else {
        for (k, rot) in [("five_hour", "5 horas"), ("seven_day", "Semana"), ("seven_day_opus", "Semana · Opus"), ("seven_day_sonnet", "Semana · Sonnet")] {
            guard let w = j[k] as? [String: Any], let p = num(w["utilization"]) else { continue }
            e.janelas.append(Janela(id: k, rotulo: rot, pct: p, resetsAt: (w["resets_at"] as? String).flatMap(data),
                                    duracao: k == "five_hour" ? 18_000 : 604_800))
        }
    }
    if let ce = j["cedar_ember"] as? [String: Any], ce["eligible"] as? Bool == true {
        e.resets = ((ce["grants"] as? [[String: Any]]) ?? []).compactMap { g in
            guard let id = g["id"] as? String else { return nil }
            let rotulo = g["label"] as? String ?? ""
            let nome = rotulo.localizedCaseInsensitiveContains("fable") ? "Reset do Fable"
                : (g["clears"] as? [String])?.contains("seven_day") == true ? "Reset completo (5h + semana)"
                : (g["clears"] as? [String])?.contains("five_hour") == true ? "Reset das 5h" : (rotulo.isEmpty ? "Reset" : rotulo)
            return ResetLimite(id: id, nome: nome, restantes: Int(num(g["resets_left"]) ?? 0), total: Int(num(g["resets_total"]) ?? 0),
                               ate: (g["ends_at"] as? String).flatMap(data), usavelAgora: g["usable_now"] as? Bool ?? false,
                               tipo: rotulo.localizedCaseInsensitiveContains("fable") ? "fable"
                                   : (g["clears"] as? [String])?.contains("seven_day") == true ? "full" : nil)
        }
    }
    if let jt = j["juniper_tide"] as? [String: Any], jt["eligible"] as? Bool == true {
        let ok = jt["available"] as? Bool ?? false
        e.resets.append(ResetLimite(id: "juniper_tide", nome: "Reset semanal das 5h", restantes: ok ? 1 : 0, total: 1,
                                    ate: (jt["next_available_at"] as? String).flatMap(data), usavelAgora: ok, tipo: "5-hour"))
    }
    if let x = j["extra_usage"] as? [String: Any], x["is_enabled"] as? Bool == true {
        let usado = num(x["used_credits"]), teto = num(x["monthly_limit"]), moeda = x["currency"] as? String ?? ""
        e.creditos = "Uso extra ligado" + (usado.map { u in " · \(String(format: "%.2f", u))" + (teto.map { " de \(String(format: "%.2f", $0))" } ?? "") + " \(moeda)" } ?? "")
    }
    e.lidoEm = Date()
    return e
}

private func conferir(_ code: Int, _ c: Conta) throws {
    let quem = c.servico.empresa
    switch code {
    case 200: return
    case 401: throw Falha(c.extra ? "O login venceu: entre de novo." : "Login vencido: use o \(c.servico.ferramenta) uma vez.", precisaEntrar: c.extra)
    case 429: throw Falha("A \(quem) limitou as leituras (429). Tento de novo em alguns minutos.")
    default: throw Falha("A \(quem) respondeu \(code).")
    }
}

// MARK: - ChatGPT (login do Codex em auth.json)

private func expiraJWT(_ jwt: String) -> Double? {
    let partes = jwt.split(separator: ".")
    guard partes.count > 1 else { return nil }
    var b = partes[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while b.count % 4 != 0 { b += "=" }
    guard let d = Data(base64Encoded: b), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
    return num(j["exp"])
}

/// Só para contas extras, como no Claude. A principal o próprio Codex renova quando você usa.
private func renovarChatGPT(_ c: Conta, _ auth: inout [String: Any]) async throws -> String {
    guard var t = auth["tokens"] as? [String: Any], let rt = t["refresh_token"] as? String else { throw Falha("Sem login.", precisaEntrar: true) }
    var req = URLRequest(url: URL(string: "https://auth.openai.com/oauth/token")!, timeoutInterval: 15)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: ["client_id": CODEX_CLIENT_ID, "grant_type": "refresh_token",
                                                               "refresh_token": rt, "scope": "openid profile email"])
    let (code, d) = try await pedir(req)
    guard code == 200, let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let at = j["access_token"] as? String
    else { throw Falha("O login venceu: entre de novo.", precisaEntrar: true) }
    t["access_token"] = at
    if let v = j["refresh_token"] as? String { t["refresh_token"] = v }
    if let v = j["id_token"] as? String { t["id_token"] = v }
    auth["tokens"] = t
    auth["last_refresh"] = ISO8601DateFormatter().string(from: Date())
    let url = URL(fileURLWithPath: c.arquivoCodex)
    try JSONSerialization.data(withJSONObject: auth, options: [.prettyPrinted]).write(to: url, options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    return at
}

private func usoChatGPT(_ c: Conta) async throws -> Estado {
    guard CODEX != nil else { throw Falha("Não achei o Codex instalado neste Mac.") }
    guard let d = FileManager.default.contents(atPath: c.arquivoCodex),
          var auth = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    else { throw Falha("Sem login.", precisaEntrar: true) }
    guard let t = auth["tokens"] as? [String: Any], var token = t["access_token"] as? String, let conta = t["account_id"] as? String else {
        if auth["OPENAI_API_KEY"] is String { throw Falha("Este Codex entra com chave de API: não tem limite de plano.") }
        throw Falha("Sem login.", precisaEntrar: true)
    }
    if let exp = expiraJWT(token), exp - Date().timeIntervalSince1970 < 300 {
        guard c.extra else { throw Falha("Login vencido: use o Codex uma vez.") }
        token = try await renovarChatGPT(c, &auth)
    }
    func req(_ tk: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!, timeoutInterval: 15)
        r.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
        r.setValue(conta, forHTTPHeaderField: "ChatGPT-Account-Id")
        r.setValue("codex-cli", forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }
    var (code, dados) = try await pedir(req(token))
    if code == 401 && c.extra { (code, dados) = try await pedir(req(try await renovarChatGPT(c, &auth))) }
    try conferir(code, c)
    guard let j = try JSONSerialization.jsonObject(with: dados) as? [String: Any] else { throw Falha("Resposta inesperada da OpenAI.") }

    var e = Estado()
    e.email = j["email"] as? String
    e.plano = j["plan_type"] as? String
    let rl = j["rate_limit"] as? [String: Any]
    for k in ["primary_window", "secondary_window"] {
        guard let w = rl?[k] as? [String: Any], let p = num(w["used_percent"]) else { continue }
        let seg = num(w["limit_window_seconds"]) ?? 0
        let rot = seg == 18_000 ? "5 horas" : seg == 604_800 ? "Semana" : seg >= 86_400 ? "\(Int(seg / 86_400)) dias" : "\(Int(seg / 3_600)) horas"
        e.janelas.append(Janela(id: k, rotulo: rot, pct: p, resetsAt: num(w["reset_at"]).map { Date(timeIntervalSince1970: $0) },
                                naoComecou: p == 0 && num(w["reset_after_seconds"]) == seg, duracao: seg > 0 ? seg : nil))
    }
    e.limiteAtingido = rl?["limit_reached"] as? Bool ?? false
    if let r = j["rate_limit_reset_credits"] as? [String: Any] {
        e.resetsDisponiveis = num(r["available_count"]).map { Int($0) }
        e.resetsUsaveis = num(r["applicable_available_count"]).map { Int($0) }
    }
    if let cr = j["credits"] as? [String: Any], cr["has_credits"] as? Bool == true {
        e.creditos = cr["unlimited"] as? Bool == true ? "Créditos ilimitados" : "Créditos: \(cr["balance"] ?? "")"
    }
    e.lidoEm = Date()
    return e
}

// MARK: - Ritmo

/// Previsão pelo ritmo médio desde o início da janela.
/// Devolve (texto, vaiAcabar): "acaba qui 14:00" se bate 100% antes do reset, senão "fecha em ~60%".
func ritmo(_ w: Janela, _ agora: Date) -> (String, Bool)? {
    guard let r = w.resetsAt, let dur = w.duracao, !w.naoComecou, r > agora, w.pct > 0, w.pct < 100 else { return nil }
    let decorrido = agora.timeIntervalSince(r.addingTimeInterval(-dur))
    guard decorrido > max(600, dur * 0.08) else { return nil }
    let taxa = w.pct / decorrido
    let fim = agora.addingTimeInterval((100 - w.pct) / taxa)
    if fim < r { return ("acaba \(hora(fim))", true) }
    return ("fecha em ~\(Int(min(99, w.pct / decorrido * dur).rounded()))%", false)
}

/// Até onde o % chega no reset, no ritmo atual (para a "sombra" da barra).
func projecao(_ w: Janela, _ agora: Date) -> Double? {
    guard let r = w.resetsAt, let dur = w.duracao, !w.naoComecou, r > agora, w.pct > 0 else { return nil }
    let decorrido = agora.timeIntervalSince(r.addingTimeInterval(-dur))
    guard decorrido > max(600, dur * 0.08) else { return nil }
    return min(100, w.pct / decorrido * dur)
}

// MARK: - Trocar a conta em uso (o mesmo que o /login faz)

let CLAUDE_JSON = (RAIZ_TESTE ?? HOME) + "/.claude.json"

/// Quem é o dono de um login: conta + organização.
func identidade(_ login: [String: Any]?) -> String? {
    guard let o = login?["claudeAiOauth"] as? [String: Any], let a = o["accountUuid"] as? String else { return nil }
    return a + "/" + (o["organizationUuid"] as? String ?? "")
}

private func token(_ login: [String: Any]?) -> String? { (login?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String }

private func lerJSON(_ p: String) -> [String: Any]? {
    FileManager.default.contents(atPath: p).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
}

/// Troca só o "oauthAccount" de um .claude.json, relendo o arquivo na hora e mantendo o resto e as permissões.
private func gravarOauthAccount(_ p: String, _ conta: Any) throws {
    var j = lerJSON(p) ?? [:]
    j["oauthAccount"] = conta
    let perm = (try? FileManager.default.attributesOfItem(atPath: p))?[.posixPermissions] ?? NSNumber(value: 0o600)
    let d = try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .withoutEscapingSlashes])
    try d.write(to: URL(fileURLWithPath: p), options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: perm], ofItemAtPath: p)
}

/// Qual conta (com pasta) está no login padrão agora. Aproveita e guarda nela o login mais recente,
/// para que trocar depois (ou um /login feito à mão) não perca a renovação que o Claude Code fez.
func sincronizarAtiva(_ contas: [Conta]) async -> String? {
    guard let padrao = await lerLoginClaude(Conta.padraoClaude), let id = identidade(padrao) else { return nil }
    for c in contas where c.servico == .claude && c.dir != nil {
        let l = await lerLoginClaude(c)
        guard identidade(l) == id else { continue }
        if token(l) != token(padrao) { try? await gravarLoginClaude(c, padrao) }
        return c.id
    }
    return nil
}

/// Põe a conta escolhida no login padrão: todos os Terminais (e o VS Code) passam a usar ela.
/// Antes, guarda a conta que estava em uso na pasta dela (criando a pasta se ainda não existir).
func trocarClaude(para b: Conta, contas: [Conta]) async throws {
    guard let bDir = b.dir else { return }
    var novo = await lerLoginClaude(b)
    guard novo != nil, identidade(novo) != nil else { throw Falha("A conta \(b.nome) está sem login: entre de novo nela.") }
    // Login parado vencido: renova antes, para o Claude Code receber um que funciona.
    if let o = novo?["claudeAiOauth"] as? [String: Any], (num(o["expiresAt"]) ?? .infinity) - Date().timeIntervalSince1970 * 1000 < 300_000 {
        var l = novo!
        _ = try await renovarClaude(b, &l)
        novo = l
    }
    guard let oaNovo = lerJSON(bDir + "/.claude.json")?["oauthAccount"] else {
        throw Falha("Não achei os dados da conta \(b.nome). Entre de novo nela.")
    }

    // 1. Guarda a conta que está em uso.
    if let padrao = await lerLoginClaude(Conta.padraoClaude), let id = identidade(padrao) {
        var dona: Conta?
        for c in contas where c.servico == .claude && c.dir != nil {
            if identidade(await lerLoginClaude(c)) == id { dona = c; break }
        }
        let oaAtual = lerJSON(CLAUDE_JSON)?["oauthAccount"]
        if dona == nil { dona = try criarPasta(para: oaAtual) }
        guard let a = dona, let aDir = a.dir else { throw Falha("Não consegui guardar a conta atual.") }
        try await gravarLoginClaude(a, padrao)
        if let oaAtual { try gravarOauthAccount(aDir + "/.claude.json", oaAtual) }
    }

    // 2. Cópia de segurança do ~/.claude.json e troca.
    let backup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ContasIA/claude.json.antes-da-troca")
    try? FileManager.default.removeItem(at: backup)
    try? FileManager.default.copyItem(at: URL(fileURLWithPath: CLAUDE_JSON), to: backup)
    try await gravarLoginClaude(Conta.padraoClaude, novo!)
    try gravarOauthAccount(CLAUDE_JSON, oaNovo)
}

/// Pasta para uma conta que só existia no login padrão (ex.: a principal, na primeira troca).
private func criarPasta(para oa: Any?) throws -> Conta {
    let email = (oa as? [String: Any])?["emailAddress"] as? String ?? ""
    let pasta = Servico.claude.pasta
    var chave = "principal", nome = "Principal"
    if FileManager.default.fileExists(atPath: pasta + "/principal") {
        nome = String(email.split(separator: "@").first ?? "conta")
        let base = nome.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
        chave = base.isEmpty ? "conta" : base
        var n = 2
        while FileManager.default.fileExists(atPath: pasta + "/" + chave) { chave = "\(base)-\(n)"; n += 1 }
    }
    let dir = pasta + "/" + chave
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let painel = try JSONSerialization.data(withJSONObject: ["nome": nome])
    FileManager.default.createFile(atPath: dir + "/painel.json", contents: painel)
    var cfg: [String: Any] = ["hasCompletedOnboarding": true]
    if let oa { cfg["oauthAccount"] = oa }
    FileManager.default.createFile(atPath: dir + "/.claude.json", contents: try JSONSerialization.data(withJSONObject: cfg),
                                   attributes: [.posixPermissions: 0o600])
    return Conta(servico: .claude, chave: chave, nome: nome, dir: dir)
}

// MARK: - Statusline: o uso da conta em uso, de graça
//
// A cada mensagem o Claude Code manda para a statusline um JSON com "rate_limits" (5h e semana)
// da conta em uso. O app lê esse JSON de um arquivo, sem pedir nada à Anthropic.
// Fontes: o script do próprio app (instalado pelo botão) ou o do TokenBar, se existir.

let ARQ_STATUSLINE = RAIZ_TESTE.map { $0 + "/ContasIA/statusline.json" } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("ContasIA/statusline.json").path
let FONTES_STATUSLINE = [ARQ_STATUSLINE, (RAIZ_TESTE ?? HOME) + "/.tokenbar/claude.json"]

struct LeituraStatusline {
    let janelas: [Janela]
    let em: Date
}

/// A leitura mais recente da statusline, se houver.
func lerStatusline() -> LeituraStatusline? {
    var melhor: LeituraStatusline?
    for p in FONTES_STATUSLINE {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: p), let em = attrs[.modificationDate] as? Date,
              let d = FileManager.default.contents(atPath: p),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let rl = j["rate_limits"] as? [String: Any] else { continue }
        var js: [Janela] = []
        for (k, id, rot, dur) in [("five_hour", "session", "5 horas", 18_000.0), ("seven_day", "weekly_all", "Semana", 604_800.0)] {
            guard let w = rl[k] as? [String: Any], let p = (w["used_percentage"] as? NSNumber)?.doubleValue else { continue }
            js.append(Janela(id: id, rotulo: rot, pct: p,
                             resetsAt: (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }, duracao: dur))
        }
        if js.count == 2, em > (melhor?.em ?? .distantPast) { melhor = LeituraStatusline(janelas: js, em: em) }
    }
    return melhor
}

/// Liga a statusline do app: um script que guarda o JSON e repassa para a statusline que já existia (se houver).
func instalarStatusline() throws {
    let cfg = (RAIZ_TESTE ?? HOME) + "/.claude/settings.json"
    var j = (FileManager.default.contents(atPath: cfg).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
    let anterior = (j["statusLine"] as? [String: Any])?["command"] as? String
    let pasta = (ARQ_STATUSLINE as NSString).deletingLastPathComponent
    let script = pasta + "/statusline.sh"
    if anterior == script { return }
    try FileManager.default.createDirectory(atPath: pasta, withIntermediateDirectories: true)
    var corpo = "#!/bin/zsh\n# Contas IA: guarda o uso que o Claude Code manda e repassa para a statusline anterior.\n"
    corpo += "entrada=$(cat)\nprint -r -- \"$entrada\" > '\(ARQ_STATUSLINE).tmp' && mv '\(ARQ_STATUSLINE).tmp' '\(ARQ_STATUSLINE)'\n"
    if let anterior { corpo += "print -r -- \"$entrada\" | \(anterior)\n" }
    FileManager.default.createFile(atPath: script, contents: Data(corpo.utf8), attributes: [.posixPermissions: 0o755])
    if FileManager.default.fileExists(atPath: cfg) {
        try? FileManager.default.removeItem(atPath: pasta + "/settings.json.antes-da-statusline")
        try? FileManager.default.copyItem(atPath: cfg, toPath: pasta + "/settings.json.antes-da-statusline")
    }
    j["statusLine"] = ["type": "command", "command": script]
    try JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .withoutEscapingSlashes]).write(to: URL(fileURLWithPath: cfg), options: .atomic)
}
