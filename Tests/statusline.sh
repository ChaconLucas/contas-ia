#!/bin/zsh
# Testa a statusline do app sem tocar no seu ~/.claude.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
swiftc -O -lsqlite3 -o "$T/teste" Sources/Contas.swift Sources/Outras.swift Tests/statusline/main.swift 2>&1 | grep -v warning || true
CONTAS_IA_TESTE="$T/raiz" "$T/teste"
