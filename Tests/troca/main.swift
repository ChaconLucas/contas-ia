// Teste da troca de conta, num ambiente separado (Chaves e arquivos falsos).
// Rodar: ./Tests/troca.sh
import Foundation

func hora(_ d: Date) -> String { "\(d)" }
func ok(_ cond: Bool, _ msg: String) { print(cond ? "✓" : "✗", msg); if !cond { falhou = true } }
var falhou = false

func login(_ uuid: String, _ tk: String) -> [String: Any] {
    ["claudeAiOauth": ["accessToken": tk, "refreshToken": "r-" + tk, "expiresAt": 4_102_444_800_000, "accountUuid": uuid, "organizationUuid": "org"]]
}
func tk(_ l: [String: Any]?) -> String? { (l?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String }
func oa(_ p: String) -> String? {
    ((FileManager.default.contents(atPath: p).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["oauthAccount"] as? [String: Any])?["emailAddress"] as? String
}
func json(_ p: String, _ o: [String: Any]) { FileManager.default.createFile(atPath: p, contents: try! JSONSerialization.data(withJSONObject: o)) }

let raiz = RAIZ_TESTE!
let pasta = Servico.claude.pasta
try? FileManager.default.createDirectory(atPath: pasta + "/dev", withIntermediateDirectories: true)
json(CLAUDE_JSON, ["oauthAccount": ["emailAddress": "principal@x", "accountUuid": "A"], "outraCoisa": 42])
json(pasta + "/dev/.claude.json", ["oauthAccount": ["emailAddress": "dev@x", "accountUuid": "B"]])
json(pasta + "/dev/painel.json", ["nome": "Dev"])
let padrao = Conta.padraoClaude
let dev = Conta(servico: .claude, chave: "dev", nome: "Dev", dir: pasta + "/dev")

try await gravarLoginClaude(padrao, login("A", "a1"))
try await gravarLoginClaude(dev, login("B", "b1"))

ok(await sincronizarAtiva([dev]) == nil, "antes: a principal não tem pasta")

try await trocarClaude(para: dev, contas: [dev])
ok(tk(await lerLoginClaude(padrao)) == "b1", "troca 1: login padrão é o da Dev")
ok(oa(CLAUDE_JSON) == "dev@x", "troca 1: ~/.claude.json aponta para a Dev")
let principal = Conta(servico: .claude, chave: "principal", nome: "Principal", dir: pasta + "/principal")
ok(tk(await lerLoginClaude(principal)) == "a1", "troca 1: a principal ficou guardada na pasta nova")
ok(oa(pasta + "/principal/.claude.json") == "principal@x", "troca 1: dados da principal guardados")
ok(((try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CLAUDE_JSON)))) as? [String: Any])?["outraCoisa"] as? Int == 42,
   "troca 1: o resto do ~/.claude.json ficou igual")

ok(await sincronizarAtiva([principal, dev]) == dev.id, "depois: a Dev aparece como em uso")
try await gravarLoginClaude(padrao, login("B", "b2"))   // o Claude Code renovou o login
_ = await sincronizarAtiva([principal, dev])
ok(tk(await lerLoginClaude(dev)) == "b2", "renovação do Claude Code guardada na pasta da Dev")

try await trocarClaude(para: principal, contas: [principal, dev])
ok(tk(await lerLoginClaude(padrao)) == "a1", "troca 2: voltou para a principal")
ok(oa(CLAUDE_JSON) == "principal@x", "troca 2: ~/.claude.json aponta para a principal")
ok(tk(await lerLoginClaude(dev)) == "b2", "troca 2: a Dev manteve o login renovado")

for c in [padrao, dev, principal] {
    _ = await rodar("/usr/bin/security", ["delete-generic-password", "-a", USUARIO, "-s", c.itemDasChaves])
}
try? FileManager.default.removeItem(atPath: raiz)
print(falhou ? "FALHOU" : "TUDO CERTO")
exit(falhou ? 1 : 0)
