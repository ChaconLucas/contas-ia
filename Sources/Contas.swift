import Foundation
import CryptoKit

// Tudo o que fala com o Claude Code, o Codex, as Chaves do Mac, a Anthropic e a OpenAI.
// Os tokens nunca saem deste Mac a não ser para a própria Anthropic ou OpenAI.

let HOME = FileManager.default.homeDirectoryForCurrentUser.path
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
    case claude, chatgpt
    var id: String { rawValue }
    var nome: String { self == .claude ? "Claude" : "ChatGPT" }
    var ferramenta: String { self == .claude ? "Claude Code" : "Codex" }
    var pasta: String { HOME + (self == .claude ? "/.claude-contas" : "/.codex-contas") }
}

struct Conta: Identifiable, Hashable {
    let servico: Servico
    /// "principal" ou o nome da pasta da conta extra.
    let chave: String
    var nome: String
    /// nil = a conta principal; senão, a pasta usada como CLAUDE_CONFIG_DIR / CODEX_HOME.
    let dir: String?

    var id: String { "\(servico.rawValue):\(chave)" }
    var extra: Bool { dir != nil }

    var ambiente: [String: String] {
        guard let dir else { return [:] }
        return [servico == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME": dir]
    }

    /// Claude: o mesmo nome que o Claude Code dá ao item das Chaves (sha256 da pasta, 8 letras).
    var itemDasChaves: String {
        guard let dir else { return "Claude Code-credentials" }
        let h = SHA256.hash(data: Data(dir.precomposedStringWithCanonicalMapping.utf8)).map { String(format: "%02x", $0) }.joined()
        return "Claude Code-credentials-\(h.prefix(8))"
    }

    /// ChatGPT: onde o Codex guarda o login.
    var arquivoCodex: String { (dir ?? HOME + "/.codex") + "/auth.json" }

    var comandoEntrar: (String, [String])? {
        servico == .claude ? (CLAUDE, ["auth", "login"]) : CODEX.map { ($0, ["login"]) }
    }
    var comandoSair: (String, [String])? {
        servico == .claude ? (CLAUDE, ["auth", "logout"]) : CODEX.map { ($0, ["logout"]) }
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
        return c.servico == .claude ? try await usoClaude(c) : try await usoChatGPT(c)
    } catch let f as Falha {
        var e = Estado()
        e.erro = f.msg
        e.precisaEntrar = f.precisaEntrar
        return e
    } catch {
        var e = Estado()
        e.erro = "Sem conexão com a \(c.servico == .claude ? "Anthropic" : "OpenAI")."
        return e
    }
}

// MARK: - Claude (login nas Chaves, pelo `security`: o mesmo que o Claude Code usa, não pede permissão)

private func lerLoginClaude(_ c: Conta) async -> [String: Any]? {
    let (code, out) = await rodar("/usr/bin/security", ["find-generic-password", "-a", USUARIO, "-s", c.itemDasChaves, "-w"])
    guard code == 0 else { return nil }
    return try? JSONSerialization.jsonObject(with: Data(out.trimmingCharacters(in: .whitespacesAndNewlines).utf8)) as? [String: Any]
}

private func gravarLoginClaude(_ c: Conta, _ obj: [String: Any]) async throws {
    let hex = try JSONSerialization.data(withJSONObject: obj).map { String(format: "%02x", $0) }.joined()
    // Pela entrada padrão, para o token não aparecer na lista de processos.
    _ = await rodar("/usr/bin/security", ["-i"], entrada: "add-generic-password -U -a \(USUARIO) -s \"\(c.itemDasChaves)\" -X \(hex)\n")
    let novo = (obj["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String
    let lido = ((await lerLoginClaude(c))?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String
    guard novo != nil, novo == lido else { throw Falha("Não consegui guardar o login renovado.", precisaEntrar: true) }
}

/// Só para contas extras: ficam paradas e o token (8h) vence. A principal o Claude Code renova sozinho.
private func renovarClaude(_ c: Conta, _ login: inout [String: Any]) async throws -> String {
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

private func usoClaude(_ c: Conta) async throws -> Estado {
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
    let quem = c.servico == .claude ? "Anthropic" : "OpenAI"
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
