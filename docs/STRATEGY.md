# AirForge / Baliza — Estrategia de Producto y Camino a Valor

> **Aclaración de honestidad:** el valor de una empresa lo fija el mercado (ingresos, crecimiento, retención, defensibilidad), no el contenido de un repositorio. Este documento no declara ninguna valuación: define la **tesis**, las **etapas** y los **KPIs verificables** que un inversor o comprador estratégico exigiría para tomar en serio una cifra del orden de USD 200 M. Toda cifra de mercado aquí marcada como *[validar]* es una hipótesis a confirmar con datos propios, no un hecho.

## 1. Tesis

Cientos de millones de adaptadores Wi-Fi USB baratos (Realtek, MediaTek, Ralink) quedan **inutilizables o inestables** en cada ciclo de kernel de Linux por rupturas de API (`cfg80211`, timers, `wireless_dev`). Hoy esa brecha la cubren forks de la comunidad sin garantías, sin pruebas y sin soporte.

**AirForge** convierte esa brecha en un producto: *drivers que no se rompen + un plano de control que los opera*.

| Capa | Qué es | Estado |
| :--- | :--- | :--- |
| **1. Driver Compatibility Engine** | Parches versionados y probados por rango de kernel, reconstrucción automática vía DKMS | ✅ RTL8188EUS (parches 0001-0005) |
| **2. Baliza Agent** | CLI/daemon: AP, NAT, QR, telemetría de clientes, salida `--json` | ✅ v1.2 · `--json` / secretos enmascarados en esta rama |
| **3. Control Plane (nube)** | Flota de APs: inventario, política, alertas, actualización de drivers por kernel | ⬜ No iniciado |

## 2. Por qué podría ser defendible (moat a construir)

1. **Matriz de compatibilidad propietaria**: histórico de qué parche funciona en qué kernel × chipset × distro. Es un dataset que crece con cada release del kernel y es costoso de replicar.
2. **CI contra kernels reales**: compilar y probar automáticamente contra cada `-rc` y estable (hoy la CI solo valida scripts; ver hitos).
3. **Telemetría opt-in de campo**: qué hardware falla, dónde y por qué.
4. **Distribución**: paquetes nativos (AUR, `.deb`, `.rpm`, Flatpak-helper) y presencia en distros/imágenes de Raspberry Pi/IoT.

## 3. Modelo de negocio (hipótesis)

| Segmento | Oferta | Cobro |
| :--- | :--- | :--- |
| Comunidad / makers | Núcleo GPL-2.0 gratuito | — (embudo) |
| Integradores / ISPs pequeños / IoT | Soporte con SLA, parches por contrato, builds firmados | Suscripción por flota |
| OEM / fabricantes de dispositivos embebidos | Mantenimiento de drivers out-of-tree por kernel LTS | Licencia de servicio anual |
| Empresas | Control plane: inventario, auditoría, actualización remota | SaaS por dispositivo/mes |

*Nota de licencia:* el driver es GPL-2.0 (heredado de `aircrack-ng/rtl8188eus`). El valor comercial **no** está en cerrar el código, sino en soporte, matriz de compatibilidad, firma/entrega y el control plane.

## 4. Hitos con KPIs verificables

| Fase | Objetivo | KPI de salida |
| :--- | :--- | :--- |
| **0 — Credibilidad técnica** (esta rama) | Sin credenciales por defecto, secretos enmascarados, validación WPA2, tests, ShellCheck bloqueante | CI verde bloqueante; 0 contraseñas compartidas; tests automatizados |
| **1 — CI de kernels** | Matriz de build para kernels LTS + estable + `-rc` en contenedores | ≥ 95 % de builds verdes por rango soportado; badge público de compatibilidad |
| **2 — Distribución** | Paquete AUR + `.deb` + `.rpm`; releases firmadas (cosign/GPG) con SBOM | Instalación en 1 comando en 3 distros; releases reproducibles |
| **3 — Multi-chipset** | RTL8812AU/8821AU/8811CU, MT7601U/RT5370 (ver [ROADMAP](ROADMAP.md)) | ≥ 5 chipsets con tests de humo en hardware real |
| **4 — Tracción** | Adopción medible | Instalaciones activas, estrellas/forks orgánicos, ≥ 10 integradores piloto *[validar]* |
| **5 — Control Plane MVP** | API + agente con enrolamiento mTLS | ≥ 3 clientes pagos; retención y NRR medidos |
| **6 — Escala** | Ventas a OEM/ISP | ARR recurrente demostrable y creciente |

Referencia de orden de magnitud (ilustrativa, no promesa): con múltiplos habituales de software de infraestructura, una valuación de USD 200 M requiere típicamente **ingresos recurrentes de decenas de millones de dólares anuales con alto crecimiento**. Hoy el proyecto está en la Fase 0-1: el camino es de años y depende de ejecución comercial, no solo técnica.

## 5. Riesgos y deuda a resolver

| Riesgo | Mitigación |
| :--- | :--- |
| **Licencias**: firmware Realtek embebido (`hal8188e_*_fw`) y procedencia del código upstream | Auditoría legal; documentar origen y términos de redistribución; evitar prometer relicenciamiento |
| **Dependencia de hardware legado** (802.11n, 2.4 GHz, WPA2 solamente) | Priorizar chipsets con WPA3/5 GHz en Fase 3 |
| **Seguridad de un módulo de kernel out-of-tree** | Fuzzing de rutas `cfg80211`, firmas de módulo, política de divulgación (ver [SECURITY.md](../SECURITY.md)) |
| **Parches locales sin consolidar** | Mantener `patches/` como fuente de verdad con CI que los aplique contra el árbol |
| **Documentación declarativa sin verificación** | Cada afirmación (“probado en X”) debe tener un job de CI o un reporte reproducible |

## 6. Qué cambió en esta rama (Fase 0)

- **Eliminadas contraseñas por defecto compartidas** (`Central1985` como *fallback* en CLI y `ConexionSegura2026!` en el instalador). El instalador ahora genera una clave única por instalación.
- `baliza status` / `qr` **enmascaran** la clave salvo `--show-secret`.
- `baliza config` valida SSID (1-32 bytes), clave WPA2 (8-63 ASCII) y canal (1-13) y puede leer la clave sin eco (`-` o `BALIZA_PSK`) para no dejarla en el historial.
- Payload QR con **escape** de caracteres reservados (`\ ; , : "`).
- Salida `--json` para `clients` (base de la API del agente).
- **Verificado**: el driver compila contra el kernel local `7.3.11-arch1-2` (módulo `8188eu.ko` generado, 16 s).
- `.github/workflows/kernel-matrix.yml`: build semanal y por PR contra headers de Ubuntu, Arch y Fedora (inicio de la Fase 1).
- `packaging/arch/PKGBUILD`: paquete DKMS para Arch (inicio de la Fase 2).
- `tests/run.sh` (26 aserciones) + CI con **ShellCheck bloqueante** y verificación de higiene de secretos.
