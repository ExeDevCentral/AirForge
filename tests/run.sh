#!/usr/bin/env bash
# Dependency-free unit tests for bin/baliza helpers and CLI behaviour.
# Usage: tests/run.sh   (exit code != 0 on any failure)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

# shellcheck source=../bin/baliza
source "$ROOT/bin/baliza"
set +e # the CLI enables errexit; tests assert on return codes explicitly

assert_eq() { # name expected actual
    if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else
        FAIL=$((FAIL + 1)); printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3"
    fi
}
assert_ok() { # name cmd...
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL (expected success): %s\n' "$name"; fi
}
assert_fail() { # name cmd...
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then FAIL=$((FAIL + 1)); printf 'FAIL (expected failure): %s\n' "$name"; else PASS=$((PASS + 1)); fi
}

# --- QR payload escaping (Wi-Fi Alliance spec: \ ; , : ") ---------------------
assert_eq "qr plain" "MiRed" "$(wifi_qr_escape 'MiRed')"
assert_eq "qr semicolon" 'a\;b' "$(wifi_qr_escape 'a;b')"
assert_eq "qr all reserved" 'a\\b\;c\,d\:e\"f' "$(wifi_qr_escape 'a\b;c,d:e"f')"

# --- JSON escaping -----------------------------------------------------------
assert_eq "json quote" 'x\"y' "$(json_escape 'x"y')"
assert_eq "json backslash" 'x\\y' "$(json_escape 'x\y')"

# --- Secret masking ----------------------------------------------------------
assert_eq "mask length" "********" "$(mask_secret hunter22)"
assert_eq "mask empty" "(sin configurar)" "$(mask_secret '')"

# --- Validation --------------------------------------------------------------
assert_ok   "psk 8 chars" validate_psk "12345678"
assert_ok   "psk 63 chars" validate_psk "$(printf 'a%.0s' {1..63})"
assert_fail "psk 7 chars" validate_psk "1234567"
assert_fail "psk 64 chars" validate_psk "$(printf 'a%.0s' {1..64})"
assert_fail "psk non-ascii" validate_psk "contraseñaX1"
assert_ok   "ssid 32 bytes" validate_ssid "$(printf 'a%.0s' {1..32})"
assert_fail "ssid 33 bytes" validate_ssid "$(printf 'a%.0s' {1..33})"
assert_fail "ssid empty" validate_ssid ""
assert_ok   "channel 1" validate_channel 1
assert_ok   "channel 13" validate_channel 13
assert_fail "channel 0" validate_channel 0
assert_fail "channel 14" validate_channel 14
assert_fail "channel text" validate_channel "six"

# --- Autodetección de interfaz (sysfs falso) -----------------------------------
FAKE="$(mktemp -d)"
mk_if() { # name driver
    mkdir -p "$FAKE/class/net/$1/wireless" "$FAKE/drivers/$2" "$FAKE/class/net/$1/device"
    ln -s "$FAKE/drivers/$2" "$FAKE/class/net/$1/device/driver"
}
assert_fail "detect: sin interfaces" env BALIZA_SYSFS="$FAKE" bash -c "source '$ROOT/bin/baliza'; detect_iface"
mkdir -p "$FAKE/class/net/lo"; : # interfaz no inalámbrica: se ignora
mk_if wlp3s0 iwlwifi
assert_eq "detect: fallback wifi genérico" "wlp3s0" "$(BALIZA_SYSFS="$FAKE" detect_iface)"
mk_if wlx00e04c123456 rtl8xxxu
assert_eq "detect: prefiere rtl8xxxu a genérico" "wlx00e04c123456" "$(BALIZA_SYSFS="$FAKE" detect_iface)"
mk_if wlxdeadbeef0001 8188eu
assert_eq "detect: prefiere 8188eu (nombre wlx...)" "wlxdeadbeef0001" "$(BALIZA_SYSFS="$FAKE" detect_iface)"
rm -rf "$FAKE"

# --- Generador de clave ------------------------------------------------------
G1="$(generate_psk)"; G2="$(generate_psk)"
assert_eq "psk generada: 16 chars" "16" "${#G1}"
assert_ok "psk generada: válida WPA2" validate_psk "$G1"
[ "$G1" != "$G2" ] && PASS=$((PASS + 1)) || { FAIL=$((FAIL + 1)); echo "FAIL: psk repetida"; }

# --- Regression: no shared default credentials anywhere ----------------------
assert_fail "no hardcoded fallback psk in CLI" grep -rnE 'Central[1]985|Conexion[S]egura2026' "$ROOT/bin" "$ROOT/install.sh"

# --- CLI: config rejects invalid input before touching NetworkManager --------
STUB="$(mktemp -d)"
printf '#!/usr/bin/env bash\necho "nmcli should not be called" >&2; exit 99\n' >"$STUB/nmcli"
chmod +x "$STUB/nmcli"
assert_fail "config short psk" env PATH="$STUB:$PATH" "$ROOT/bin/baliza" config MiRed corta 6
assert_fail "config bad channel" env PATH="$STUB:$PATH" "$ROOT/bin/baliza" config MiRed ClaveSegura123 99

# --- CLI: qr refuses to run without a configured profile ---------------------
printf '#!/usr/bin/env bash\nexit 1\n' >"$STUB/nmcli"
assert_fail "qr without profile" env PATH="$STUB:$PATH" "$ROOT/bin/baliza" qr

# --- CLI: status masks secrets by default ------------------------------------
cat >"$STUB/nmcli" <<'NM'
#!/usr/bin/env bash
case "$*" in
    *802-11-wireless.ssid*) echo "LabNet" ;;
    *802-11-wireless-security.psk*) echo "SuperSecret99" ;;
    *802-11-wireless.channel*) echo "6" ;;
    *802-11-wireless.band*) echo "bg" ;;
esac
NM
out="$(env PATH="$STUB:$PATH" "$ROOT/bin/baliza" status 2>&1)"
case "$out" in *SuperSecret99*) FAIL=$((FAIL + 1)); echo "FAIL: status leaked psk" ;; *) PASS=$((PASS + 1)) ;; esac
out="$(env PATH="$STUB:$PATH" "$ROOT/bin/baliza" status --show-secret 2>&1)"
case "$out" in *SuperSecret99*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); echo "FAIL: --show-secret did not reveal psk" ;; esac

rm -rf "$STUB"
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
