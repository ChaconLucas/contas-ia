import Foundation
import AppKit
import UserNotifications

/// Uma leitura guardada para o histórico.
struct Amostra: Codable, Hashable {
    let t: Date
    let h5: Double?
    let sem: Double?
}

let DEMO = ProcessInfo.processInfo.environment["CONTAS_IA_DEMO"] != nil
let ARQ_HISTORICO: URL = {
    let pasta = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ContasIA")
    try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    return pasta.appendingPathComponent(DEMO ? "historico-demo.json" : "historico.json")
}()
/// A última leitura de cada conta, para o app abrir já com números.
let ARQ_ULTIMA = ARQ_HISTORICO.deletingLastPathComponent().appendingPathComponent("ultima-leitura.json")

@MainActor
final class Loja: ObservableObject {
    @Published var contas: [Conta] = []
    @Published var estados: [String: Estado] = [:]
    @Published var login: LoginEmCurso?
    @Published var historico: [String: [Amostra]] = [:]
    /// Claude: id da conta que está no login padrão (nil = nenhuma das pastas; aí aparece o cartão da conta atual).
    @Published var ativaClaude: String?
    @Published var trocando: String?
    @Published var erroTroca: String?
    private var sincronizado = false
    private var jaLidas = Set<String>()
    private var falhas429: [String: Int] = [:]
    /// A última leitura boa de cada conta (o que vai para o disco).
    private var boas: [String: Estado] = [:]

    private var perfis: [String: Perfil] = [:]
    private var lidas: [String: Date] = [:]
    private var lendo = Set<String>()
    private var avisados = Set<String>()

    init() {
        if DEMO { demonstracao(); return }
        if let d = try? Data(contentsOf: ARQ_HISTORICO), let h = try? JSONDecoder().decode([String: [Amostra]].self, from: d) { historico = h }
        if let d = try? Data(contentsOf: ARQ_ULTIMA), var u = try? JSONDecoder().decode([String: Estado].self, from: d) {
            for k in u.keys { u[k]?.antigo = true }
            estados = u
            boas = u
            // Leitura guardada com menos de 5 min: não lê de novo ao abrir.
            for (k, e) in u { if let l = e.lidoEm, Date().timeIntervalSince(l) < 300 { lidas[k] = l } }
        }
        carregarContas()
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        atualizar()
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(30))
                self?.atualizar()
            }
        }
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(5))
                self?.verResets()
            }
        }
    }

    func contas(de s: Servico) -> [Conta] { contas.filter { $0.servico == s } }

    /// Claude e ChatGPT sempre; as outras IAs só quando têm conta.
    var servicosVisiveis: [Servico] { Servico.allCases.filter { s in s.sempreVisivel || contas.contains { $0.servico == s } } }

    /// Conta de chave de API cuja chave está sendo trocada (abre o formulário).
    @Published var editandoChave: Conta?

    func carregarContas() {
        var lista: [Conta] = []
        let salvas = lerContasSalvas()
        for s in Servico.allCases {
            // Copilot, Cursor e chaves de API: a lista guardada pelo app.
            guard s.acesso == .pasta else {
                for cs in salvas where cs.servico == s.rawValue { lista.append(Conta(servico: s, chave: cs.chave, nome: cs.nome, dir: nil)) }
                continue
            }
            try? FileManager.default.createDirectory(atPath: s.pasta, withIntermediateDirectories: true)
            if s == .chatgpt {
                lista.append(Conta(servico: s, chave: "principal", nome: "Principal", dir: nil))
            } else if s == .gemini {
                // O Gemini CLI deste Mac (~/.gemini), se já tiver login.
                if FileManager.default.fileExists(atPath: HOME + "/.gemini/oauth_creds.json") {
                    lista.append(Conta(servico: s, chave: "principal", nome: "Principal", dir: nil))
                }
            } else if ativaClaude == nil {
                // O login padrão ainda não tem pasta (antes da primeira troca, é a principal).
                let temPasta = FileManager.default.fileExists(atPath: s.pasta + "/principal")
                var c = Conta(servico: s, chave: temPasta ? "atual" : "principal", nome: temPasta ? "Conta atual" : "Principal", dir: nil)
                c.ativa = sincronizado
                lista.append(c)
            }
            // A principal vem sempre primeiro; as outras em ordem alfabética.
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: s.pasta)) ?? []).sorted(by: { ($0 == "principal" ? 0 : 1, $0) < ($1 == "principal" ? 0 : 1, $1) }) {
                let dir = s.pasta + "/" + n
                var isDir: ObjCBool = false
                guard !n.hasPrefix("."), FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else { continue }
                var nome = n
                if let d = FileManager.default.contents(atPath: dir + "/painel.json"),
                   let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let s = j["nome"] as? String { nome = s }
                var c = Conta(servico: s, chave: n, nome: nome, dir: dir)
                c.ativa = s == .claude && c.id == ativaClaude
                lista.append(c)
            }
        }
        if lista != contas { contas = lista }
    }

    /// Lê o uso de cada conta: a cada 5 min, espaçadas, ou ao pedir (no máximo 1x por minuto); depois de 429, cada vez mais devagar.
    func atualizar(forcar: Bool = false) {
        if DEMO { return }
        Task { await ciclo(forcar) }
    }

    private func ciclo(_ forcar: Bool) async {
        // Primeiro descobre qual conta está em uso (e guarda nela o login mais recente).
        carregarContas()
        let ativa = await sincronizarAtiva(contas)
        if ativa != ativaClaude || !sincronizado {
            ativaClaude = ativa
            sincronizado = true
            perfis = perfis.filter { !$0.key.hasPrefix("claude:") }
        }
        carregarContas()
        aplicarStatusline()
        var fila = 0
        for c in contas where !lendo.contains(c.id) {
            // A Anthropic limita quantas vezes o uso pode ser lido (e o Claude Code também lê).
            // Normal: a cada 3 min; "Atualizar": no máximo 1x por minuto; depois de 429: 3, 6, 12… até 30 min.
            let bloqueios = falhas429[c.id] ?? 0
            // Claude: a conta em uso vem da statusline (de graça); as paradas não mudam sozinhas,
            // então a Anthropic só é consultada a cada 30 min (resets, Fable). ChatGPT: a cada 5 min.
            let normal: TimeInterval = c.servico != .claude ? 295 : (c.ativa && !temStatusline ? 295 : 1795)
            let minimo: TimeInterval = bloqueios > 0 ? min(1800, 180 * pow(2, Double(bloqueios - 1)))
                : forcar ? (estados[c.id]?.erro != nil ? 30 : 60) : normal
            if let l = lidas[c.id], Date().timeIntervalSince(l) < minimo { continue }
            lendo.insert(c.id)
            lidas[c.id] = Date()
            let espera = Double(fila) * 4
            fila += 1
            Task {
                // Espaça as leituras (a Anthropic limita pedidos seguidos).
                if espera > 0 { try? await Task.sleep(for: .seconds(espera)) }
                await ler(c)
            }
        }
    }

    private func ler(_ c: Conta) async {
        if c.servico == .claude, perfis[c.id] == nil, let p = await lerPerfilClaude(c) { perfis[c.id] = p }
        var e = await lerUso(c)
        falhas429[c.id] = e.erro?.contains("429") == true ? (falhas429[c.id] ?? 0) + 1 : 0
        if let p = perfis[c.id] {
            e.email = p.email
            e.org = p.org
            e.plano = p.plano ?? e.plano
        }
        if e.erro?.contains("429") == true, c.ativa, temStatusline, let velho = estados[c.id], !velho.janelas.isEmpty {
            // A statusline cobre a conta em uso: o 429 da Anthropic não precisa aparecer.
            estados[c.id] = velho
            lendo.remove(c.id)
            jaLidas.insert(c.id)
            return
        }
        if e.erro != nil, let velho = estados[c.id], !velho.janelas.isEmpty {
            var v = velho
            v.erro = e.erro
            v.precisaEntrar = e.precisaEntrar
            v.antigo = true
            e = v
        }
        estados[c.id] = e
        lendo.remove(c.id)
        if e.erro == nil {
            guardar(c, e)
            avisarLimite(c, e)
            boas[c.id] = e
            if let d = try? JSONEncoder().encode(boas) { try? d.write(to: ARQ_ULTIMA, options: .atomic) }
        }
        jaLidas.insert(c.id)
    }

    /// Guarda uma amostra a cada 5 min (ou quando o número muda), por 30 dias.
    private func guardar(_ c: Conta, _ e: Estado) {
        let a = Amostra(t: Date(), h5: e.janelas.first?.pct, sem: e.janelas.dropFirst().first?.pct)
        var lista = historico[c.id] ?? []
        if let u = lista.last, a.t.timeIntervalSince(u.t) < 300, u.h5 == a.h5, u.sem == a.sem { return }
        lista.append(a)
        lista.removeAll { a.t.timeIntervalSince($0.t) > 30 * 86_400 }
        historico[c.id] = lista
        if let d = try? JSONEncoder().encode(historico) { try? d.write(to: ARQ_HISTORICO, options: .atomic) }
    }

    /// Avisa uma vez por janela quando passa de 80% e de 95%. Na primeira leitura só marca, sem avisar.
    private func avisarLimite(_ c: Conta, _ e: Estado) {
        for w in e.janelas.prefix(2) {
            guard let r = w.resetsAt, r > Date() else { continue }
            for limiar in [80.0, 95.0] where w.pct >= limiar {
                let k = "\(c.id):\(w.id):\(Int(r.timeIntervalSince1970 / 600)):\(Int(limiar))"
                if avisados.insert(k).inserted, jaLidas.contains(c.id) {
                    avisar("\(c.servico.nome) · \(c.nome): \(Int(w.pct.rounded()))% \(w.rotulo == "5 horas" ? "das 5 horas" : "da semana")",
                           limiar >= 95 ? "Quase no fim. Reseta \(hora(r))." : "Passou de 80%. Reseta \(hora(r)).")
                }
            }
        }
    }

    /// Consumo por dia: quanto o % da semana subiu em cada dia (as quedas do reset não contam).
    func consumoPorDia(_ c: Conta, dias: Int = 7) -> [(dia: Date, pct: Double)] {
        let cal = Calendar.current
        let hoje = cal.startOfDay(for: Date())
        var porDia: [Date: Double] = [:]
        let lista = (historico[c.id] ?? []).filter { $0.sem != nil }
        for (a, b) in zip(lista, lista.dropFirst()) {
            guard let x = a.sem, let y = b.sem, y > x else { continue }
            porDia[cal.startOfDay(for: b.t), default: 0] += y - x
        }
        return (0..<dias).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: hoje) }.map { ($0, porDia[$0] ?? 0) }
    }

    var temHistorico: Bool { historico.values.contains { $0.count > 1 } }

    // MARK: - Demonstração (CONTAS_IA_DEMO=1): dados falsos, para prints

    private func demonstracao() {
        let agora = Date()
        func j(_ id: String, _ rot: String, _ p: Double, _ h: Double, _ dur: Double, _ nc: Bool = false) -> Janela {
            Janela(id: id, rotulo: rot, pct: p, resetsAt: nc ? nil : agora.addingTimeInterval(h * 3600), naoComecou: nc, duracao: dur)
        }
        let c = [Conta(servico: .claude, chave: "principal", nome: "Principal", dir: nil),
                 Conta(servico: .claude, chave: "trabalho", nome: "Trabalho", dir: "/demo"),
                 Conta(servico: .claude, chave: "reserva", nome: "Reserva", dir: "/demo"),
                 Conta(servico: .chatgpt, chave: "principal", nome: "Principal", dir: nil),
                 Conta(servico: .chatgpt, chave: "pessoal", nome: "Pessoal", dir: "/demo")]
        contas = c
        let fable = ResetLimite(id: "f", nome: "Reset do Fable", restantes: 1, total: 1, ate: agora.addingTimeInterval(90 * 86_400), usavelAgora: true, tipo: "fable")
        let full = ResetLimite(id: "u", nome: "Reset completo (5h + semana)", restantes: 0, total: 1, ate: agora.addingTimeInterval(6 * 86_400), usavelAgora: false, tipo: "full")
        var e = Estado(email: "voce@exemplo.com", plano: "max", tier: "default_claude_max_5x",
                       janelas: [j("s", "5 horas", 82, 2.3, 18_000), j("w", "Semana", 71, 70, 604_800), j("f", "Semana · Fable", 12, 70, 604_800)])
        e.resets = [full, fable]; e.lidoEm = agora; estados[c[0].id] = e
        e = Estado(email: "trabalho@exemplo.com", plano: "team", tier: "default_claude_max_5x",
                   janelas: [j("s", "5 horas", 0, 0, 18_000, true), j("w", "Semana", 100, 30, 604_800), j("f", "Semana · Fable", 50, 30, 604_800)])
        e.resets = [full, fable]; e.lidoEm = agora; estados[c[1].id] = e
        e = Estado(email: "reserva@exemplo.com", plano: "pro", janelas: [j("s", "5 horas", 34, 3.1, 18_000), j("w", "Semana", 22, 140, 604_800)])
        e.lidoEm = agora; estados[c[2].id] = e
        e = Estado(email: "voce@exemplo.com", plano: "plus", janelas: [j("p", "5 horas", 18, 4, 18_000), j("q", "Semana", 9, 120, 604_800)])
        e.resetsDisponiveis = 2; e.resetsUsaveis = 0; e.lidoEm = agora; estados[c[3].id] = e
        e = Estado(email: "pessoal@exemplo.com", plano: "pro", janelas: [j("p", "5 horas", 0, 5, 18_000, true), j("q", "Semana", 0, 168, 604_800, true)])
        e.lidoEm = agora; estados[c[4].id] = e
        let dias: [[Double]] = [[9, 14, 6, 11, 18, 7, 6], [20, 25, 15, 30, 10, 0, 0], [3, 0, 5, 4, 2, 6, 2], [1, 2, 0, 3, 1, 1, 1], [0, 0, 0, 0, 0, 0, 0]]
        for (i, conta) in c.enumerated() {
            var soma = 0.0
            historico[conta.id] = dias[i].enumerated().flatMap { k, v -> [Amostra] in
                let t = Calendar.current.date(byAdding: .day, value: k - 6, to: agora)!
                defer { soma += v }
                return [Amostra(t: t.addingTimeInterval(-3600), h5: nil, sem: soma), Amostra(t: t, h5: nil, sem: soma + v)]
            }
        }
    }

    var ultimaLeitura: Date? { estados.values.compactMap(\.lidoEm).max() }

    /// A conta com mais folga agora (menor entre o 5h e a semana), fora as esgotadas.
    func melhor(_ s: Servico, agora: Date = Date()) -> Conta? {
        contas(de: s).filter { c in
            guard let e = estados[c.id], !e.janelas.isEmpty, e.erro == nil || e.antigo else { return false }
            return !e.esgotada(em: agora)
        }.min { folga($0, agora) < folga($1, agora) }
    }

    private func folga(_ c: Conta, _ agora: Date) -> Double {
        (estados[c.id]?.janelas.prefix(2) ?? []).map { ($0.resetsAt ?? .distantFuture) <= agora ? 0 : $0.pct }.max() ?? 100
    }

    private func verResets() {
        var algum = false
        for c in contas {
            for w in estados[c.id]?.janelas ?? [] where w.pct > 0 {
                guard let r = w.resetsAt, r <= Date() else { continue }
                if avisados.insert("\(c.id):\(w.id):\(r.timeIntervalSince1970)").inserted {
                    algum = true
                    avisar("Resetou: \(c.servico.nome) · \(c.nome)", "\(w.rotulo) voltou a 0%.")
                }
            }
        }
        if algum {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                self?.atualizar(forcar: true)
            }
        }
    }

    private func avisar(_ titulo: String, _ texto: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let c = UNMutableNotificationContent()
        c.title = titulo
        c.body = texto
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // MARK: - Contas

    func adicionar(nome: String, servico: Servico) {
        let base = nome.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        guard !base.isEmpty, base != "principal" else { return }
        var chave = String(base.prefix(30)), n = 2
        while FileManager.default.fileExists(atPath: servico.pasta + "/" + chave) { chave = "\(base.prefix(27))-\(n)"; n += 1 }
        let dir = servico.pasta + "/" + chave
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: ["nome": String(nome.prefix(40))]) {
            FileManager.default.createFile(atPath: dir + "/painel.json", contents: d)
        }
        if servico == .gemini { prepararPastaGemini(dir) }
        carregarContas()
        if let c = contas.first(where: { $0.servico == servico && $0.chave == chave }) { entrar(c) }
    }

    // MARK: - Contas sem pasta (Copilot, Cursor, chaves de API)

    private func salvar(_ servico: Servico, chave: String, nome: String) {
        var l = lerContasSalvas().filter { !($0.servico == servico.rawValue && $0.chave == chave) }
        l.append(ContaSalva(servico: servico.rawValue, chave: chave, nome: String(nome.prefix(40))))
        gravarContasSalvas(l)
        carregarContas()
        lidas["\(servico.rawValue):\(chave)"] = nil
        atualizar(forcar: true)
    }

    /// Conta de chave de API: a chave vai para as Chaves do Mac; a lista só guarda o nome.
    func adicionarChave(servico: Servico, nome: String, chaveAPI: String) {
        let base = nome.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let usadas = Set(lerContasSalvas().filter { $0.servico == servico.rawValue }.map(\.chave))
        var chave = base.isEmpty ? "conta" : String(base.prefix(30)), n = 2
        while usadas.contains(chave) { chave = "\(base.prefix(27))-\(n)"; n += 1 }
        ChavesAPI.gravar("\(servico.rawValue):\(chave)", chaveAPI.trimmingCharacters(in: .whitespacesAndNewlines))
        salvar(servico, chave: chave, nome: nome)
    }

    func trocarChave(_ c: Conta, para chaveAPI: String) {
        ChavesAPI.gravar(c.id, chaveAPI.trimmingCharacters(in: .whitespacesAndNewlines))
        estados[c.id]?.erro = nil
        lidas[c.id] = nil
        atualizar(forcar: true)
    }

    func adicionarCopilot(login: String, nome: String) { salvar(.copilot, chave: login, nome: nome.isEmpty ? login : nome) }

    func adicionarCursor() { salvar(.cursor, chave: "cursor", nome: "Cursor deste Mac") }

    /// Login de uma conta nova (ou de novo) no GitHub CLI. O gh deixa a conta nova como a ativa dele:
    /// no fim, o app volta para a que estava, para não mudar o gh de quem já usa.
    func entrarGitHub(nome: String) {
        Task {
            let antes = await contasGitHub()
            let ativaAntes = antes.first(where: { $0.ativa })?.login
            login?.cancelar()
            let l = LoginEmCurso(conta: Conta(servico: .copilot, chave: "novo", nome: nome.isEmpty ? "GitHub" : nome, dir: nil))
            login = l
            l.iniciar { [weak self] ok in
                guard let self else { return }
                Task {
                    let depois = await contasGitHub()
                    let novos = depois.map(\.login).filter { n in !antes.contains { $0.login == n } }
                    let alvo = novos.first ?? depois.first(where: { $0.ativa })?.login
                    if let a = ativaAntes, depois.first(where: { $0.ativa })?.login != a, let GH {
                        _ = await rodar(GH, ["auth", "switch", "-h", "github.com", "-u", a])
                    }
                    if ok, let alvo {
                        self.adicionarCopilot(login: alvo, nome: nome.isEmpty ? alvo : nome)
                        try? await Task.sleep(for: .seconds(1.2))
                        if self.login === l { self.login = nil }
                    }
                }
            }
        }
    }

    /// Gemini: o login acontece no Terminal (o CLI abre o navegador). O app espera o arquivo do login aparecer.
    private func esperarLoginGemini(_ c: Conta) {
        let arq = c.arquivoGemini
        let antes = (try? FileManager.default.attributesOfItem(atPath: arq))?[.modificationDate] as? Date
        Task { [weak self] in
            for _ in 0..<200 {
                try? await Task.sleep(for: .seconds(3))
                let agora = (try? FileManager.default.attributesOfItem(atPath: arq))?[.modificationDate] as? Date
                if let agora, agora != antes {
                    self?.lidas[c.id] = nil
                    self?.atualizar(forcar: true)
                    self?.avisar("Gemini: \(c.nome) conectada", "Pode fechar o Terminal.")
                    return
                }
            }
        }
    }

    /// Há leitura recente da statusline (o Claude Code mandou o uso nos últimos 30 min)?
    @Published var temStatusline = false
    private var trocouEm: Date?

    /// Põe os números da statusline na conta em uso, se forem mais novos que a última leitura.
    private func aplicarStatusline() {
        guard let st = lerStatusline() else { temStatusline = false; return }
        temStatusline = Date().timeIntervalSince(st.em) < 1800
        // Logo depois de trocar, sessões abertas ainda podem mandar o uso da conta antiga.
        if let t = trocouEm, st.em < t.addingTimeInterval(90) { return }
        guard let c = contas.first(where: { $0.servico == .claude && $0.ativa }) else { return }
        var e = estados[c.id] ?? Estado()
        guard st.em > (e.lidoEm ?? .distantPast) else { return }
        let extras = e.janelas.filter { !["session", "weekly_all", "five_hour", "seven_day"].contains($0.id) }
        e.janelas = st.janelas + extras
        e.lidoEm = st.em
        if e.erro?.contains("429") == true { e.erro = nil }
        e.antigo = false
        estados[c.id] = e
        boas[c.id] = e
        guardar(c, e)
        avisarLimite(c, e)
    }

    func ligarStatusline() {
        do { try instalarStatusline() } catch { erroTroca = "Não consegui ligar a statusline: \(error.localizedDescription)" }
    }

    /// Põe a conta no login padrão: todos os Terminais passam a usar ela (o mesmo que o /login).
    func trocar(para c: Conta) async {
        guard c.servico == .claude, c.extra, !c.ativa, trocando == nil else { return }
        trocando = c.id
        defer { trocando = nil }
        do {
            try await trocarClaude(para: c, contas: contas)
            trocouEm = Date()
            lidas = [:]
            sincronizado = false
            await ciclo(true)
            avisar("Claude: agora usando \(c.nome)", "Os Terminais passam a usar esta conta.")
        } catch let f as Falha {
            erroTroca = f.msg
        } catch {
            erroTroca = error.localizedDescription
        }
    }

    func entrar(_ c: Conta) {
        switch c.servico.acesso {
        case .github: entrarGitHub(nome: c.nome); return
        case .chave: editandoChave = c; return
        case .app:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Cursor.app"))
            return
        case .pasta where c.servico == .gemini:
            abrirFerramenta(c)
            esperarLoginGemini(c)
            return
        case .pasta: break
        }
        login?.cancelar()
        let l = LoginEmCurso(conta: c)
        login = l
        l.iniciar { [weak self] ok in
            guard let self else { return }
            self.perfis[c.id] = nil
            self.lidas[c.id] = nil
            self.atualizar(forcar: true)
            if ok {
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if self.login === l { self.login = nil }
                }
            }
        }
    }

    func remover(_ c: Conta) async {
        if c.servico.acesso != .pasta {
            gravarContasSalvas(lerContasSalvas().filter { !($0.servico == c.servico.rawValue && $0.chave == c.chave) })
            if c.servico.acesso == .chave { ChavesAPI.gravar(c.id, nil) }
            estados[c.id] = nil
            lidas[c.id] = nil
            carregarContas()
            return
        }
        guard let dir = c.dir else { return }
        if let (exe, args) = c.comandoSair { _ = await rodar(exe, args, env: c.ambiente) }
        if c.servico == .claude {
            _ = await rodar("/usr/bin/security", ["delete-generic-password", "-a", USUARIO, "-s", c.itemDasChaves])
        }
        try? FileManager.default.removeItem(atPath: dir)
        estados[c.id] = nil
        perfis[c.id] = nil
        lidas[c.id] = nil
        carregarContas()
    }

    /// Barra de menus: o 5h da principal de cada um.
    var rotuloBarra: String {
        let partes = [Servico.claude, .chatgpt].compactMap { s -> String? in
            guard let p = estados["\(s.rawValue):principal"]?.pct5h() else { return nil }
            return "\(s == .claude ? "C" : "G") \(Int(p.rounded()))%"
        }
        return partes.isEmpty ? "IA" : partes.joined(separator: " · ")
    }
}

/// O login oficial (`claude auth login` / `codex login`) rodando por baixo: abre o navegador e espera você terminar.
@MainActor
final class LoginEmCurso: ObservableObject, Identifiable {
    let id = UUID()
    let conta: Conta
    @Published var url: URL?
    @Published var acabou = false
    @Published var deuCerto = false
    @Published var mensagem = "Abrindo o navegador…"
    @Published var detalhe = ""
    /// GitHub: o código de uso único que vai na página do GitHub.
    @Published var codigo: String?

    private let processo = Process()
    private let entrada = Pipe()
    private var texto = ""

    init(conta: Conta) { self.conta = conta }

    func iniciar(aoTerminar: @escaping @MainActor (Bool) -> Void) {
        guard let (exe, args) = conta.comandoEntrar else {
            acabou = true
            mensagem = "Não achei o \(conta.servico.ferramenta) instalado neste Mac."
            return
        }
        processo.executableURL = URL(fileURLWithPath: exe)
        processo.arguments = args
        processo.environment = ambienteLimpo(conta.ambiente)
        let saida = Pipe()
        processo.standardOutput = saida
        processo.standardError = saida
        processo.standardInput = entrada
        saida.fileHandleForReading.readabilityHandler = { [weak self] h in
            let s = String(decoding: h.availableData, as: UTF8.self)
            guard !s.isEmpty else { return }
            Task { @MainActor in self?.receber(s) }
        }
        processo.terminationHandler = { [weak self] p in
            let ok = p.terminationStatus == 0
            saida.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                guard let self else { return }
                self.acabou = true
                self.deuCerto = ok
                self.mensagem = ok ? "Pronto! Conta conectada." : "O login não terminou."
                aoTerminar(ok)
            }
        }
        do { try processo.run() } catch {
            acabou = true
            mensagem = "Não consegui abrir o \(conta.servico.ferramenta)."
        }
    }

    private func receber(_ s: String) {
        texto += s
        if codigo == nil, let r = texto.range(of: #"[A-Z0-9]{4}-[A-Z0-9]{4}"#, options: .regularExpression) {
            let c = String(texto[r])
            codigo = c
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(c, forType: .string)
        }
        if url == nil, let r = texto.range(of: #"https://[^\s]+"#, options: .regularExpression) {
            url = URL(string: String(texto[r]))
            mensagem = "Termine o login no navegador. Esta janela fecha sozinha."
            // O gh não abre o navegador sozinho quando roda sem Terminal: o app abre.
            if conta.servico == .copilot, let url {
                mensagem = "Cole o código na página do GitHub (já está copiado) e autorize."
                NSWorkspace.shared.open(url)
            }
        }
        let linhas = texto.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        detalhe = linhas.last ?? ""
    }

    func enviar(codigo: String) {
        let c = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty else { return }
        entrada.fileHandleForWriting.write(Data((c + "\n").utf8))
        mensagem = "Conferindo o código…"
    }

    func cancelar() { if processo.isRunning { processo.terminate() } }
}
