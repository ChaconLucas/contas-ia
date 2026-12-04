// Teste das outras IAs com o que existir neste Mac (Copilot pelo gh) e respostas de erro (chave falsa).
import Foundation

func hora(_ d: Date) -> String { "\(d)" }
var falhou = false
func ok(_ c: Bool, _ m: String) { print(c ? "✓" : "✗", m); if !c { falhou = true } }

let gh = await contasGitHub()
ok(!gh.isEmpty || GH == nil, "gh: \(gh.count) conta(s) em github.com")
if let a = gh.first {
    let e = await lerUso(Conta(servico: .copilot, chave: a.login, nome: "teste", dir: nil))
    if let erro = e.erro { print("  Copilot:", erro) }
    for j in e.janelas { print("  Copilot ·", j.rotulo, Int(j.pct), "% · reseta", j.resetsAt.map { "\($0)" } ?? "-") }
    ok(e.erro == nil || e.erro!.contains("não tem Copilot"), "Copilot lido sem erro de formato")
}

let falsa = Conta(servico: .openrouter, chave: "teste-falsa", nome: "teste", dir: nil)
ChavesAPI.gravar(falsa.id, "sk-or-v1-chave-falsa-para-teste")
ok(ChavesAPI.ler(falsa.id) == "sk-or-v1-chave-falsa-para-teste", "chave guardada e lida nas Chaves do Mac")
let e2 = await lerUso(falsa)
print("  OpenRouter com chave falsa:", e2.erro ?? "sem erro?")
ok(e2.erro?.contains("recusou a chave") == true && e2.precisaEntrar, "chave falsa vira \"recusou a chave\" e pede a chave de novo")
ChavesAPI.gravar(falsa.id, nil)
ok(ChavesAPI.ler(falsa.id) == nil, "chave apagada")

let semLogin = await lerUso(Conta(servico: .gemini, chave: "x", nome: "x", dir: RAIZ_TESTE! + "/gemini-x"))
ok(semLogin.precisaEntrar, "Gemini sem login pede para entrar")

gravarContasSalvas([ContaSalva(servico: "kimi", chave: "a", nome: "A")])
ok(lerContasSalvas().first?.nome == "A", "lista de contas guardada")
try? FileManager.default.removeItem(atPath: RAIZ_TESTE!)
print(falhou ? "FALHOU" : "TUDO CERTO")
exit(falhou ? 1 : 0)
