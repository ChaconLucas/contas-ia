import SwiftUI
import AppKit
import Charts

// MARK: - Paleta

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}
enum Cor {
    static let fundo = Color(hex: 0x0E0C12)
    static let cartao = Color.white.opacity(0.045)
    static let borda = Color.white.opacity(0.08)
    static let livre = Color(hex: 0x3DD68C)
    static let alerta = Color(hex: 0xF5B342)
    static let perigo = Color(hex: 0xF2545B)
    static func de(_ s: Servico) -> Color {
        switch s {
        case .claude: Color(hex: 0xD97757)
        case .chatgpt: Color(hex: 0x10A37F)
        case .gemini: Color(hex: 0x4F8DF7)
        case .copilot: Color(hex: 0xA371F7)
        case .cursor: Color(hex: 0xC9C9D1)
        case .zai: Color(hex: 0x3B82F6)
        case .kimi: Color(hex: 0x22B8CF)
        case .minimax: Color(hex: 0xF43F5E)
        case .openrouter: Color(hex: 0x6366F1)
        case .amp: Color(hex: 0xF34E3F)
        case .factory: Color(hex: 0xF97316)
        }
    }
    static func uso(_ p: Double, _ s: Servico) -> Color { p >= 100 ? perigo : p >= 80 ? alerta : de(s) }
}

@main
struct ContasIAApp: App {
    @StateObject private var loja = Loja()

    var body: some Scene {
        Window("Limites das contas", id: "painel") {
            Painel()
                .environmentObject(loja)
                .frame(minWidth: 700, minHeight: 520)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 760)

        MenuBarExtra {
            MenuRapido().environmentObject(loja).preferredColorScheme(.dark)
        } label: {
            Text(loja.rotuloBarra)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Janela

struct Painel: View {
    @EnvironmentObject var loja: Loja
    @State private var novaConta: Servico?

    var body: some View {
        GeometryReader { g in
            let colunas = max(1, Int((g.size.width - 56 + 14) / (300 + 14)))
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(alignment: .leading, spacing: 30) {
                        cabecalho(ctx.date)
                        HStack(spacing: 14) {
                            ForEach([Servico.claude, .chatgpt]) { Destaque(servico: $0, agora: ctx.date) }
                        }
                        ForEach(loja.servicosVisiveis) { s in
                            Secao(servico: s, agora: ctx.date, colunas: colunas) { novaConta = s }
                        }
                        Text(DEMO ? "Modo demonstração: dados de exemplo." : "Os números vêm de cada IA (o mesmo que o Claude Code, o Codex e as outras ferramentas mostram). Logins e chaves ficam neste Mac e só vão para a própria IA.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 28)
                }
            }
        }
        .background(fundo)
        .alert("Não deu para trocar", isPresented: Binding(get: { loja.erroTroca != nil }, set: { if !$0 { loja.erroTroca = nil } })) {
            Button("OK") { loja.erroTroca = nil }
        } message: { Text(loja.erroTroca ?? "") }
        .sheet(item: $novaConta) { s in NovaConta(servico: s) }
        .sheet(item: $loja.editandoChave) { c in TrocarChave(conta: c) }
        .sheet(item: $loja.login) { l in TelaLogin(login: l) }
    }

    private var fundo: some View {
        ZStack {
            Cor.fundo
            RadialGradient(colors: [Cor.de(.claude).opacity(0.13), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Cor.de(.chatgpt).opacity(0.10), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 560)
        }
        .ignoresSafeArea()
    }

    private func cabecalho(_ agora: Date) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Limites das contas").font(.system(size: 28, weight: .bold, design: .rounded))
                HStack(spacing: 6) {
                    Circle().fill(Cor.livre).frame(width: 7, height: 7)
                    Text(loja.ultimaLeitura.map { "ao vivo · lido há \(curto(agora.timeIntervalSince($0)))" } ?? "lendo…")
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
            Button { loja.atualizar(forcar: true) } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
            }
            .buttonStyle(.plain).background(Cor.cartao, in: Circle()).overlay(Circle().strokeBorder(Cor.borda))
            .help("Ler agora")
            if !loja.temStatusline && !DEMO {
                Button { loja.ligarStatusline() } label: { Label("Ler ao vivo pelo Claude Code", systemImage: "bolt.fill") }
                    .controlSize(.regular)
                    .help("Liga a statusline do app: a conta em uso passa a ser lida a cada mensagem do Claude Code, sem pedir à Anthropic (que limita essas leituras). A statusline que você já tem continua funcionando.")
            }
            Menu {
                ForEach([Servico.claude, .chatgpt]) { s in Button("Conta do \(s.nome)") { novaConta = s } }
                Divider()
                Section("Outras IAs") {
                    ForEach(Servico.allCases.filter { !$0.sempreVisivel }) { s in
                        Button { novaConta = s } label: { Label(s.nome, systemImage: Simbolo.icone(s)) }
                    }
                }
            } label: {
                Label("Conta", systemImage: "plus").font(.system(size: 13, weight: .semibold))
            }
            .menuStyle(.button).buttonStyle(.borderedProminent).tint(.white.opacity(0.14)).fixedSize()
        }
    }
}

/// "Use agora": a conta com mais folga de cada serviço.
struct Destaque: View {
    @EnvironmentObject var loja: Loja
    let servico: Servico
    let agora: Date
    @State private var trocar: Conta?

    var body: some View {
        let cor = Cor.de(servico)
        let melhor = loja.melhor(servico, agora: agora)
        let contas = loja.contas(de: servico)
        let lidas = contas.compactMap { loja.estados[$0.id] }.filter { !$0.janelas.isEmpty }
        HStack(spacing: 14) {
            Simbolo(servico: servico, tamanho: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(servico.nome) · use agora").font(.caption.weight(.semibold)).foregroundStyle(cor).textCase(.uppercase).tracking(0.6)
                if let m = melhor, let e = loja.estados[m.id] {
                    HStack(spacing: 10) {
                        Text(m.nome).font(.system(size: 22, weight: .bold, design: .rounded))
                        if m.ativa {
                            Text("em uso").font(.caption.weight(.semibold)).foregroundStyle(cor)
                        } else if servico == .claude && m.extra {
                            Button("Trocar para ela") { trocar = m }.controlSize(.small).disabled(loja.trocando != nil)
                        }
                    }
                    Text(e.janelas.prefix(2).map { "\(Int(pctAgora($0, agora).rounded()))% \($0.rotulo == "5 horas" ? "das 5h" : "da semana")" }.joined(separator: " · "))
                        .font(.callout).foregroundStyle(.secondary)
                } else if lidas.isEmpty {
                    Text(contas.allSatisfy { loja.estados[$0.id]?.precisaEntrar == true } ? "Nenhuma conta conectada" : "Lendo…")
                        .font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                } else {
                    Text("Todas esgotadas").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Cor.perigo)
                    if let volta = lidas.compactMap({ $0.voltaEm(agora) }).min() {
                        Text("a primeira volta em \(falta(volta.timeIntervalSince(agora))) · \(hora(volta))").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [cor.opacity(0.16), cor.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(cor.opacity(0.28)))
        .confirmationDialog("Usar a conta \(trocar?.nome ?? "") em todos os Terminais?",
                            isPresented: Binding(get: { trocar != nil }, set: { if !$0 { trocar = nil } }),
                            titleVisibility: .visible, presenting: trocar) { c in
            Button("Trocar para \(c.nome)") { Task { await loja.trocar(para: c) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Faz o mesmo que o /login: o Claude Code de todos os Terminais passa a usar esta conta. A atual fica guardada para voltar.")
        }
    }
}

/// Quanto da semana cada conta gastou por dia (últimos 7 dias), a partir do histórico guardado.
struct ConsumoPorDia: View {
    @EnvironmentObject var loja: Loja
    let servico: Servico

    var body: some View {
        let contas = loja.contas(de: servico).filter { (loja.historico[$0.id]?.count ?? 0) > 1 }
        let linhas = contas.flatMap { c in loja.consumoPorDia(c).map { (conta: c.nome, dia: $0.dia, pct: $0.pct) } }
        if !contas.isEmpty, linhas.contains(where: { $0.pct > 0 }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("CONSUMO DA SEMANA POR DIA").font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.tertiary)
                    Spacer()
                    Text("% do limite semanal gasto em cada dia").font(.caption2).foregroundStyle(.tertiary)
                }
                Chart(linhas, id: \.dia) { l in
                    BarMark(x: .value("Dia", l.dia, unit: .day), y: .value("%", l.pct))
                        .foregroundStyle(by: .value("Conta", l.conta))
                        .position(by: .value("Conta", l.conta))
                        .cornerRadius(3)
                }
                .chartForegroundStyleScale(range: tons(Cor.de(servico), contas.count))
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) } }
                .chartYAxis { AxisMarks { v in AxisGridLine().foregroundStyle(.white.opacity(0.06)); AxisValueLabel { Text(v.as(Double.self).map { $0 < 10 && $0.rounded() != $0 ? String(format: "%.1f%%", $0) : "\(Int($0))%" } ?? "") } } }
                .frame(height: 150)
            }
            .padding(16)
            .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Cor.borda))
        }
    }

    private func tons(_ base: Color, _ n: Int) -> [Color] {
        (0..<max(1, n)).map { i in base.opacity(1 - Double(i) / Double(max(2, n)) * 0.75) }
    }
}

struct Secao: View {
    @EnvironmentObject var loja: Loja
    let servico: Servico
    let agora: Date
    let colunas: Int
    let adicionar: () -> Void

    var body: some View {
        let contas = loja.contas(de: servico)
        let esgotadas = contas.filter { loja.estados[$0.id]?.esgotada(em: agora) == true }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(servico.nome).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(servico.acesso == .chave ? "por chave de API" : "pelo \(servico.ferramenta)").font(.callout).foregroundStyle(.tertiary)
                Text("\(contas.count) \(contas.count == 1 ? "conta" : "contas")" + (esgotadas > 0 ? " · \(esgotadas) esgotada\(esgotadas > 1 ? "s" : "")" : ""))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(action: adicionar) { Label("Adicionar", systemImage: "plus") }
                    .buttonStyle(.plain).font(.callout.weight(.medium)).foregroundStyle(Cor.de(servico))
            }
            .padding(.leading, 2)
            .overlay(alignment: .leading) {
                Capsule().fill(Cor.de(servico)).frame(width: 4, height: 20).offset(x: -12)
            }
            // Grade fixa (não "lazy"): redesenhar a cada segundo não mexe na rolagem.
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                ForEach(Array(stride(from: 0, to: contas.count, by: colunas)), id: \.self) { i in
                    GridRow(alignment: .top) {
                        ForEach(i..<i + colunas, id: \.self) { k in
                            if k < contas.count {
                                Cartao(conta: contas[k], estado: loja.estados[contas[k].id], agora: agora)
                            } else {
                                Color.clear.frame(height: 1)
                            }
                        }
                    }
                }
            }
            if servico.sempreVisivel { ConsumoPorDia(servico: servico) }
        }
    }
}

// MARK: - Cartão de uma conta

struct Cartao: View {
    @EnvironmentObject var loja: Loja
    let conta: Conta
    let estado: Estado?
    let agora: Date
    @State private var confirmando = false
    @State private var usando: ResetLimite?
    @State private var trocando = false

    var body: some View {
        let cor = Cor.de(conta.servico)
        let esgotada = estado?.esgotada(em: agora) == true
        VStack(alignment: .leading, spacing: 0) {
            cabecalho(cor).padding(.bottom, 18)

            if let e = estado, !e.janelas.isEmpty {
                VStack(spacing: 16) {
                    ForEach(e.janelas.prefix(2)) { BarraUso(janela: $0, servico: conta.servico, agora: agora) }
                }
                let extras = Array(e.janelas.dropFirst(2))
                if !extras.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(extras) { MiniJanela(janela: $0, servico: conta.servico, agora: agora) }
                    }
                    .padding(.top, 14)
                }
            } else if estado == nil {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }.frame(height: 110)
            }

            Spacer(minLength: 0)
            rodape(cor)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(esgotada ? Cor.perigo.opacity(0.05) : Cor.cartao, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(esgotada ? Cor.perigo.opacity(0.3) : Cor.borda))
        .confirmationDialog("Usar a conta \(conta.nome) em todos os Terminais?", isPresented: $trocando, titleVisibility: .visible) {
            Button("Trocar para \(conta.nome)") { Task { await loja.trocar(para: conta) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Faz o mesmo que o /login: o Claude Code de todos os Terminais (e do VS Code) passa a usar esta conta. A conta atual fica guardada aqui para você voltar com um clique.")
        }
        .confirmationDialog("Sair da conta \(conta.nome) do \(conta.servico.nome) e tirar do app?", isPresented: $confirmando) {
            Button("Sair e remover", role: .destructive) { Task { await loja.remover(conta) } }
        }
        .confirmationDialog("Usar o \(usando?.nome ?? "reset") da conta \(conta.nome)?",
                            isPresented: Binding(get: { usando != nil }, set: { if !$0 { usando = nil } }),
                            titleVisibility: .visible, presenting: usando) { r in
            Button("Abrir o Claude Code e usar") { abrirFerramenta(conta, comando: "/limit-reset" + (r.tipo.map { " " + $0 } ?? "")) }
            Button("Cancelar", role: .cancel) {}
        } message: { r in
            Text("Abre o Claude Code desta conta com o /limit-reset. Ele mostra o que o reset devolve e pede uma última confirmação antes de gastar (\(r.restantes) de \(r.total)).")
        }
    }

    // Nome, plano e estado numa linha; e-mail embaixo.
    private func cabecalho(_ cor: Color) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Avatar(nome: conta.nome, cor: cor)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(conta.nome).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let e = estado, !e.janelas.isEmpty { StatusPilula(estado: e, agora: agora) }
                }
                HStack(spacing: 6) {
                    Text(estado?.email ?? (estado?.precisaEntrar == true ? "sem login" : " "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    if let p = estado?.plano {
                        Text(p.uppercased() + nivel(estado?.tier))
                            .font(.system(size: 9, weight: .bold)).tracking(0.5).foregroundStyle(.tertiary)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .overlay(Capsule().strokeBorder(Cor.borda))
                            .fixedSize()
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
            if conta.servico == .claude {
                if conta.ativa {
                    Text("Em uso").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(cor, in: Capsule())
                        .fixedSize()
                        .help("É a conta que o Claude Code usa em todos os Terminais agora.")
                } else if conta.extra, estado?.precisaEntrar != true {
                    Button { trocando = true } label: {
                        if loja.trocando == conta.id { ProgressView().controlSize(.mini) } else { Text("Trocar") }
                    }
                    .controlSize(.small).disabled(loja.trocando != nil).fixedSize()
                    .help("Usar esta conta em todos os Terminais (o mesmo que o /login).")
                }
            }
            menu
        }
    }

    @ViewBuilder private func rodape(_ cor: Color) -> some View {
        let e = estado
        let disponiveis = (e?.resets ?? []).filter { $0.restantes > 0 }
        let guardados = e?.resetsDisponiveis ?? 0
        let temAlgo = e?.erro != nil || !disponiveis.isEmpty || guardados > 0 || e?.creditos != nil || e?.precisaEntrar == true
        if temAlgo {
            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(Cor.borda).frame(height: 1).padding(.bottom, 2)
                if let e, let erro = e.erro {
                    Label(erro + (e.antigo ? " Mostrando a última leitura." : ""), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Cor.alerta).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(disponiveis) { r in
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.counterclockwise.circle.fill").font(.system(size: 17)).foregroundStyle(Cor.livre)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.nome + (r.restantes > 1 ? " ×\(r.restantes)" : "")).font(.callout.weight(.medium)).lineLimit(1)
                            Text((r.usavelAgora ? "disponível" : "ainda não dá para usar") + (r.ate.map { " · até \(dataCurta($0))" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if r.usavelAgora && conta.servico == .claude {
                            Button("Usar") { usando = r }
                                .buttonStyle(.borderedProminent).tint(Cor.livre.opacity(0.85)).controlSize(.small)
                        }
                    }
                }
                if guardados > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.counterclockwise.circle.fill").font(.system(size: 17)).foregroundStyle(Cor.livre)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(guardados == 1 ? "1 reset guardado" : "\(guardados) resets guardados").font(.callout.weight(.medium))
                            Text((e?.resetsUsaveis ?? 0) > 0 ? "dá para usar agora no ChatGPT ou no Codex" : "para quando bater o limite")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                if let c = e?.creditos {
                    Label(c, systemImage: "plus.circle").font(.caption).foregroundStyle(.secondary)
                }
                if e?.precisaEntrar == true {
                    Button { loja.entrar(conta) } label: {
                        Text(conta.servico.acesso == .chave ? "Colar a chave de novo" : conta.servico.acesso == .app ? "Abrir o Cursor" : "Entrar no \(conta.servico.nome)")
                            .frame(maxWidth: .infinity)
                    }
                        .buttonStyle(.borderedProminent).tint(cor).controlSize(.large)
                }
            }
            .padding(.top, 18)
        }
    }

    private var menu: some View {
        Menu {
            if conta.servico == .claude && conta.extra && !conta.ativa {
                Button("Usar esta conta em todos os Terminais…") { trocando = true }
            }
            if conta.servico.acesso == .pasta {
                Button("Abrir o \(conta.servico.ferramenta) nesta conta") { abrirFerramenta(conta) }
                Divider()
            }
            switch conta.servico.acesso {
            case .pasta:
                Button(conta.extra ? "Entrar de novo" : "Entrar") { loja.entrar(conta) }
                    .disabled(!conta.extra && estado?.precisaEntrar != true)
            case .github: Button("Entrar de novo no GitHub") { loja.entrar(conta) }
            case .chave: Button("Trocar a chave…") { loja.entrar(conta) }
            case .app: Button("Abrir o Cursor") { loja.entrar(conta) }
            }
            if let email = estado?.email {
                Button("Copiar e-mail") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(email, forType: .string)
                }
            }
            if conta.removivel {
                Divider()
                Button("Remover…", role: .destructive) { confirmando = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 26, height: 26).background(.white.opacity(0.06), in: Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private func nivel(_ t: String?) -> String {
        guard let t else { return "" }
        return t.contains("20x") ? " 20x" : t.contains("5x") ? " 5x" : ""
    }
}

/// Estado curto no canto do cartão (a hora de volta fica na própria barra).
struct StatusPilula: View {
    let estado: Estado
    let agora: Date

    var body: some View {
        let maior = estado.janelas.prefix(2).map { pctAgora($0, agora) }.max() ?? 0
        let (cor, texto): (Color, String) = {
            if estado.esgotada(em: agora) { return estado.temResetUsavel ? (Cor.alerta, "Tem reset") : (Cor.perigo, "Esgotada") }
            if maior >= 80 { return (Cor.alerta, "Perto do limite") }
            return (Cor.livre, "Livre")
        }()
        HStack(spacing: 5) {
            Circle().fill(cor).frame(width: 6, height: 6)
            Text(texto).font(.system(size: 11, weight: .semibold)).foregroundStyle(cor)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(cor.opacity(0.12), in: Capsule())
        .fixedSize()
    }
}

/// Uma janela de limite: nome, %, barra (com a "sombra" do ritmo) e quando reseta.
struct BarraUso: View {
    let janela: Janela
    let servico: Servico
    let agora: Date

    var body: some View {
        let pct = pctAgora(janela, agora)
        let cor = Cor.uso(pct, servico)
        let previsto = projecao(janela, agora)
        let r = ritmo(janela, agora)
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(janela.rotulo).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                (Text("\(Int(pct.rounded()))").font(.system(size: 22, weight: .bold, design: .rounded))
                 + Text("%").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(.secondary))
                    .monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.07))
                    if let p = previsto, p > pct {
                        Capsule().fill(cor.opacity(0.22)).frame(width: g.size.width * min(1, p / 100))
                    }
                    Capsule().fill(cor).frame(width: pct > 0 ? max(8, g.size.width * min(1, pct / 100)) : 0)
                }
            }
            .frame(height: 8)
            .help(r.map { "Nesse ritmo: \($0.0)" } ?? "")
            HStack(spacing: 6) {
                Text(linhaReset).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let (texto, acaba) = r, acaba {
                    Label(texto, systemImage: "flame.fill").foregroundStyle(Cor.alerta).fontWeight(.semibold)
                }
            }
            .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .animation(.easeOut(duration: 0.5), value: pct)
    }

    private var linhaReset: String {
        guard let r = janela.resetsAt, !janela.naoComecou else { return "começa no 1º uso" }
        if r <= agora { return "✓ resetou" }
        return "\(janela.pct >= 100 ? "volta" : "reseta") \(hora(r)) · em \(falta(r.timeIntervalSince(agora)))"
    }
}

/// Limite extra (ex.: semana do Fable) numa linha.
struct MiniJanela: View {
    let janela: Janela
    let servico: Servico
    let agora: Date

    var body: some View {
        let pct = pctAgora(janela, agora)
        HStack(spacing: 10) {
            Text(janela.rotulo.replacingOccurrences(of: "Semana · ", with: "") + " · semana")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.07))
                    Capsule().fill(Cor.uso(pct, servico).opacity(0.8)).frame(width: pct > 0 ? max(5, g.size.width * min(1, pct / 100)) : 0)
                }
            }
            .frame(height: 5)
            Text("\(Int(pct.rounded()))%").font(.caption.weight(.semibold)).monospacedDigit().frame(width: 34, alignment: .trailing)
        }
    }
}

/// Abre o Terminal com o Claude Code / Codex já na pasta da conta.
func abrirFerramenta(_ c: Conta, comando: String? = nil) {
    let exe: String? = switch c.servico {
    case .claude: CLAUDE
    case .chatgpt: CODEX
    case .gemini: GEMINI
    default: nil
    }
    let instalar = c.servico == .gemini ? "npm install -g @google/gemini-cli" : c.servico == .chatgpt ? "npm install -g @openai/codex" : ""
    let env = c.ambiente.map { "export \($0.key)='\($0.value)'\n" }.joined()
    let arq = NSTemporaryDirectory() + "abrir-\(c.servico.rawValue)-\(c.chave).command"
    let script = "#!/bin/zsh\nexport PATH='\(PATH_ENV)':$PATH\n\(env)cd ~\necho '\(c.servico.ferramenta) · conta \(c.nome.replacingOccurrences(of: "'", with: ""))'\n\(exe.map { "exec '\($0)'" + (comando.map { " '\($0)'" } ?? "") } ?? "echo 'Não achei o \(c.servico.ferramenta) neste Mac. Para instalar: \(instalar)'")\n"
    FileManager.default.createFile(atPath: arq, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700])
    NSWorkspace.shared.open([URL(fileURLWithPath: arq)], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                            configuration: NSWorkspace.OpenConfiguration())
}

func dataCurta(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "pt_BR")
    f.dateFormat = Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? "d MMM" : "d MMM yyyy"
    return f.string(from: d).replacingOccurrences(of: ".", with: "")
}

struct Avatar: View {
    let nome: String
    let cor: Color
    var body: some View {
        Text(String(nome.prefix(1)).uppercased())
            .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(cor)
            .frame(width: 36, height: 36)
            .background(cor.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// Símbolo neutro de cada serviço (sem logo de marca).
struct Simbolo: View {
    let servico: Servico
    var tamanho: CGFloat = 32
    static func icone(_ s: Servico) -> String {
        switch s {
        case .claude: "asterisk"
        case .chatgpt: "circle.hexagongrid.fill"
        case .gemini: "sparkles"
        case .copilot: "chevron.left.forwardslash.chevron.right"
        case .cursor: "cursorarrow"
        case .zai: "bolt.fill"
        case .kimi: "moon.stars.fill"
        case .minimax: "waveform"
        case .openrouter: "arrow.triangle.branch"
        case .amp: "bolt.horizontal.fill"
        case .factory: "gearshape.2.fill"
        }
    }
    var body: some View {
        Image(systemName: Simbolo.icone(servico))
            .font(.system(size: tamanho * 0.45, weight: .bold)).foregroundStyle(.white)
            .frame(width: tamanho, height: tamanho)
            .background(Cor.de(servico).gradient, in: RoundedRectangle(cornerRadius: tamanho * 0.3, style: .continuous))
    }
}

// MARK: - Tempo

func pctAgora(_ w: Janela, _ agora: Date) -> Double { (w.resetsAt ?? .distantFuture) <= agora ? 0 : w.pct }

func quando(_ w: Janela, _ agora: Date) -> String {
    guard let r = w.resetsAt, !w.naoComecou else { return "começa no 1º uso" }
    if r <= agora { return "✓ resetou às \(hora(r))" }
    return "\(w.pct >= 100 ? "volta" : "reseta") em \(falta(r.timeIntervalSince(agora)))\n\(hora(r))"
}

func falta(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60, ss = s % 60
    if d > 0 { return "\(d)d \(h)h" }
    if h > 0 { return "\(h)h \(String(format: "%02d", m))min" }
    return "\(m)min \(String(format: "%02d", ss))s"
}

func curto(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s < 60 ? "\(s) s" : "\(s / 60) min"
}

func hora(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "pt_BR")
    f.dateFormat = Calendar.current.isDateInToday(d) ? "'hoje' HH:mm" : Calendar.current.isDateInTomorrow(d) ? "'amanhã' HH:mm" : "EEE HH:mm"
    return f.string(from: d).replacingOccurrences(of: ".", with: "")
}

// MARK: - Nova conta e login

struct NovaConta: View {
    @EnvironmentObject var loja: Loja
    @Environment(\.dismiss) private var fechar
    @State var servico: Servico
    @State private var nome = ""
    @State private var chaveAPI = ""
    @State private var mostrarChave = false
    @State private var contasGH: [(login: String, ativa: Bool)] = []
    @State private var escolhidaGH = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Simbolo(servico: servico, tamanho: 36)
                Text("Nova conta").font(.title3.bold())
                Spacer()
                Picker("", selection: $servico) {
                    ForEach([Servico.claude, .chatgpt]) { Label($0.nome, systemImage: Simbolo.icone($0)).tag($0) }
                    Divider()
                    ForEach(Servico.allCases.filter { !$0.sempreVisivel }) { Label($0.nome, systemImage: Simbolo.icone($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            switch servico.acesso {
            case .pasta: pasta
            case .github: github
            case .app: app
            case .chave: chave
            }
        }
        .padding(22).frame(width: 440)
        .task(id: servico) {
            if servico == .copilot {
                let ja = Set(loja.contas(de: .copilot).map(\.chave))
                contasGH = await contasGitHub().filter { !ja.contains($0.login) }
                escolhidaGH = contasGH.first?.login ?? ""
            }
        }
    }

    private var campoNome: some View {
        TextField("Nome (ex.: Pessoal, Trabalho)", text: $nome).textFieldStyle(.roundedBorder)
    }

    private func botoes(_ titulo: String, ok: Bool, _ acao: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button("Cancelar") { fechar() }.keyboardShortcut(.cancelAction)
            Button(titulo) { acao() }.keyboardShortcut(.defaultAction).tint(Cor.de(servico)).disabled(!ok)
        }
    }

    private var nomeOK: Bool { !nome.trimmingCharacters(in: .whitespaces).isEmpty }

    @ViewBuilder private var pasta: some View {
        campoNome.onSubmit { if nomeOK { criarPasta() } }
        Text(servico == .gemini
             ? (GEMINI == nil ? "O Gemini CLI não está instalado. Instale com: npm install -g @google/gemini-cli" :
                "Vai abrir o Terminal com o Gemini CLI desta conta; ele abre o navegador para você entrar com a conta Google. Depois feche o Terminal: o app percebe o login sozinho.")
             : "Vai abrir o navegador no login do \(servico.nome). Se ele já estiver logado em outra conta, saia antes ou use uma janela anônima.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        botoes("Entrar", ok: nomeOK && (servico != .gemini || GEMINI != nil), criarPasta)
    }

    private func criarPasta() {
        fechar()
        loja.adicionar(nome: nome.trimmingCharacters(in: .whitespaces), servico: servico)
    }

    @ViewBuilder private var github: some View {
        if GH == nil {
            Text("O GitHub CLI (gh) não está instalado. Instale com: brew install gh").font(.callout).foregroundStyle(.secondary)
            botoes("Adicionar", ok: false) {}
        } else {
            if !contasGH.isEmpty {
                Picker("Conta do GitHub", selection: $escolhidaGH) {
                    ForEach(contasGH, id: \.login) { Text("@" + $0.login + ($0.ativa ? "  (ativa no gh)" : "")).tag($0.login) }
                }
                campoNome
                botoes("Adicionar", ok: !escolhidaGH.isEmpty) {
                    fechar()
                    loja.adicionarCopilot(login: escolhidaGH, nome: nome.trimmingCharacters(in: .whitespaces))
                }
                Divider()
            }
            Text("Outra conta do GitHub? O app abre a página de login do GitHub com o código já copiado. O gh continua usando a conta que você já usava.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if contasGH.isEmpty { campoNome }
                Spacer()
                if contasGH.isEmpty { Button("Cancelar") { fechar() }.keyboardShortcut(.cancelAction) }
                Button("Entrar com outra conta") {
                    fechar()
                    loja.entrarGitHub(nome: nome.trimmingCharacters(in: .whitespaces))
                }
            }
        }
    }

    @ViewBuilder private var app: some View {
        let instalado = FileManager.default.fileExists(atPath: CURSOR_DB)
        Text(instalado ? "Lê o uso do mês da conta que está logada no Cursor deste Mac. Para ver outra conta, troque a conta dentro do Cursor."
                       : "Não achei o Cursor neste Mac (ou ele ainda não tem login). Abra o Cursor, entre na conta e tente de novo.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        botoes("Adicionar", ok: instalado && loja.contas(de: .cursor).isEmpty) {
            fechar()
            loja.adicionarCursor()
        }
    }

    @ViewBuilder private var chave: some View {
        campoNome
        CampoChave(chave: $chaveAPI, mostrar: $mostrarChave)
        Text(ondeCriarChave(servico) + " A chave fica nas Chaves do Mac e só vai para \(servico.nome).")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        botoes("Adicionar", ok: nomeOK && !chaveAPI.trimmingCharacters(in: .whitespaces).isEmpty) {
            fechar()
            loja.adicionarChave(servico: servico, nome: nome.trimmingCharacters(in: .whitespaces), chaveAPI: chaveAPI)
        }
    }
}

/// Campo de chave com olho para mostrar/esconder.
struct CampoChave: View {
    @Binding var chave: String
    @Binding var mostrar: Bool
    var body: some View {
        HStack(spacing: 6) {
            Group {
                if mostrar { TextField("Chave de API", text: $chave) } else { SecureField("Chave de API", text: $chave) }
            }
            .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
            Button { mostrar.toggle() } label: { Image(systemName: mostrar ? "eye.slash" : "eye") }
                .buttonStyle(.borderless).help(mostrar ? "Esconder" : "Mostrar")
        }
    }
}

/// Trocar a chave de uma conta de chave de API.
struct TrocarChave: View {
    @EnvironmentObject var loja: Loja
    @Environment(\.dismiss) private var fechar
    let conta: Conta
    @State private var chaveAPI = ""
    @State private var mostrar = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Simbolo(servico: conta.servico, tamanho: 36)
                Text("\(conta.servico.nome) · \(conta.nome)").font(.title3.bold())
            }
            CampoChave(chave: $chaveAPI, mostrar: $mostrar)
            Text(ondeCriarChave(conta.servico)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar") { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar") { loja.trocarChave(conta, para: chaveAPI); fechar() }
                    .keyboardShortcut(.defaultAction).disabled(chaveAPI.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 440)
    }
}

struct TelaLogin: View {
    @ObservedObject var login: LoginEmCurso
    @EnvironmentObject var loja: Loja
    @State private var codigo = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Simbolo(servico: login.conta.servico, tamanho: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(login.conta.servico.nome) · \(login.conta.nome)").font(.headline)
                    HStack(spacing: 6) {
                        if login.acabou {
                            Image(systemName: login.deuCerto ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(login.deuCerto ? Cor.livre : Cor.alerta)
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                        Text(login.mensagem).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if !login.acabou {
                if let codigo = login.codigo {
                    HStack {
                        Text(codigo).font(.system(size: 26, weight: .bold, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copiar") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(codigo, forType: .string)
                        }
                    }
                    .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                }
                if let url = login.url {
                    Link("O navegador não abriu? Abrir o login", destination: url).font(.callout)
                }
                if login.conta.servico == .claude {
                    Text("Se o site mostrar um código, cole aqui:").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("Código", text: $codigo).textFieldStyle(.roundedBorder).onSubmit { login.enviar(codigo: codigo) }
                        Button("Enviar") { login.enviar(codigo: codigo) }.disabled(codigo.isEmpty)
                    }
                }
            } else if !login.deuCerto, !login.detalhe.isEmpty {
                Text(login.detalhe).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Spacer()
                if login.acabou {
                    if !login.deuCerto { Button("Tentar de novo") { loja.entrar(login.conta) } }
                    Button("Fechar") { loja.login = nil }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancelar") { login.cancelar(); loja.login = nil }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(22).frame(width: 440)
    }
}

// MARK: - Barra de menus

struct MenuRapido: View {
    @EnvironmentObject var loja: Loja
    @Environment(\.openWindow) private var abrirJanela

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 14) {
                ForEach(loja.servicosVisiveis) { s in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Simbolo(servico: s, tamanho: 20)
                            Text(s.nome).font(.subheadline.bold())
                            Spacer()
                            Text("5h").frame(width: 40, alignment: .trailing)
                            Text("sem.").frame(width: 40, alignment: .trailing)
                        }
                        .font(.caption2).foregroundStyle(.tertiary)
                        ForEach(loja.contas(de: s)) { c in linha(c, ctx.date) }
                    }
                }
                Divider()
                HStack {
                    Button("Abrir o painel") {
                        abrirJanela(id: "painel")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    Spacer()
                    Button { loja.atualizar(forcar: true) } label: { Image(systemName: "arrow.clockwise") }
                    Button("Sair") { NSApp.terminate(nil) }
                }
                .controlSize(.small)
            }
            .padding(14).frame(width: 320)
        }
    }

    private func linha(_ c: Conta, _ agora: Date) -> some View {
        let e = loja.estados[c.id]
        let esg = e?.esgotada(em: agora) == true
        let ponto: Color = e == nil || e?.janelas.isEmpty == true ? .gray : esg ? Cor.perigo
            : (e?.janelas.prefix(2).map { pctAgora($0, agora) }.max() ?? 0) >= 80 ? Cor.alerta : Cor.livre
        return HStack(spacing: 8) {
            Circle().fill(ponto).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.nome).font(.callout)
                if esg, let v = e?.voltaEm(agora) {
                    Text("volta em \(falta(v.timeIntervalSince(agora)))").font(.caption2).foregroundStyle(Cor.perigo)
                } else if e?.precisaEntrar == true {
                    Text("sem login").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            ForEach(Array((e?.janelas.prefix(2) ?? []))) { w in
                let p = pctAgora(w, agora)
                Text("\(Int(p.rounded()))%").font(.callout.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(p >= 100 ? Cor.perigo : p >= 80 ? Cor.alerta : .primary)
                    .frame(width: 40, alignment: .trailing)
            }
        }
    }
}
