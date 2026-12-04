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
    static func de(_ s: Servico) -> Color { s == .claude ? Color(hex: 0xD97757) : Color(hex: 0x10A37F) }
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
                            ForEach(Servico.allCases) { Destaque(servico: $0, agora: ctx.date) }
                        }
                        ForEach(Servico.allCases) { s in
                            Secao(servico: s, agora: ctx.date, colunas: colunas) { novaConta = s }
                        }
                        Text(DEMO ? "Modo demonstração: dados de exemplo." : "Os números vêm da própria Anthropic e da OpenAI (o mesmo que o Claude Code e o Codex mostram). Cada conta extra fica numa pasta própria; os logins não saem deste Mac.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 28)
                }
            }
        }
        .background(fundo)
        .sheet(item: $novaConta) { s in NovaConta(servico: s) }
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
            Menu {
                ForEach(Servico.allCases) { s in Button("Conta do \(s.nome)") { novaConta = s } }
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
                    Text(m.nome).font(.system(size: 22, weight: .bold, design: .rounded))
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
    }
}

/// Quanto da semana cada conta gastou por dia (últimos 7 dias), a partir do histórico guardado.
struct ConsumoPorDia: View {
    @EnvironmentObject var loja: Loja
    let servico: Servico

    var body: some View {
        let contas = loja.contas(de: servico).filter { (loja.historico[$0.id]?.count ?? 0) > 1 }
        let linhas = contas.flatMap { c in loja.consumoPorDia(c).map { (conta: c.nome, dia: $0.dia, pct: $0.pct) } }
        if !contas.isEmpty {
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
                .chartYAxis { AxisMarks { v in AxisGridLine().foregroundStyle(.white.opacity(0.06)); AxisValueLabel { Text("\(v.as(Double.self).map { Int($0) } ?? 0)%") } } }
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
                Text("pelo \(servico.ferramenta)").font(.callout).foregroundStyle(.tertiary)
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
            ConsumoPorDia(servico: servico)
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

    var body: some View {
        let cor = Cor.de(conta.servico)
        let esgotada = estado?.esgotada(em: agora) == true
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Avatar(nome: conta.nome, cor: cor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(conta.nome).font(.system(size: 16, weight: .semibold))
                    Text(estado?.email ?? (estado?.precisaEntrar == true ? "sem login" : " "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 6)
                menu
            }

            if let e = estado, !e.janelas.isEmpty {
                StatusConta(estado: e, servico: conta.servico, agora: agora)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(e.janelas.prefix(2)) { w in
                        Anel(janela: w, servico: conta.servico, agora: agora).frame(maxWidth: .infinity)
                    }
                }
                ForEach(e.janelas.dropFirst(2)) { w in LinhaJanela(janela: w, servico: conta.servico, agora: agora) }
                if !e.resets.isEmpty { ListaResets(conta: conta, resets: e.resets) }
                selos(e)
            } else if estado == nil {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }.frame(height: 150)
            }

            if let e = estado, let erro = e.erro {
                Label(erro + (e.antigo ? " Mostrando a última leitura." : ""), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Cor.alerta)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Cor.alerta.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if estado?.precisaEntrar == true {
                Button { loja.entrar(conta) } label: {
                    Text("Entrar no \(conta.servico.nome)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(cor).controlSize(.large)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(esgotada ? Cor.perigo.opacity(0.06) : Cor.cartao, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(esgotada ? Cor.perigo.opacity(0.35) : Cor.borda))
        .confirmationDialog("Sair da conta \(conta.nome) do \(conta.servico.nome) e tirar do app?", isPresented: $confirmando) {
            Button("Sair e remover", role: .destructive) { Task { await loja.remover(conta) } }
        }
    }

    private var menu: some View {
        Menu {
            Button("Abrir o \(conta.servico.ferramenta) nesta conta") { abrirFerramenta(conta) }
            Divider()
            Button(conta.extra ? "Entrar de novo" : "Entrar") { loja.entrar(conta) }
                .disabled(!conta.extra && estado?.precisaEntrar != true)
            if let email = estado?.email {
                Button("Copiar e-mail") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(email, forType: .string)
                }
            }
            if conta.extra {
                Divider()
                Button("Remover…", role: .destructive) { confirmando = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                .frame(width: 28, height: 28).background(.white.opacity(0.06), in: Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    @ViewBuilder private func selos(_ e: Estado) -> some View {
        let itens: [(String, String, Color)] = [
            e.plano.map { ("creditcard", $0.uppercased() + nivel(e.tier), Color.secondary) },
            e.resetsDisponiveis.map { n in
                ("arrow.counterclockwise", n == 1 ? "1 reset disponível" : "\(n) resets disponíveis", n > 0 ? Cor.livre : Color.secondary)
            },
            e.creditos.map { ("plus.circle", $0, Color.secondary) },
        ].compactMap { $0 }
        if !itens.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                FlowRow(itens.map { Selo(icone: $0.0, texto: $0.1, cor: $0.2) })
                if let n = e.resetsDisponiveis, n > 0, let u = e.resetsUsaveis {
                    Text(u > 0 ? "Dá para usar \(u) agora, no app do ChatGPT ou no Codex." : "Ficam guardados para quando bater o limite.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func nivel(_ t: String?) -> String {
        guard let t else { return "" }
        return t.contains("20x") ? " 20x" : t.contains("5x") ? " 5x" : ""
    }
}

struct ListaResets: View {
    let conta: Conta
    let resets: [ResetLimite]
    @State private var usando: ResetLimite?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("RESETS DE LIMITE").font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.tertiary)
            ForEach(resets) { r in
                let ativo = r.restantes > 0
                HStack(spacing: 8) {
                    Image(systemName: ativo ? "arrow.counterclockwise.circle.fill" : "checkmark.circle")
                        .foregroundStyle(ativo ? Cor.livre : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.nome).font(.callout.weight(.medium)).foregroundStyle(ativo ? .primary : .secondary)
                        Text(detalhe(r)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if ativo && r.usavelAgora && conta.servico == .claude {
                        Button("Usar…") { usando = r }.controlSize(.small).tint(Cor.livre)
                    }
                    Text("\(r.restantes)/\(r.total)").font(.callout.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(ativo ? Cor.livre : Color.secondary)
                }
            }
        }
        .confirmationDialog("Usar o \(usando?.nome ?? "reset") da conta \(conta.nome)?", isPresented: Binding(get: { usando != nil }, set: { if !$0 { usando = nil } }),
                            titleVisibility: .visible, presenting: usando) { r in
            Button("Abrir o Claude Code e usar") { abrirFerramenta(conta, comando: "/limit-reset" + (r.tipo.map { " " + $0 } ?? "")) }
            Button("Cancelar", role: .cancel) {}
        } message: { r in
            Text("Vai abrir o Claude Code desta conta com o /limit-reset. Ele mostra o que o reset devolve e pede uma última confirmação antes de gastar (\(r.restantes) de \(r.total)).")
        }
        .padding(12)
        .background(Cor.livre.opacity(resets.contains { $0.restantes > 0 } ? 0.06 : 0.0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Cor.borda))
    }

    private func detalhe(_ r: ResetLimite) -> String {
        let prazo = r.ate.map { " · até \(dataCurta($0))" } ?? ""
        if r.restantes == 0 { return "usado" + prazo }
        return (r.usavelAgora ? "dá para usar agora" : "ainda não dá para usar") + prazo
    }
}

/// Abre o Terminal com o Claude Code / Codex já na pasta da conta.
func abrirFerramenta(_ c: Conta, comando: String? = nil) {
    let exe = c.servico == .claude ? CLAUDE : (CODEX ?? "codex")
    let env = c.ambiente.map { "export \($0.key)='\($0.value)'\n" }.joined()
    let arq = NSTemporaryDirectory() + "abrir-\(c.servico.rawValue)-\(c.chave).command"
    let script = "#!/bin/zsh\nexport PATH='\(PATH_ENV)':$PATH\n\(env)cd ~\necho '\(c.servico.ferramenta) · conta \(c.nome.replacingOccurrences(of: "'", with: ""))'\nexec '\(exe)'\(comando.map { " '\($0)'" } ?? "")\n"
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

struct StatusConta: View {
    let estado: Estado
    let servico: Servico
    let agora: Date

    var body: some View {
        let maior = estado.janelas.prefix(2).map { pctAgora($0, agora) }.max() ?? 0
        let (cor, icone, texto): (Color, String, String) = {
            if estado.esgotada(em: agora) {
                let volta = estado.voltaEm(agora).map { "volta \(hora($0)) · em \(falta($0.timeIntervalSince(agora)))" } ?? "aguardando o reset"
                if estado.temResetUsavel { return (Cor.alerta, "arrow.counterclockwise.circle.fill", "No limite · tem reset para usar") }
                return (Cor.perigo, "xmark.octagon.fill", "Esgotada · \(volta)")
            }
            if maior >= 80 { return (Cor.alerta, "exclamationmark.circle.fill", "Quase no limite") }
            return (Cor.livre, "checkmark.circle.fill", "Livre")
        }()
        Label(texto, systemImage: icone)
            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(cor).monospacedDigit()
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(cor.opacity(0.12), in: Capsule())
    }
}

struct Anel: View {
    let janela: Janela
    let servico: Servico
    let agora: Date

    var body: some View {
        let pct = pctAgora(janela, agora)
        let cor = Cor.uso(pct, servico)
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(.white.opacity(0.07), lineWidth: 9)
                Circle().trim(from: 0, to: max(0.001, min(1, pct / 100)))
                    .stroke(cor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: pct)
                VStack(spacing: 0) {
                    Text("\(Int(pct.rounded()))").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                    + Text("%").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(.secondary)
                }
            }
            .frame(width: 84, height: 84)
            VStack(spacing: 2) {
                Text(janela.rotulo).font(.callout.weight(.semibold))
                Text(quando(janela, agora)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if let (texto, acaba) = ritmo(janela, agora) {
                    Text(texto).font(.caption2.weight(acaba ? .semibold : .regular))
                        .foregroundStyle(acaba ? Cor.alerta : Color.secondary.opacity(0.7)).padding(.top, 2)
                }
            }
        }
    }
}

struct LinhaJanela: View {
    let janela: Janela
    let servico: Servico
    let agora: Date

    var body: some View {
        let pct = pctAgora(janela, agora)
        HStack(spacing: 10) {
            Text(janela.rotulo).font(.caption).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.07))
                    Capsule().fill(Cor.uso(pct, servico)).frame(width: max(4, g.size.width * min(1, pct / 100)))
                }
            }
            .frame(height: 5)
            Text("\(Int(pct.rounded()))%").font(.caption.weight(.semibold)).monospacedDigit().frame(width: 36, alignment: .trailing)
        }
    }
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
    var body: some View {
        Image(systemName: servico == .claude ? "asterisk" : "circle.hexagongrid.fill")
            .font(.system(size: tamanho * 0.45, weight: .bold)).foregroundStyle(.white)
            .frame(width: tamanho, height: tamanho)
            .background(Cor.de(servico).gradient, in: RoundedRectangle(cornerRadius: tamanho * 0.3, style: .continuous))
    }
}

struct Selo: View {
    let icone: String
    let texto: String
    let cor: Color
    var body: some View {
        Label(texto, systemImage: icone)
            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(cor)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white.opacity(0.05), in: Capsule())
            .overlay(Capsule().strokeBorder(Cor.borda))
    }
}

struct FlowRow<V: View>: View {
    let itens: [V]
    init(_ itens: [V]) { self.itens = itens }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(itens.indices, id: \.self) { itens[$0] } }
            VStack(alignment: .leading, spacing: 6) { ForEach(itens.indices, id: \.self) { itens[$0] } }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Simbolo(servico: servico, tamanho: 36)
                Text("Nova conta").font(.title3.bold())
            }
            Picker("", selection: $servico) {
                ForEach(Servico.allCases) { Text($0.nome).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            TextField("Nome (ex.: Pessoal, Reserva)", text: $nome).textFieldStyle(.roundedBorder).onSubmit(criar)
            Text("Vai abrir o navegador no login do \(servico.nome). Se ele já estiver logado em outra conta, saia antes ou use uma janela anônima.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancelar") { fechar() }.keyboardShortcut(.cancelAction)
                Button("Entrar", action: criar).keyboardShortcut(.defaultAction).tint(Cor.de(servico))
                    .disabled(nome.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 420)
    }

    private func criar() {
        let n = nome.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        fechar()
        loja.adicionar(nome: n, servico: servico)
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
                ForEach(Servico.allCases) { s in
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
