# Antivirus Disabler

Script de PowerShell con interfaz de consola (TUI) que desactiva temporalmente Windows Defender y otros antivirus de terceros detectados en el equipo, y los reactiva automáticamente al terminar el tiempo indicado.

```
 █████╗ ███╗   ██╗████████╗██╗██╗   ██╗██╗██████╗ ██╗   ██╗███████╗
██╔══██╗████╗  ██║╚══██╔══╝██║██║   ██║██║██╔══██╗██║   ██║██╔════╝
███████║██╔██╗ ██║   ██║   ██║██║   ██║██║██████╔╝██║   ██║███████╗
██╔══██║██║╚██╗██║   ██║   ██║╚██╗ ██╔╝██║██╔══██╗██║   ██║╚════██║
██║  ██║██║ ╚████║   ██║   ██║ ╚████╔╝ ██║██████╔╝╚██████╔╝███████║
╚═╝  ╚═╝╚═╝  ╚═══╝   ╚═╝   ╚═╝  ╚═══╝  ╚═╝╚═════╝  ╚═════╝ ╚══════╝
                         DISABLER
```

## Qué hace

- Muestra un banner en consola y pregunta cuánto tiempo quieres desactivar la protección.
- Acepta duraciones como `20s`, `1m`, `2h`, `1.5h` o `1h30m` (máximo 24 horas).
- Detecta y desactiva Windows Defender:
  - Desactiva las tareas programadas de Windows Defender.
  - Escribe las políticas de registro de Defender.
  - Aplica preferencias con `Set-MpPreference` (protección en tiempo real, análisis de scripts, comportamiento, red, unidades extraíbles, etc.).
  - Detiene y desactiva los servicios `WinDefend`, `WdNisSvc`, `Sense`, `WdFilter` y `WdBoot`.
- Detecta antivirus de terceros por nombre, nombre visible o ruta del servicio (Avast, AVG, Avira, Kaspersky, ESET, Bitdefender, Malwarebytes, McAfee, Norton, Sophos, Webroot, Panda, VIPRE, F-Secure, G Data, K7, Comodo, DrWeb, Emsisoft, Adaware, BullGuard, CrowdStrike, SentinelOne, Cylance, Carbon Black, FireEye, Traps, entre otros) y también los detiene y desactiva.
- Guarda un respaldo completo antes de tocar el sistema:
  - Preferencias de Defender.
  - Estado de tareas programadas.
  - Servicios con su tipo de inicio y si estaban corriendo.
  - Valores previos del registro.
- Crea la tarea programada `AVFreeze-Restore` como `SYSTEM` para restaurar todo automáticamente al vencer el tiempo, incluso si cierras la ventana.
- Muestra una barra de progreso en vivo con el tiempo restante.
- Al finalizar restaura servicios, tareas, registro y preferencias, y archiva el respaldo.
- Si se interrumpe una ejecución anterior, restaura el estado pendiente antes de empezar de nuevo.

## Cómo ejecutarlo

### Sin descargar el archivo (directo desde GitHub)

Abre PowerShell y ejecuta:

```powershell
powershell -ExecutionPolicy Bypass -Command "Invoke-Expression (Invoke-RestMethod 'https://raw.githubusercontent.com/ps1coseado/Antivirus-Disabler/main/AntivirusDisabler.ps1')"
```

El script se elevará automáticamente a administrador mediante UAC y abrirá la consola con la interfaz.

### Descargando el archivo

```powershell
git clone https://github.com/ps1coseado/Antivirus-Disabler.git
cd Antivirus-Disabler
powershell -ExecutionPolicy Bypass -File .\AntivirusDisabler.ps1
```

También puedes descargar `AntivirusDisabler.ps1` y ejecutarlo con:

```powershell
powershell -ExecutionPolicy Bypass -File .\AntivirusDisabler.ps1
```

## Uso

1. El script pide permisos de administrador (UAC).
2. Escribe `S` para continuar.
3. Indica el tiempo, por ejemplo `20s`, `5m`, `1h` o `1h30m`.
4. El script desactiva los componentes encontrados y muestra cuáles fueron desactivados.
5. La barra de progreso avanza hasta llegar al 100 %.
6. Al terminar, restaura automáticamente el estado original del antivirus.

## Restauración automática

Antes de aplicar cualquier cambio, se registra la tarea programada `AVFreeze-Restore` con una copia persistente del script en `C:\ProgramData\AVFreeze\AntivirusDisabler.ps1`. Al cumplirse el tiempo, la tarea ejecuta:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\ProgramData\AVFreeze\AntivirusDisabler.ps1" -Restore
```

La restauración reactiva las tareas de Defender, devuelve los valores del registro, restaura los servicios a su tipo de inicio original, los vuelve a iniciar si estaban corriendo y reaplica las preferencias originales.

## Requisitos y notas

- Windows 10 u 11 con PowerShell 5.1 o superior.
- Permisos de administrador (el script solicita elevación por UAC).
- Si **Tamper Protection** de Windows Defender está activo, Windows bloquea los cambios de Defender y el script lo indicará con `[!]`. Desactiva esa protección temporalmente si quieres que el bloqueo de Defender se aplique por completo.
- Algunos antivirus de terceros tienen autoprotección y no permiten detener su servicio aunque se ejecute como administrador; en ese caso el script lo reporta.
- Logs: `C:\ProgramData\AVFreeze\avfreeze.log`
- Respaldo activo: `C:\ProgramData\AVFreeze\backup.json`

## Créditos

Hecho por [@psicoseado](https://github.com/ps1coseado).
