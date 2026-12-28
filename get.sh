#!/usr/bin/env bash
# Instalación en una línea:
#   curl -fsSL https://raw.githubusercontent.com/ExeDevCentral/AirForge/main/get.sh | bash
# Clona el repo en un directorio temporal, ejecuta install.sh (pide sudo) y limpia.
# Para fijar una versión: BALIZA_REF=v1.2.0 ... | bash
set -euo pipefail

REPO="https://github.com/ExeDevCentral/AirForge.git"
REF="${BALIZA_REF:-main}"

command -v git &>/dev/null || { echo "Falta git: instalalo y repetí." >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
git clone --depth 1 --branch "$REF" "$REPO" "$TMP/AirForge"
bash "$TMP/AirForge/install.sh"
