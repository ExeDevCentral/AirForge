#!/usr/bin/env bash
# ==============================================================================
# Baliza 📡 Automated System Installer & Kernel Port Orchestrator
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

echo -e "${CYAN}${BOLD}"
cat << "EOF"
    ____        ___                
   / __ )____ _/ (_)___  ____ _    
  / __  / __ `/ / /_  / / __ `/    
 / /_/ / /_/ / / / / /_/ /_/ /     
/_____/\__,_/_/_/ /___/\__,_/      
     BALIZA AUTOMATED INSTALLER v1.2.0
EOF
echo -e "${RESET}"

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: Este instalador requiere privilegios de administrador.${RESET}"
    echo -e "Ejecute: ${BOLD}sudo ./install.sh${RESET}"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KERNEL_VER="$(uname -r)"

echo -e "${BOLD}${CYAN}[1/6] Verificando dependencias del sistema...${RESET}"
MISSING_PKGS=()
for cmd in make gcc bc nmcli; do
    if ! command -v "$cmd" &>/dev/null; then
        MISSING_PKGS+=("$cmd")
    fi
done

if [ ${#MISSING_PKGS[@]} -gt 0 ]; then
    echo -e "${YELLOW}Faltan herramientas esenciales: ${MISSING_PKGS[*]}${RESET}"
    if command -v pacman &>/dev/null; then
        echo -e "Instalando en Arch Linux / EndeavourOS..."
        pacman -S --needed --noconfirm base-devel bc networkmanager dkms linux-headers qrencode
    elif command -v apt-get &>/dev/null; then
        echo -e "Instalando en Debian/Ubuntu..."
        apt-get update && apt-get install -y build-essential bc network-manager dkms "linux-headers-$KERNEL_VER" qrencode
    elif command -v dnf &>/dev/null; then
        echo -e "Instalando en Fedora/RHEL..."
        dnf install -y make gcc bc NetworkManager dkms "kernel-devel-$KERNEL_VER" qrencode
    else
        echo -e "${RED}Por favor instale manualmente: ${MISSING_PKGS[*]} y cabeceras del kernel.${RESET}"
        exit 1
    fi
else
    echo -e "${GREEN}✓ Todas las dependencias base están satisfechas.${RESET}"
fi

echo ""
echo -e "${BOLD}${CYAN}[2/6] Configurando optimizaciones del kernel y blacklist...${RESET}"
install -m 644 "$SCRIPT_DIR/config/8188eu.conf" /etc/modprobe.d/8188eu.conf
install -m 644 "$SCRIPT_DIR/config/blacklist-rtl8xxxu.conf" /etc/modprobe.d/blacklist-rtl8xxxu.conf
install -m 644 "$SCRIPT_DIR/config/99-ip-forward.conf" /etc/sysctl.d/99-ip-forward.conf
sysctl -w net.ipv4.ip_forward=1 >/dev/null
echo -e "${GREEN}✓ Módulo rtl8xxxu bloqueado y ahorro de energía desactivado.${RESET}"

echo ""
echo -e "${BOLD}${CYAN}[3/6] Compilando e instalando el controlador optimizado...${RESET}"
cd "$SCRIPT_DIR/driver"
make clean >/dev/null 2>&1 || true
make -j"$(nproc)"

if [ ! -f "8188eu.ko" ]; then
    echo -e "${RED}Error fatal: La compilación del módulo falló.${RESET}"
    exit 1
fi

strip --strip-unneeded 8188eu.ko
DEST_DIR="/lib/modules/$KERNEL_VER/kernel/drivers/net/wireless/"
mkdir -p "$DEST_DIR"
install -p -m 644 8188eu.ko "$DEST_DIR"
depmod -a
echo -e "${GREEN}✓ Módulo 8188eu instalado exitosamente para kernel $KERNEL_VER.${RESET}"

echo ""
echo -e "${BOLD}${CYAN}[4/6] Instalando utilidad CLI 'baliza' y alias de compatibilidad...${RESET}"
install -m 755 "$SCRIPT_DIR/bin/baliza" /usr/local/bin/baliza
ln -sf /usr/local/bin/baliza /usr/local/bin/airforge
ln -sf /usr/local/bin/baliza /usr/local/bin/hotspot
echo -e "${GREEN}✓ Comando 'baliza' (y alias 'airforge', 'hotspot') disponibles en /usr/local/bin/.${RESET}"

echo ""
echo -e "${BOLD}${CYAN}[5/6] Instalando servicio de inicio automático systemd...${RESET}"
install -m 644 "$SCRIPT_DIR/config/baliza.service" /etc/systemd/system/baliza.service
ln -sf /etc/systemd/system/baliza.service /etc/systemd/system/airforge.service
ln -sf /etc/systemd/system/baliza.service /etc/systemd/system/hotspot.service
systemctl daemon-reload
echo -e "${GREEN}✓ Servicio systemd configurado.${RESET}"

echo ""
echo -e "${BOLD}${CYAN}[6/6] Cargando módulo y activando punto de acceso...${RESET}"
modprobe -r rtl8xxxu 2>/dev/null || true
modprobe 8188eu 2>/dev/null || true

# Configurar conexión NetworkManager por defecto si no existe
if ! nmcli connection show Hotspot &>/dev/null; then
    echo -e "Creando perfil de conexión Hotspot en NetworkManager..."
    nmcli connection add type wifi ifname wlan0 con-name Hotspot autoconnect no ssid "Baliza-WiFi"
    nmcli connection modify Hotspot 802-11-wireless.mode ap 802-11-wireless.band bg 802-11-wireless.channel 6
    nmcli connection modify Hotspot 802-11-wireless-security.key-mgmt wpa-psk 802-11-wireless-security.proto rsn 802-11-wireless-security.pairwise ccmp 802-11-wireless-security.group ccmp
    # Unique per-install passphrase (never a shared default): 16 chars from a 62-symbol alphabet.
    GENERATED_PSK="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 16 || true)"
    nmcli connection modify Hotspot 802-11-wireless-security.psk "$GENERATED_PSK"
    nmcli connection modify Hotspot ipv4.method shared
fi

nmcli connection up Hotspot >/dev/null 2>&1 || true

echo ""
echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════════════════════${RESET}"
echo -e "${BOLD}${GREEN}        ¡BALIZA INSTALADO Y ACTIVADO CON ÉXITO!                  ${RESET}"
echo -e "${BOLD}${GREEN}══════════════════════════════════════════════════════════════════${RESET}"
echo -e "Podés gestionar tu red con el comando:"
echo -e "  ${BOLD}${CYAN}baliza status${RESET}     -> Ver panel HUD de la red y clientes"
echo -e "  ${BOLD}${CYAN}baliza qr${RESET}         -> Ver código QR para conectar el teléfono"
echo -e "  ${BOLD}${CYAN}baliza monitor${RESET}    -> Monitor dinámico en vivo"
echo -e "  ${BOLD}${CYAN}baliza help${RESET}       -> Ver todos los comandos disponibles"
echo ""
if [ -n "${GENERATED_PSK:-}" ]; then
    echo -e "${BOLD}${YELLOW}Contraseña WPA2 generada para esta instalación (se muestra una sola vez):${RESET}"
    echo -e "  ${BOLD}${GENERATED_PSK}${RESET}"
    echo -e "Cambiala con: ${BOLD}baliza config <ssid>${RESET}  |  Verla de nuevo: ${BOLD}baliza status --show-secret${RESET}"
    echo ""
fi
