# gpu-runtimes-backup

Script de PowerShell (consola + GUI) para respaldar los **repositorios** y los **binarios de release** de los plugins/runtimes de un manager de upscaling y frame-generation estilo OptiScaler: DLSS, FSR, XeSS, Streamline, MFG-Unlocker y otros.

Por cada componente hace un **mirror completo** del repo de GitHub (`git clone --mirror`: todo el historial, branches y tags) y descarga los **binarios de la última release**. El Direct3D 12 Agility SDK, que no es un repo, se baja como paquete NuGet.

## Requisitos
- `git` en el PATH (`winget install Git.Git`)
- Windows PowerShell 5.1 (incluido en Windows 10/11) o PowerShell 7
- Conexión a internet (GitHub + nuget.org)

## Uso

### GUI (recomendado)
Ejecutar `Backup-LauncherPlugins-GUI.bat` (doble clic). Abre una ventana con:
- lista de plugins con checkboxes,
- selector de carpeta destino y opciones (mirror, binarios de release, todas las releases, Agility SDK, token opcional),
- barra de progreso y log en vivo (el trabajo corre en segundo plano, la ventana no se bloquea),
- botón para abrir la carpeta al terminar.

El `.bat` lanza el `.ps1` evitando la asociación de archivos `.ps1` del sistema. Ambos deben quedar en la misma carpeta.

### Consola
```powershell
powershell -ExecutionPolicy Bypass -File .\Backup-LauncherPlugins.ps1
# con carpeta destino propia:
powershell -ExecutionPolicy Bypass -File .\Backup-LauncherPlugins.ps1 -BackupRoot "D:\backup-plugins"
```

Flags disponibles: `-SkipMirrors`, `-SkipReleases`, `-SkipNuGet`, `-AllReleases` (baja todas las releases en vez de solo la última).

Para subir el límite de la API de GitHub (60 pedidos/hora sin autenticar), definir `GITHUB_TOKEN` antes de ejecutar (un PAT clásico sin scopes alcanza):
```powershell
$env:GITHUB_TOKEN = "ghp_xxxxx"
```

## Qué descarga y cómo queda

```
<BackupRoot>\
  repos\      owner__repo.git     <- git clone --mirror (historial completo)
  releases\   <Plugin>\<tag>\     <- binarios de la release + source_<tag>.zip
  nuget\      *.nupkg             <- Agility SDK (un .nupkg es un zip)
  manifest.csv / manifest.json    <- resumen: commit HEAD, tag, tamaños, estado
  backup_*.log                    <- log de la corrida
```

Cada corrida crea una carpeta con marca de tiempo (`..._yyyyMMdd_HHmmssfff`). Para actualizar de forma incremental en lugar de clonar de cero, apuntar siempre al mismo `-BackupRoot`.

### Restaurar un repo desde su mirror
```powershell
git clone <BackupRoot>\repos\owner__repo.git carpeta-destino
```

## Componentes y fuentes

| Componente | Fuente |
|---|---|
| SDL3 | `libsdl-org/SDL` |
| NVIDIA DLSS | `NVIDIA/DLSS` |
| DLSS Ray Reconstruction | dentro de `NVIDIA/DLSS` + Streamline (no es repo aparte) |
| NVIDIA Reflex / Frame Warp | `NVIDIA-RTX/Reflex` |
| NVIDIA Streamline | `NVIDIA-RTX/Streamline` |
| DLSS 5 Neural Rendering (RTX 50, firmado) | binario firmado de NVIDIA (driver/SDK oficial) |
| DLSS 5 Neural Rendering (OpenNR, RTX 20/30/40) | `maanHimself/OpenDLSS-NR` + binarios de `RankFTW/RHI` |
| DLSS INT8 Accelerator | `sdli1995/dlssg_for_sm86` |
| AMD FidelityFX | `GPUOpen-LibrariesAndSDKs/FidelityFX-SDK` |
| Intel XeSS | `intel/xess` |
| Universal MFG-Unlocker | `dashdogy/MFG-Unlocker` |
| Direct3D 12 Agility SDK | NuGet `Microsoft.Direct3D.D3D12` (+ `microsoft/DirectX-Headers`) |

La lista se configura en el array `$Plugins` dentro del script. Por defecto baja la última release de cada repo; se puede fijar un `Tag` exacto por componente.

## Notas

- Algunos componentes no son repos con código fuente (DLSS 5 NR firmado, Ray Reconstruction): se documentan pero no se descargan por separado.
- Los repos grandes (SDL, Streamline, FidelityFX, XeSS) pueden pesar varios GB en modo mirror.
- El script solo respalda repositorios públicos ya existentes; no redistribuye binarios propios.

## Licencia

MIT — ver [LICENSE](LICENSE).
