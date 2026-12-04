<img src="docs/icone.png" width="128" alt="Ícone do Contas IA">

# Contas IA

App para Mac que mostra, ao vivo, os limites de **várias contas do Claude e do ChatGPT** (e de Gemini, Copilot, Cursor, GLM, Kimi, MiniMax, OpenRouter, Amp e Droid) ao mesmo tempo: uso das 5 horas e da semana, quando cada um reseta, quais resets de limite você tem guardados e qual conta usar agora.

*A macOS app that shows live usage limits (5-hour and weekly) for several Claude and ChatGPT accounts at once. [English below](#english).*

![Contas IA](docs/tela.png)

## O que mostra

- **Use agora**: a conta com mais folga em cada serviço.
- **Livre / Quase no limite / Esgotada**, com a hora exata em que volta.
- **5 horas e semana** em anéis, com contagem regressiva até o reset.
- **Ritmo**: "nesse ritmo acaba qui 14:00" ou "fecha em ~60%".
- **Semana por modelo** (ex.: o limite separado do Fable).
- **Resets de limite**: Claude (ex.: reset completo, reset do Fable, com prazo) e ChatGPT (resets guardados). O botão **Usar…** abre o Claude Code da conta com o `/limit-reset`, e o próprio Claude Code confirma antes de gastar.
- **Consumo por dia**: quanto da semana cada conta gastou em cada dia.
- **Avisos** do Mac em 80%, 95% e quando um limite reseta.
- Na **barra de menus**: o uso das 5h da conta principal de cada serviço (`C 75% · G 12%`).

![Consumo por dia](docs/historico.png)

## Outras IAs

Em **+ Conta → Outras IAs**:

| IA | Como entra | Várias contas |
|---|---|---|
| **Gemini** (Gemini CLI) | o app abre o Terminal com o `gemini` de uma pasta só daquela conta (`GEMINI_CLI_HOME`); você entra com a conta Google no navegador | sim. O Google só mostra a cota para contas Workspace e Code Assist |
| **Copilot** | uma conta que o GitHub CLI (`gh`) já tem, ou "Entrar com outra conta" (o app abre o GitHub com o código já copiado e devolve o `gh` para a conta que você usava) | sim |
| **Cursor** | a conta logada no app do Cursor | uma (a do Cursor) |
| **GLM (Z.ai), Kimi, MiniMax, OpenRouter, Amp, Droid (Factory)** | cola a chave de API (fica nas Chaves do Mac) | sim, uma chave por conta |

Formatos conferidos no código aberto do [CodexBar](https://github.com/steipete/CodexBar). Copilot testado com conta de verdade; as outras seguem os mesmos formatos e mostram o erro no cartão se algo mudar.

## Instalar

Precisa de macOS 14+ e do **Claude Code** e/ou do **Codex** instalados (o app usa o login deles).

**Pelo código** (precisa do Xcode ou das Command Line Tools):

```sh
git clone https://github.com/ChaconLucas/contas-ia.git
cd contas-ia
./build.sh
```

Instala em `/Applications/Contas IA.app`.

**Pronto (zip)**: baixe `ContasIA-macOS.zip` em [Releases](../../releases), descompacte em Aplicativos e, como o app não é assinado pela Apple, libere uma vez:

```sh
xattr -dr com.apple.quarantine "/Applications/Contas IA.app"
```

## Como funciona

- **Conta principal**: a que já está logada no Claude Code (`~/.claude`) e no Codex (`~/.codex`). Aparece sozinha.
- **Contas extras**: em **+ Conta**, dê um nome e entre no navegador. O app roda o login oficial (`claude auth login` / `codex login`) numa pasta só daquela conta (`~/.claude-contas/<nome>` ou `~/.codex-contas/<nome>`), então nada mexe no seu login principal.
  Dica: se o navegador já estiver logado em outra conta, saia antes ou use uma janela anônima.
- **Trocar a conta em uso (Claude)**: o botão **Trocar** faz o mesmo que o `/login`: o Claude Code de todos os Terminais (e do VS Code) passa a usar aquela conta. Antes, o app guarda o login da conta que estava em uso na pasta dela (na primeira vez, cria `~/.claude-contas/principal`), então voltar é outro clique, sem login. A conta em uso aparece com **Em uso**. Uma cópia do `~/.claude.json` de antes da troca fica em `~/Library/Application Support/ContasIA/`.
  Sessões abertas pegam a conta nova quando o Claude Code relê o login (como depois de um `/login` em outro Terminal).
- **Abrir o Claude Code / Codex numa conta**: menu **⋯** do cartão. Abre o Terminal já com aquela conta.
- **Conta em uso, ao vivo e sem limite**: a cada mensagem o Claude Code manda o uso para a statusline. O app lê esse dado (do TokenBar, se você usa, ou da statusline do próprio app: botão **Ler ao vivo pelo Claude Code**, que mantém a statusline que você já tinha). Assim a conta em uso não depende da Anthropic.
- **Contas paradas**: não mudam sozinhas, então a Anthropic só é consultada a cada 30 min (e logo depois de um reset). ChatGPT: a cada 5 min. A Anthropic limita essas leituras; se ela recusar (429), o app espera mais e mostra a última leitura boa. O histórico fica em `~/Library/Application Support/ContasIA/`.
- Modo demonstração (dados falsos, para prints): `open -n --env CONTAS_IA_DEMO=1 "/Applications/Contas IA.app"`.

## Testes

`./Tests/outras.sh` testa as outras IAs (Copilot de verdade pelo `gh`, chave falsa para os erros). `./Tests/troca.sh` testa a troca de conta (ida, volta e a renovação do login no meio) e `./Tests/statusline.sh` a statusline (sem perder a que você já tinha), num ambiente separado, sem tocar no seu login nem no seu `~/.claude`.

## Privacidade e avisos

- Os logins ficam onde o Claude Code e o Codex já guardam (Chaves do macOS / `auth.json`). Os tokens só vão para a Anthropic e a OpenAI.
- Contas extras paradas têm o login renovado pelo app (o token vence em horas), e o login novo é gravado no mesmo lugar.
- **Não oficial.** Usa os mesmos endereços que o Claude Code e o Codex usam para mostrar o uso (`api/oauth/usage`, `backend-api/wham/usage`). Para ler os resets do Claude, a leitura se identifica como o Claude Code. Isso pode mudar ou parar de funcionar a qualquer momento. Sem vínculo com a Anthropic nem com a OpenAI.

---

## English

**Contas IA** is a macOS app (SwiftUI) that shows live usage limits for several **Claude** (Claude Code) and **ChatGPT** (Codex) accounts side by side:

- which account to use now, status (free / almost full / exhausted, and when it comes back)
- 5-hour and weekly rings with countdowns, pace projection, per-model weekly limits
- limit resets you have (Claude grants, ChatGPT reset credits); **Use…** opens Claude Code for that account with `/limit-reset`
- daily usage chart, notifications at 80% / 95% / reset, menu bar summary
- other AIs: Gemini CLI (one folder per account), Copilot (gh accounts), Cursor, and API-key ones (Z.ai GLM, Kimi, MiniMax, OpenRouter, Amp, Factory Droid)
- **Switch** (Claude): does what `/login` does, so every terminal uses that account; the current login is saved first, so switching back is one click

Install: `git clone` + `./build.sh` (macOS 14+, Xcode or Command Line Tools), or the zip from Releases (`xattr -dr com.apple.quarantine "/Applications/Contas IA.app"`). Extra accounts sign in with the official `claude auth login` / `codex login`, each in its own config folder. Unofficial: relies on the same usage endpoints Claude Code and Codex use, and may break. Not affiliated with Anthropic or OpenAI. MIT license.
