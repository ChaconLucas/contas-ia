#!/bin/zsh
# Testa as outras IAs (Copilot de verdade pelo gh; erros com chave falsa), sem tocar no seu login.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
swiftc -O -lsqlite3 -o "$T/teste" Sources/Contas.swift Sources/Outras.swift Tests/outras/main.swift 2>&1 | grep -v warning || true
CONTAS_IA_TESTE="$T/raiz" "$T/teste"
