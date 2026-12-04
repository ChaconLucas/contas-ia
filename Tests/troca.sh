#!/bin/zsh
# Testa a troca de conta sem tocar no login de verdade.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
swiftc -O -o "$T/teste" Sources/Contas.swift Tests/troca/main.swift 2>&1 | grep -v warning || true
CONTAS_IA_TESTE="$T/raiz" "$T/teste"
