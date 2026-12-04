#!/bin/zsh
# Testa a troca de conta sem tocar no login de verdade.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
swiftc -O -lsqlite3 -o "$T/teste" Sources/Contas.swift Sources/Outras.swift Tests/troca/main.swift 2>&1 | grep -v warning || true
CONTAS_IA_TESTE="$T/raiz" "$T/teste"
