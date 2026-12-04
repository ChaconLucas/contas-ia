// Teste da statusline do app, num ambiente separado.
import Foundation

func hora(_ d: Date) -> String { "\(d)" }
var falhou = false
func ok(_ c: Bool, _ m: String) { print(c ? "✓" : "✗", m); if !c { falhou = true } }

let raiz = RAIZ_TESTE!
try FileManager.default.createDirectory(atPath: raiz + "/.claude", withIntermediateDirectories: true)
let anteriorSaida = raiz + "/anterior.txt"
let cfg = raiz + "/.claude/settings.json"
FileManager.default.createFile(atPath: cfg, contents: try JSONSerialization.data(withJSONObject: [
    "statusLine": ["type": "command", "command": "cat > '\(anteriorSaida)'; echo LINHA"], "outra": 1]))

ok(lerStatusline() == nil, "antes: sem leitura")
try instalarStatusline()
let novo = (try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: cfg))) as? [String: Any])
ok(((novo?["statusLine"] as? [String: Any])?["command"] as? String)?.hasSuffix("statusline.sh") == true, "settings.json aponta para o script do app")
ok(novo?["outra"] as? Int == 1, "resto do settings.json mantido")

let entrada = #"{"rate_limits":{"five_hour":{"used_percentage":37,"resets_at":4102444800},"seven_day":{"used_percentage":61,"resets_at":4102444800}},"model":{"id":"x"}}"#
let p = Process()
p.executableURL = URL(fileURLWithPath: (ARQ_STATUSLINE as NSString).deletingLastPathComponent + "/statusline.sh")
let ent = Pipe(), sai = Pipe()
p.standardInput = ent; p.standardOutput = sai
try p.run(); ent.fileHandleForWriting.write(Data(entrada.utf8)); try ent.fileHandleForWriting.close(); p.waitUntilExit()
let saida = String(decoding: sai.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
ok(saida.contains("LINHA"), "a statusline anterior continua mostrando o texto dela")
ok((try? String(contentsOfFile: anteriorSaida, encoding: .utf8))?.contains("rate_limits") == true, "a statusline anterior recebeu o JSON inteiro")
let l = lerStatusline()
ok(l?.janelas.first?.pct == 37 && l?.janelas.last?.pct == 61, "o app lê 37% (5h) e 61% (semana)")
try instalarStatusline()
ok(((try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: cfg))) as? [String: Any])?["statusLine"] as? [String: Any])?["command"] as? String
   == (ARQ_STATUSLINE as NSString).deletingLastPathComponent + "/statusline.sh", "ligar de novo não embrulha duas vezes")

try? FileManager.default.removeItem(atPath: raiz)
print(falhou ? "FALHOU" : "TUDO CERTO")
exit(falhou ? 1 : 0)
