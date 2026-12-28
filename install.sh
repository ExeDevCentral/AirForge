#!/usr/bin/env bash
# ==============================================================================
# Baliza 📡 Instalador de un solo paso
#   sudo ./install.sh        (si lo ejecutás sin sudo, se re-lanza solo con sudo)
#
# Idempotente: se puede ejecutar varias veces. Instala dependencias + headers,
# registra el driver en DKMS (se reconstruye solo al actualizar el kernel),
# detecta la interfaz Wi-Fi, crea la red con clave única y la activa.
# Author: Exequiel Echevarria <exemetal@hotmail.com> (ExeDevCentral)
# License: GNU General Public License v2.0 (GPL-2.0)
# Repository: https://github.com/ExeDevCentral/AirForge
# ==============================================================================

set -eo pipefail

BOLD="\033[1m"
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
CYAN="\033[1;36m"
RED="\033[1;31m"
RESET="\033[0m"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KERNEL_VER="$(uname -r)"
LOG_FILE="/var/log/baliza-install.log"
STEP="inicio"

# --- Auto-elevación: "un click" -------------------------------------------------
if [ "$EUID" -ne 0 ]; then
    if command -v sudo &>/dev/null; then
        echo -e "${CYAN}Se necesitan privilegios de administrador; relanzando con sudo...${RESET}"
        exec sudo -E bash "$0" "$@"
    fi
    echo -e "${RED}Error: ejecutá como root (no se encontró sudo).${RESET}" >&2
    exit 1
fi

mkdir -p "$(dirname "$LOG_FILE")"
exec > >(tee -a "$LOG_FILE") 2>&1

on_error() {
    echo -e "\n${RED}${BOLD}✖ La instalación falló en: ${STEP}${RESET}"
    echo -e "  Log completo: ${LOG_FILE}"
    echo -e "  Diagnóstico:  ${BOLD}baliza doctor --fix${RESET}  (o reportá el log en https://github.com/ExeDevCentral/AirForge/issues)"
}
trap on_error ERR

echo -e "${CYAN}${BOLD}"
cat <<'BANNER'
    ____        ___
   / __ )____ _/ (_)___  ____ _
  / __  / __ `/ / /_  / / __ `/
 / /_/ / /_/ / / / / /_/ /_/ /
/_____/\__,_/_/_/ /___/\__,_/
     BALIZA INSTALADOR v1.3.0
BANNER
echo -e "${RESET}"

# --- [1/6] Dependencias y headers del kernel ----------------------------------------
STEP="[1/6] dependencias"
echo -e "${BOLD}${CYAN}[1/6] Verificando dependencias y headers del kernel ${KERNEL_VER}...${RESET}"

need_install=0
for cmd in make gcc bc nmcli dkms qrencode; do
    command -v "$cmd" &>/dev/null || need_install=1
done
[ -d "/lib/modules/$KERNEL_VER/build" ] || need_install=1

if [ "$need_install" -eq 1 ]; then
    if command -v pacman &>/dev/null; then
        # Header package matching the running kernel flavour (linux, linux-lts, linux-zen...).
        BASE="$(cat "/usr/lib/modules/$KERNEL_VER/pkgbase" 2>/dev/null || echo linux)"
        pacman -S --needed --noconfirm base-devel bc networkmanager dkms qrencode "${BASE}-headers"
    elif command -v apt-get &>/dev/null; then
        apt-get update -qq
        apt-get install -y build-essential bc network-manager dkms qrencode "linux-headers-$KERNEL_VER"
    elif command -v dnf &>/dev/null; then
        dnf install -y make gcc bc NetworkManager dkms qrencode "kernel-devel-$KERNEL_VER"
    else
        echo -e "${RED}Distribución no soportada: instalá make, gcc, bc, NetworkManager, dkms, qrencode y los headers de $KERNEL_VER.${RESET}"
        exit 1
    fi
fi
[ -d "/lib/modules/$KERNEL_VER/build" ] || {
    echo -e "${RED}Faltan los headers de $KERNEL_VER (¿actualizaste el kernel sin reiniciar? Reiniciá y repetí).${RESET}"
    exit 1
}
echo -e "${GREEN}✓ Dependencias y headers listos.${RESET}"

# --- [2/6] Configuración del kernel -----------------------------------------------------
STEP="[2/6] configuración del kernel"
echo -e "\n${BOLD}${CYAN}[2/6] Bloqueando rtl8xxxu y desactivando ahorro de energía USB...${RESET}"
install -m 644 "$SCRIPT_DIR/config/8188eu.conf" /etc/modprobe.d/8188eu.conf
install -m 644 "$SCRIPT_DIR/config/blacklist-rtl8xxxu.conf" /etc/modprobe.d/blacklist-rtl8xxxu.conf
install -m 644 "$SCRIPT_DIR/config/99-ip-forward.conf" /etc/sysctl.d/99-ip-forward.conf
sysctl -w net.ipv4.ip_forward=1 >/dev/null
echo -e "${GREEN}✓ Configuración aplicada.${RESET}"

# --- [3/6] Driver vía DKMS (con respaldo manual) ----------------------------------------
STEP="[3/6] compilación del driver"
echo -e "\n${BOLD}${CYAN}[3/6] Compilando e instalando el driver (DKMS: sobrevive a actualizaciones de kernel)...${RESET}"
# Quitar instalaciones manuales previas para evitar dos copias del módulo.
rm -f "/lib/modules/$KERNEL_VER/kernel/drivers/net/wireless/8188eu.ko"

if (cd "$SCRIPT_DIR/driver" && make clean >/dev/null 2>&1 || true; bash ./dkms-install.sh); then
    echo -e "${GREEN}✓ Driver registrado en DKMS.${RESET}"
else
    echo -e "${YELLOW}DKMS falló; usando instalación manual (tras actualizar el kernel ejecutá 'baliza rebuild').${RESET}"
    (
        cd "$SCRIPT_DIR/driver"
        make clean >/dev/null 2>&1 || true
        make -j"$(nproc)"
        [ -f 8188eu.ko ] || { echo -e "${RED}Error fatal: la compilación del módulo falló.${RESET}"; exit 1; }
        strip --strip-unneeded 8188eu.ko
        DEST="/lib/modules/$KERNEL_VER/kernel/drivers/net/wireless/"
        mkdir -p "$DEST"
        install -p -m 644 8188eu.ko "$DEST"
        depmod -a
    )
    echo -e "${GREEN}✓ Módulo 8188eu instalado para $KERNEL_VER.${RESET}"
fi

# --- [4/6] CLI ---------------------------------------------------------------------------
STEP="[4/6] instalación de la CLI"
echo -e "\n${BOLD}${CYAN}[4/6] Instalando el comando 'baliza'...${RESET}"
install -m 755 "$SCRIPT_DIR/bin/baliza" /usr/local/bin/baliza
ln -sf /usr/local/bin/baliza /usr/local/bin/airforge
ln -sf /usr/local/bin/baliza /usr/local/bin/hotspot
echo -e "${GREEN}✓ Comando 'baliza' (alias 'airforge', 'hotspot') instalado.${RESET}"

# --- [5/6] Servicio ---------------------------------------------------------------------
STEP="[5/6] servicio systemd"
echo -e "\n${BOLD}${CYAN}[5/6] Instalando servicio systemd...${RESET}"
install -m 644 "$SCRIPT_DIR/config/baliza.service" /etc/systemd/system/baliza.service
ln -sf /etc/systemd/system/baliza.service /etc/systemd/system/airforge.service
ln -sf /etc/systemd/system/baliza.service /etc/systemd/system/hotspot.service
systemctl daemon-reload
echo -e "${GREEN}✓ Servicio configurado (activalo en el arranque con: baliza service enable).${RESET}"

# --- [6/6] Primer arranque --------------------------------------------------------------
STEP="[6/6] activación del punto de acceso"
echo -e "\n${BOLD}${CYAN}[6/6] Detectando adaptador, creando la red y activándola...${RESET}"
/usr/local/bin/baliza setup

if /usr/local/bin/baliza detect-iface &>/dev/null; then
    # No fatal: si el adaptador no está enchufado, la instalación igual queda completa.
    if /usr/local/bin/baliza on; then
        echo -e "\n${BOLD}${GREEN}══════════ ¡LISTO! Escaneá para conectarte ══════════${RESET}"
        /usr/local/bin/baliza qr --show-secret || true
    else
        echo -e "${YELLOW}El AP no pudo activarse; ejecutá: baliza doctor --fix${RESET}"
    fi
else
    echo -e "${YELLOW}No se detectó ningún adaptador Wi-Fi. Conectalo y ejecutá: ${BOLD}baliza on${RESET}"
fi

echo -e "\n${BOLD}${GREEN}✓ Baliza instalado.${RESET}  Comandos útiles:"
echo -e "  ${BOLD}baliza status${RESET}   panel de estado     ${BOLD}baliza qr${RESET}      QR para el teléfono"
echo -e "  ${BOLD}baliza doctor --fix${RESET}  repara problemas   ${BOLD}baliza config <ssid>${RESET}  cambia nombre/clave"
