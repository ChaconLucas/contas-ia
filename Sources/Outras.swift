import Foundation
import Security
import SQLite3

// Outras IAs: Gemini CLI (uma pasta por conta, como o Claude), Copilot (contas do GitHub CLI),
// Cursor (a conta logada no app) e as de chave de API (Z.ai, Kimi, MiniMax, OpenRouter, Amp, Factory).
// Formatos conferidos no código aberto do CodexBar e no TokenBar, que leem as mesmas fontes.

// MARK: - Contas sem pasta (Copilot, Cursor, chaves): lista em contas.json, chaves nas Chaves do Mac

struct ContaSalva: Codable, Hashable {
    let servico: String
    let chave: String
    let nome: String
}

let ARQ_CONTAS: String = {
    let base = RAIZ_TESTE.map { $0 + "/ContasIA" }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ContasIA").path
    try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    return base + "/contas.json"
}()

func lerContasSalvas() -> [ContaSalva] {
    FileManager.default.contents(atPath: ARQ_CONTAS).flatMap { try? JSONDecoder().decode([ContaSalva].self, from: $0) } ?? []
}

func gravarContasSalvas(_ l: [ContaSalva]) {
    if let d = try? JSONEncoder().encode(l) { try? d.write(to: URL(fileURLWithPath: ARQ_CONTAS), options: .atomic) }
}

/// Chaves de API nas Chaves do Mac (serviço "Contas IA", conta "<serviço>:<chave da conta>").
enum ChavesAPI {
    private static func q(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Contas IA", kSecAttrAccount as String: id]
    }
    static func ler(_ id: String) -> String? {
        var x = q(id)
        x[kSecReturnData as String] = true
        x[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(x as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func gravar(_ id: String, _ valor: String?) {
        SecItemDelete(q(id) as CFDictionary)
        guard let valor, !valor.isEmpty else { return }
        var x = q(id)
        x[kSecValueData as String] = Data(valor.utf8)
        x[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(x as CFDictionary, nil)
    }
}

// MARK: - Comum

private func n(_ v: Any?) -> Double? {
    if let x = v as? NSNumber { return x.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

private func iso(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

/// Segundos ou milissegundos desde 1970.
private func epoch(_ v: Double) -> Date { Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v) }

/// Nome da janela pelo tamanho em minutos.
private func rotuloJanela(_ minutos: Int?) -> String {
    switch minutos {
    case 300: "5 horas"
    case 1440: "Dia"
    case 10080: "Semana"
    case nil: "Mês"
    case let m? where m >= 40000: "Mês"
    case let m? where m % 1440 == 0: "\(m / 1440) dias"
    case let m? where m % 60 == 0: "\(m / 60) horas"
    case let m?: "\(m) min"
    }
}

private func janela(_ id: String, _ pct: Double, _ reset: Date?, minutos: Int?, rotulo: String? = nil) -> Janela {
    Janela(id: id, rotulo: rotulo ?? rotuloJanela(minutos), pct: min(100, max(0, pct)), resetsAt: reset,
           duracao: minutos.map { Double($0) * 60 } ?? 30 * 86_400)
}

/// Tenta os endereços em ordem (internacional, depois China): vale o primeiro 200. 401/403/404 passam para o próximo.
private func pedirJSON(_ urls: [String], _ headers: [String: String], corpo: Data? = nil, quem: String, recusa: String) async throws -> [String: Any] {
    var recusou = false, ultimo = 0
    for u in urls {
        var req = URLRequest(url: URL(string: u)!, timeoutInterval: 15)
        if let corpo { req.httpMethod = "POST"; req.httpBody = corpo }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if headers["User-Agent"] == nil { req.setValue("ContasIA", forHTTPHeaderField: "User-Agent") }
        let (d, r): (Data, URLResponse)
        do { (d, r) = try await URLSession.shared.data(for: req) } catch { throw Falha("Sem conexão com \(quem).") }
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 {
            guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw Falha("Resposta inesperada de \(quem).") }
            return j
        }
        if code == 401 || code == 403 { recusou = true; continue }
        if code == 404 { ultimo = code; continue }
        if code == 429 { throw Falha("\(quem) limitou as leituras (429). Tento de novo em alguns minutos.") }
        throw Falha("\(quem) respondeu \(code).")
    }
    if recusou { throw Falha(recusa, precisaEntrar: true) }
    throw Falha("\(quem) respondeu \(ultimo).")
}

private func jwt(_ t: String) -> [String: Any]? {
    let p = t.split(separator: ".")
    guard p.count >= 2 else { return nil }
    var b = p[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while b.count % 4 != 0 { b += "=" }
    return Data(base64Encoded: b).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
}

func usoOutra(_ c: Conta) async throws -> Estado {
    switch c.servico {
    case .gemini: return try await usoGemini(c)
    case .copilot: return try await usoCopilot(c)
    case .cursor: return try await usoCursor()
    default: return try await usoChave(c)
    }
}

// MARK: - Gemini CLI

let GEMINI: String? = {
    var c = ["\(HOME)/.local/bin/gemini", "/opt/homebrew/bin/gemini", "/usr/local/bin/gemini"]
    let fnm = HOME + "/.local/share/fnm/node-versions"
    for v in ((try? FileManager.default.contentsOfDirectory(atPath: fnm)) ?? []).sorted(by: >) { c.append("\(fnm)/\(v)/installation/bin/gemini") }
    return c.first { FileManager.default.isExecutableFile(atPath: $0) }
}()

/// O cliente de login do próprio Gemini CLI, lido do Gemini CLI instalado neste Mac (não fica copiado aqui).
/// Serve para renovar o acesso de contas paradas; sem ele, o app só relê o login que o CLI renova.
private let GEMINI_CLIENTE: (id: String, segredo: String)? = {
    guard let exe = GEMINI else { return nil }
    let real = (try? FileManager.default.destinationOfSymbolicLink(atPath: exe)).map {
        $0.hasPrefix("/") ? $0 : ((exe as NSString).deletingLastPathComponent as NSString).appendingPathComponent($0)
    } ?? exe
    // .../node_modules/@google/gemini-cli/<algo>/gemini.js → raiz do pacote
    var pasta = (real as NSString).deletingLastPathComponent
    while !pasta.isEmpty, pasta != "/", !FileManager.default.fileExists(atPath: pasta + "/package.json") {
        pasta = (pasta as NSString).deletingLastPathComponent
    }
    guard let itens = FileManager.default.enumerator(atPath: pasta) else { return nil }
    func achar(_ nome: String, _ texto: String) -> String? {
        guard let r = texto.range(of: nome + #"\s*=\s*"([^"]+)""#, options: .regularExpression) else { return nil }
        return texto[r].split(separator: "\"").dropFirst().first.map(String.init)
    }
    for case let rel as String in itens where rel.hasSuffix(".js") && !rel.contains("node_modules/") {
        guard let t = try? String(contentsOfFile: pasta + "/" + rel, encoding: .utf8), t.contains("OAUTH_CLIENT_SECRET") else { continue }
        if let id = achar("OAUTH_CLIENT_ID", t), let seg = achar("OAUTH_CLIENT_SECRET", t) { return (id, seg) }
    }
    return nil
}()

/// Prepara a pasta de uma conta do Gemini: escolhe o login com Google, para o CLI abrir o navegador ao começar.
func prepararPastaGemini(_ dir: String) {
    let cfg = dir + "/.gemini"
    try? FileManager.default.createDirectory(atPath: cfg, withIntermediateDirectories: true)
    let arq = cfg + "/settings.json"
    guard !FileManager.default.fileExists(atPath: arq) else { return }
    let s: [String: Any] = ["security": ["auth": ["selectedType": "oauth-personal"]]]
    FileManager.default.createFile(atPath: arq, contents: try? JSONSerialization.data(withJSONObject: s, options: .prettyPrinted))
}

private func usoGemini(_ c: Conta) async throws -> Estado {
    let arq = c.arquivoGemini
    guard let d = FileManager.default.contents(atPath: arq), var creds = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          var token = creds["access_token"] as? String, !token.isEmpty
    else { throw Falha("Sem login.", precisaEntrar: true) }
    // O token vale ~1h. Vencido: renova pelo refresh token (o do Google não muda a cada renovação).
    if let exp = n(creds["expiry_date"]), exp / 1000 < Date().timeIntervalSince1970 + 120 {
        guard let rt = creds["refresh_token"] as? String, let cli = GEMINI_CLIENTE else {
            throw Falha("Login do Gemini vencido: abra o Gemini CLI desta conta uma vez.")
        }
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let corpo = ["grant_type": "refresh_token", "refresh_token": rt, "client_id": cli.id, "client_secret": cli.segredo]
        req.httpBody = corpo.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }.joined(separator: "&").data(using: .utf8)
        let (rd, rr) = try await URLSession.shared.data(for: req)
        guard (rr as? HTTPURLResponse)?.statusCode == 200, let j = try? JSONSerialization.jsonObject(with: rd) as? [String: Any],
              let at = j["access_token"] as? String else { throw Falha("O login venceu: entre de novo.", precisaEntrar: true) }
        token = at
        creds["access_token"] = at
        if let e = n(j["expires_in"]) { creds["expiry_date"] = Int64((Date().timeIntervalSince1970 + e) * 1000) }
        if let idt = j["id_token"] as? String { creds["id_token"] = idt }
        try? JSONSerialization.data(withJSONObject: creds, options: .prettyPrinted).write(to: URL(fileURLWithPath: arq), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: arq)
    }
    let h = ["Authorization": "Bearer \(token)", "Content-Type": "application/json", "Accept": "application/json"]
    let base = "https://cloudcode-pa.googleapis.com/v1internal:"
    let recusa = "O login do Gemini venceu: entre de novo."
    let load = try await pedirJSON([base + "loadCodeAssist"], h,
                                   corpo: try JSONSerialization.data(withJSONObject: ["metadata": ["ideType": "GEMINI_CLI", "pluginType": "GEMINI"]]),
                                   quem: "o Google", recusa: recusa)
    if load["currentTier"] == nil, let ruins = load["ineligibleTiers"] as? [[String: Any]],
       ruins.contains(where: { ($0["reasonCode"] as? String) == "UNSUPPORTED_CLIENT" }) {
        throw Falha("O Google só mostra a cota do Gemini CLI para contas Workspace e Code Assist.")
    }
    let projeto = (load["cloudaicompanionProject"] as? String) ?? ((load["cloudaicompanionProject"] as? [String: Any])?["id"] as? String)
    let cota: [String: Any]
    do {
        cota = try await pedirJSON([base + "retrieveUserQuota"], h, corpo: try JSONSerialization.data(withJSONObject: projeto.map { ["project": $0] } ?? [:]),
                                   quem: "o Google", recusa: recusa)
    } catch let f as Falha where f.precisaEntrar {
        throw Falha("O Google só mostra a cota do Gemini CLI para contas Workspace e Code Assist.")
    }
    // Um "bucket" por modelo com a fração que resta: vale o menor de cada família.
    var pior: [String: (Double, Date?)] = [:]
    for b in cota["buckets"] as? [[String: Any]] ?? [] {
        guard let m = (b["modelId"] as? String)?.lowercased(), let f = n(b["remainingFraction"]) else { continue }
        let fam = m.contains("flash-lite") ? "lite" : m.contains("flash") ? "flash" : m.contains("pro") ? "pro" : nil
        guard let fam else { continue }
        let r = (b["resetTime"] as? String).flatMap(iso)
        if let (pf, _) = pior[fam], pf <= f { continue }
        pior[fam] = (f, r)
    }
    var e = Estado()
    e.janelas = [("pro", "Pro · dia"), ("flash", "Flash · dia"), ("lite", "Flash-Lite · dia")].compactMap { k, rot in
        pior[k].map { janela(k, (1 - $0.0) * 100, $0.1, minutos: 1440, rotulo: rot) }
    }
    e.email = (creds["id_token"] as? String).flatMap(jwt)?["email"] as? String
    e.plano = ((load["currentTier"] as? [String: Any])?["name"] as? String)
    guard !e.janelas.isEmpty else { throw Falha("Esta conta não tem cota do Gemini CLI para mostrar.") }
    e.lidoEm = Date()
    return e
}

// MARK: - GitHub Copilot (contas do GitHub CLI)

let GH: String? = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"].first { FileManager.default.isExecutableFile(atPath: $0) }

/// As contas que o `gh` conhece em github.com: (login, ativa).
func contasGitHub() async -> [(login: String, ativa: Bool)] {
    guard let GH else { return [] }
    let (_, out) = await rodar(GH, ["auth", "status", "--json", "hosts"])
    guard let j = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
          let l = (j["hosts"] as? [String: Any])?["github.com"] as? [[String: Any]] else { return [] }
    return l.compactMap { a in (a["login"] as? String).map { ($0, a["active"] as? Bool ?? false) } }
}

private func usoCopilot(_ c: Conta) async throws -> Estado {
    guard let GH else { throw Falha("Não achei o GitHub CLI (gh) neste Mac.") }
    let (code, out) = await rodar(GH, ["auth", "token", "-h", "github.com", "-u", c.chave])
    let token = out.trimmingCharacters(in: .whitespacesAndNewlines)
    guard code == 0, !token.isEmpty, !token.contains(" ") else { throw Falha("O gh não tem mais o login de \(c.chave).", precisaEntrar: true) }
    let j = try await pedirJSON(["https://api.github.com/copilot_internal/user"],
                                ["Authorization": "token \(token)", "Accept": "application/json", "X-Github-Api-Version": "2025-04-01"],
                                quem: "o GitHub", recusa: "O GitHub recusou o login de \(c.chave): entre de novo.")
    guard let snaps = j["quota_snapshots"] as? [String: Any] else { throw Falha("Esta conta do GitHub não tem Copilot.") }
    var e = Estado()
    e.email = "@" + c.chave
    e.plano = j["copilot_plan"] as? String
    let reset = (j["quota_reset_date_utc"] as? String).flatMap(iso) ?? (j["quota_reset_date"] as? String).flatMap(iso)
    for (k, rot) in [("premium_interactions", "Premium · mês"), ("chat", "Chat · mês"), ("completions", "Completar · mês")] {
        guard let q = snaps[k] as? [String: Any], (q["unlimited"] as? Bool) != true,
              let total = n(q["entitlement"]), total > 0, let resta = n(q["percent_remaining"]) else { continue }
        e.janelas.append(janela(k, 100 - resta, reset, minutos: nil, rotulo: rot))
    }
    if e.janelas.isEmpty { e.creditos = "Copilot sem limite neste plano" }
    e.lidoEm = Date()
    return e
}

// MARK: - Cursor (a conta logada no app)

let CURSOR_DB = HOME + "/Library/Application Support/Cursor/User/globalStorage/state.vscdb"

private func lerSQLite(_ arq: String, _ chave: String) -> String? {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    let uri = URL(fileURLWithPath: arq).absoluteString + "?mode=ro"
    guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT value FROM ItemTable WHERE key = ?1", -1, &st, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(st) }
    sqlite3_bind_text(st, 1, chave, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    guard sqlite3_step(st) == SQLITE_ROW else { return nil }
    if sqlite3_column_type(st, 0) == SQLITE_BLOB, let p = sqlite3_column_blob(st, 0) {
        let d = Data(bytes: p, count: Int(sqlite3_column_bytes(st, 0)))
        if d.count >= 2, d.count % 2 == 0, d[d.startIndex + 1] == 0 { return String(data: d, encoding: .utf16LittleEndian) }
        return String(decoding: d, as: UTF8.self)
    }
    return sqlite3_column_text(st, 0).map { String(cString: $0) }
}

private func usoCursor() async throws -> Estado {
    guard let token = lerSQLite(CURSOR_DB, "cursorAuth/accessToken")?.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n")),
          !token.isEmpty, let cl = jwt(token), let sub = cl["sub"] as? String, let usuario = sub.split(separator: "|").last
    else { throw Falha("Não achei o login do Cursor neste Mac: abra o Cursor e entre na conta.", precisaEntrar: true) }
    if let exp = n(cl["exp"]), exp < Date().timeIntervalSince1970 + 60 { throw Falha("Login do Cursor vencido: abra o Cursor uma vez.") }
    let j = try await pedirJSON(["https://cursor.com/api/usage-summary"],
                                ["Accept": "application/json", "Cookie": "WorkosCursorSessionToken=\(usuario)%3A%3A\(token)"],
                                quem: "o Cursor", recusa: "Login do Cursor vencido: abra o Cursor uma vez.")
    let ind = j["individualUsage"] as? [String: Any], plano = ind?["plan"] as? [String: Any]
    var pct: Double?
    if let t = n(plano?["totalPercentUsed"]) { pct = t }
    else if let a = n(plano?["autoPercentUsed"]), let b = n(plano?["apiPercentUsed"]) { pct = (a + b) / 2 }
    else if let b = n(plano?["apiPercentUsed"]) ?? n(plano?["autoPercentUsed"]) { pct = b }
    else {
        for p in [plano, ind?["overall"] as? [String: Any], (j["teamUsage"] as? [String: Any])?["pooled"] as? [String: Any]] {
            if let u = n(p?["used"]), let l = n(p?["limit"]), l > 0 { pct = u / l * 100; break }
        }
    }
    guard let pct else { throw Falha("O Cursor não mostrou limite para esta conta.") }
    var e = Estado()
    e.janelas = [janela("mes", pct, (j["billingCycleEnd"] as? String).flatMap(iso), minutos: nil, rotulo: "Plano · mês")]
    e.email = cl["email"] as? String
    e.plano = j["membershipType"] as? String
    e.lidoEm = Date()
    return e
}

// MARK: - IAs de chave de API

/// Onde criar a chave, para o formulário.
func ondeCriarChave(_ s: Servico) -> String {
    switch s {
    case .zai: "Crie uma chave em z.ai (ou open.bigmodel.cn). Mostra os limites de 5 horas e da semana do GLM Coding Plan."
    case .kimi: "Crie uma chave no console do Kimi Code. Mostra os limites de 5 horas e da semana."
    case .minimax: "Cole a chave do Coding Plan (sk-cp-…). Mostra a janela atual e a semana."
    case .openrouter: "Cole uma chave de openrouter.ai/keys. Mostra quanto do limite da chave (ou dos créditos) já foi gasto."
    case .amp: "Cole a chave de ampcode.com/settings. Mostra o uso do plano ou do Amp Free."
    case .factory: "Cole a chave de app.factory.ai/settings/api-keys. Mostra os limites de 5 horas e da semana do Droid."
    default: ""
    }
}

private func usoChave(_ c: Conta) async throws -> Estado {
    guard let k = ChavesAPI.ler(c.id), !k.isEmpty else { throw Falha("Falta a chave de API.", precisaEntrar: true) }
    let quem = c.servico.nome
    let recusa = "\(quem) recusou a chave: confira e cole de novo."
    let bearer = ["Authorization": "Bearer \(k)", "Accept": "application/json"]
    var e = Estado()
    switch c.servico {
    case .zai:
        let j = try await pedirJSON(["https://api.z.ai", "https://open.bigmodel.cn"].map { $0 + "/api/monitor/usage/quota/limit" }, bearer, quem: quem, recusa: recusa)
        let mult: [Int: Int] = [1: 1440, 3: 60, 5: 1, 6: 10080]
        for l in (j["data"] as? [String: Any])?["limits"] as? [[String: Any]] ?? [] {
            guard let t = l["type"] as? String, t == "TOKENS_LIMIT" || t == "CREDIT_LIMIT", var pct = n(l["percentage"]) else { continue }
            if let tot = n(l["usage"]), tot > 0 {
                if let r = n(l["remaining"]) { pct = max(0, min(tot, tot - r)) / tot * 100 }
                else if let cur = n(l["currentValue"]) { pct = max(0, min(tot, cur)) / tot * 100 }
            }
            let min = n(l["unit"]).flatMap { mult[Int($0)] }.flatMap { m in n(l["number"]).map { Int($0) * m } }
            var r = n(l["nextResetTime"]).map(epoch)
            if min == 300, let x = r, x.timeIntervalSinceNow > 5 * 3600 + 60 { r = nil }
            e.janelas.append(janela("w\(min ?? e.janelas.count)", pct, r, minutos: min))
        }
    case .kimi:
        let j = try await pedirJSON(["https://api.kimi.com", "https://api.kimi.ai"].map { $0 + "/coding/v1/usages" }, bearer, quem: quem, recusa: recusa)
        if let pools = j["usages"] as? [String: Any] {
            for (key, min) in [("limit_5h", 300), ("limit_7d", 10080), ("limit_month_total", 43200)] {
                guard let p = pools[key] as? [String: Any], let r = n(p["used_ratio"]), r >= 0 else { continue }
                e.janelas.append(janela(key, Swift.min(1, r) * 100, (p["reset_time"] as? String).flatMap(iso), minutos: min == 43200 ? nil : min))
            }
        }
        if e.janelas.isEmpty, let u = j["usage"] as? [String: Any], let lim = n(u["limit"]), lim > 0,
           let usado = n(u["used"]) ?? n(u["remaining"]).map({ lim - $0 }) {
            e.janelas.append(janela("limit_7d", usado / lim * 100, ((u["resetTime"] ?? u["reset_time"]) as? String).flatMap(iso), minutos: 10080))
        }
    case .minimax:
        let urls = ["https://api.minimax.io", "https://api.minimaxi.com"].flatMap { h in
            ["/v1/token_plan/remains", "/v1/api/openplatform/coding_plan/remains"].map { h + $0 }
        }
        let j = try await pedirJSON(urls, bearer, quem: quem, recusa: recusa)
        if let base = (j["base_resp"] as? [String: Any]) ?? ((j["data"] as? [String: Any])?["base_resp"] as? [String: Any]),
           let code = n(base["status_code"]), code != 0 {
            throw code == 1004 ? Falha(recusa, precisaEntrar: true) : Falha("Resposta inesperada de \(quem).")
        }
        let lista = (j["model_remains"] ?? (j["data"] as? [String: Any])?["model_remains"]) as? [[String: Any]] ?? []
        let texto = { (m: [String: Any]) -> Bool in
            let s = ((m["model_name"] as? String) ?? "").lowercased()
            return s == "general" || s.contains("minimax-m") || s.hasPrefix("m2.")
        }
        if let it = lista.first(where: texto) ?? lista.first {
            for (id, tot, resta, restaPct, ini, fim) in [("interval", "current_interval_total_count", "current_interval_usage_count", "current_interval_remaining_percent", "start_time", "end_time"),
                                                         ("weekly", "current_weekly_total_count", "current_weekly_usage_count", "current_weekly_remaining_percent", "weekly_start_time", "weekly_end_time")] {
                var pct: Double?
                if let rp = n(it[restaPct]) { pct = 100 - rp }
                else if let t = n(it[tot]), t > 0, let r = n(it[resta]) { pct = max(0, t - r) / t * 100 }
                guard let pct else { continue }
                let s = n(it[ini]).map(epoch), f = n(it[fim]).map(epoch)
                let min = s.flatMap { s in f.map { Int(($0.timeIntervalSince(s) / 60).rounded()) } }.flatMap { $0 > 0 ? $0 : nil }
                e.janelas.append(janela(id, pct, f, minutos: min ?? (id == "weekly" ? 10080 : nil)))
            }
        }
    case .openrouter:
        let j = try await pedirJSON(["https://openrouter.ai/api/v1/key"], bearer, quem: quem, recusa: recusa)
        if let d = j["data"] as? [String: Any], let lim = n(d["limit"]), lim > 0 {
            let resta = n(d["limit_remaining"]) ?? max(0, lim - (n(d["usage"]) ?? 0))
            let rot: String = switch d["limit_reset"] as? String { case "daily": "Limite · dia"; case "weekly": "Limite · semana"; case "monthly": "Limite · mês"; default: "Limite da chave" }
            e.janelas.append(janela("key", max(0, lim - resta) / lim * 100, nil, minutos: nil, rotulo: rot))
            e.creditos = String(format: "US$ %.2f de US$ %.2f restam", resta, lim)
        } else {
            let cr = try await pedirJSON(["https://openrouter.ai/api/v1/credits"], bearer, quem: quem, recusa: recusa)
            if let d = cr["data"] as? [String: Any], let tot = n(d["total_credits"]), tot > 0 {
                let usado = n(d["total_usage"]) ?? 0
                e.janelas.append(janela("credits", usado / tot * 100, nil, minutos: nil, rotulo: "Créditos"))
                e.creditos = String(format: "US$ %.2f de US$ %.2f restam", max(0, tot - usado), tot)
            }
        }
    case .amp:
        var h = bearer
        h["Content-Type"] = "application/json"
        let j = try await pedirJSON(["https://ampcode.com/api/internal?userDisplayBalanceInfo"], h,
                                    corpo: try JSONSerialization.data(withJSONObject: ["method": "userDisplayBalanceInfo", "params": [:]]), quem: quem, recusa: recusa)
        if (j["ok"] as? Bool) == false { throw Falha(recusa, precisaEntrar: true) }
        let texto = ((j["result"] as? [String: Any])?["displayText"] as? String ?? "").replacingOccurrences(of: "**", with: "").replacingOccurrences(of: ",", with: "")
        func achar(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive, .anchorsMatchLines]),
                  let m = re.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto)) else { return nil }
            return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : String(texto[Range(m.range(at: $0), in: texto)!]) }
        }
        let num = #"([0-9]+(?:\.[0-9]+)?)"#
        if let t = achar(#"^\s*Amp\s+.+?\s+Tier:\s*agent\s+usage\s+\$"# + num + #"\s+of\s+\$"# + num + #"\s+remaining\b.*?resets\s+upon\s+renewal\s+in\s+([0-9]+)\s+(days?|months?)"#),
           let resta = Double(t[0]), let lim = Double(t[1]), lim > 0, let qt = Double(t[2]) {
            let dias = t[3].lowercased().hasPrefix("month") ? qt * 30 : qt
            e.janelas.append(janela("tier", max(0, lim - resta) / lim * 100, Date().addingTimeInterval(dias * 86400), minutos: nil, rotulo: "Plano · mês"))
        }
        if let f = achar(#"^\s*Amp Free:\s*"# + num + #"\s*%\s+remaining"#), let resta = Double(f[0]) {
            e.janelas.append(janela("free", 100 - Swift.min(100, max(0, resta)), nil, minutos: 1440, rotulo: "Free · dia"))
        } else if let f = achar(#"^\s*Amp Free:\s*\$?"# + num + #"\s*/\s*\$?"# + num + #"\s+remaining"#), let resta = Double(f[0]), let lim = Double(f[1]), lim > 0 {
            e.janelas.append(janela("free", max(0, lim - resta) / lim * 100, nil, minutos: nil, rotulo: "Free"))
        }
    case .factory:
        var h = bearer
        h["Origin"] = "https://app.factory.ai"
        h["x-factory-client"] = "web-app"
        let j = try await pedirJSON(["https://api.factory.ai/api/billing/limits"], h, quem: quem, recusa: recusa)
        if (j["usesTokenRateLimitsBilling"] as? Bool) == true, let std = (j["limits"] as? [String: Any])?["standard"] as? [String: Any] {
            for (k, min) in [("fiveHour", 300), ("weekly", 10080)] {
                guard let w = std[k] as? [String: Any], let pct = n(w["usedPercent"]) else { continue }
                let r = n(w["secondsRemaining"]).flatMap { $0 > 0 ? Date().addingTimeInterval($0) : nil }
                    ?? n(w["windowEnd"]).map(epoch) ?? (w["windowEnd"] as? String).flatMap(iso)
                e.janelas.append(janela(k, pct, r, minutos: min))
            }
        } else {
            let l = try await pedirJSON(["https://api.factory.ai/api/organization/subscription/usage?useCache=true"], h, quem: quem, recusa: recusa)
            if let u = l["usage"] as? [String: Any], let s = u["standard"] as? [String: Any] {
                let pct = n(s["usedRatio"]).map { $0 * 100 }
                    ?? (n(s["userTokens"]).flatMap { a in n(s["totalAllowance"]).flatMap { t in t > 0 && t < 1e12 ? a / t * 100 : nil } })
                if let pct { e.janelas.append(janela("month", pct, n(u["endDate"]).map(epoch), minutos: nil)) }
            }
        }
    default:
        break
    }
    // A mais curta primeiro (5 horas antes da semana).
    e.janelas.sort { ($0.duracao ?? .infinity) < ($1.duracao ?? .infinity) }
    guard !e.janelas.isEmpty || e.creditos != nil else { throw Falha("\(quem) não mostrou limite para esta chave.") }
    e.lidoEm = Date()
    return e
}
