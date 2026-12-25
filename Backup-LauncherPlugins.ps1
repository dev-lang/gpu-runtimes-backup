<#
===============================================================================
 Backup-LauncherPlugins.ps1
 Backup de los repositorios (y binarios de release) de los plugins/componentes
 de un manager tipo OptiScaler (DLSS / FSR / XeSS / frame-gen).

 Qué hace, por cada entrada:
   1) MIRROR COMPLETO del repo de GitHub  -> <BackupRoot>\repos\<owner>__<repo>.git
      (git clone --mirror: TODO el historial, branches y tags. Re-ejecutable:
       si ya existe, hace 'git remote update --prune' para actualizar.)
   2) BINARIOS de release                 -> <BackupRoot>\releases\<Name>\<tag>\
      (assets de la última release; o de un tag fijo si lo seteás en $Plugins)
   3) Agility SDK (no es repo)            -> <BackupRoot>\nuget\  (paquete .nupkg)

 Al final escribe un manifest (CSV + JSON) con commit HEAD, tag y tamaños, y
 un resumen en pantalla. Pensado para correr en TU PC (Windows), sin depender
 del chat. Se puede re-correr cuando quieras para refrescar el backup.

 REQUISITOS:
   - git en el PATH            (https://git-scm.com/download/win  o  winget install Git.Git)
   - PowerShell 5.1+ (el de Windows 11 alcanza) o PowerShell 7
   - Conexión a internet (GitHub + nuget.org)

 USO:
   powershell -ExecutionPolicy Bypass -File .\Backup-LauncherPlugins.ps1
   powershell -ExecutionPolicy Bypass -File .\Backup-LauncherPlugins.ps1 -BackupRoot "D:\backup-plugins" -SkipReleases
   # Para subir el límite de la API de GitHub (60 req/h sin token):
   #   $env:GITHUB_TOKEN = "ghp_xxx"   antes de correr el script (un PAT clásico sin scopes alcanza)

 COMPONENTES QUE NO SE PUEDEN BAJAR SOLOS (ver README):
   - DLSS 5 Neural Rendering (RTX 50, firmado por NVIDIA): viene con el driver /
     el SDK oficial de NVIDIA (queda cubierto por los assets de NVIDIA/DLSS).
   - DLSS Ray Reconstruction: no es repo aparte; va dentro de NVIDIA/DLSS + Streamline.
===============================================================================
#>

[CmdletBinding()]
param(
    [string] $BackupRoot = (Join-Path (Get-Location) ("launcher-plugins-backup_" + (Get-Date -Format 'yyyyMMdd_HHmmssfff'))),
    [switch] $SkipMirrors,      # no clonar/actualizar repos git
    [switch] $SkipReleases,     # no bajar binarios de release
    [switch] $SkipNuGet,        # no bajar el Agility SDK (nupkg)
    [switch] $AllReleases       # bajar TODAS las releases, no solo la última
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# --- Configuración de plugins -------------------------------------------------
# Tag:       dejá $null para "última release". Poné un tag exacto (ej 'v1.7.3')
#            si querés clavar la versión que tenés instalada.
# Releases:  $false si el repo no tiene releases con binarios.
$Plugins = @(
    @{ Name='SDL3';                  Repo='libsdl-org/SDL';                          Releases=$true;  Tag=$null; Note='SDL3 3.4.20' }
    @{ Name='NVIDIA-DLSS';           Repo='NVIDIA/DLSS';                             Releases=$true;  Tag=$null; Note='DLSS 310.9.16 (+ Ray Reconstruction; runtime NR firmado RTX50 suele venir aca)' }
    @{ Name='NVIDIA-Streamline';     Repo='NVIDIA-RTX/Streamline';                   Releases=$true;  Tag=$null; Note='Streamline 2.14.16 (Reflex / DLSS-G)' }
    @{ Name='NVIDIA-Streamline-old'; Repo='NVIDIAGameWorks/Streamline';              Releases=$false; Tag=$null; Note='Repo viejo/archivado (solo por historial)' }
    @{ Name='NVIDIA-Reflex';         Repo='NVIDIA-RTX/Reflex';                       Releases=$true;  Tag=$null; Note='Reflex 2 Frame Warp 310.7' }
    @{ Name='AMD-FidelityFX-SDK';    Repo='GPUOpen-LibrariesAndSDKs/FidelityFX-SDK'; Releases=$true;  Tag=$null; Note='AMD FidelityFX 2.4.0' }
    @{ Name='Intel-XeSS';            Repo='intel/xess';                              Releases=$true;  Tag=$null; Note='Intel XeSS 3.0.2' }
    @{ Name='DLSS-INT8-dlssg_sm86';  Repo='sdli1995/dlssg_for_sm86';                 Releases=$true;  Tag=$null; Note='DLSS INT8 Accelerator 0.4.3-BUGFIX2' }
    @{ Name='MFG-Unlocker';          Repo='dashdogy/MFG-Unlocker';                   Releases=$true;  Tag=$null; Note='Universal MFG-Unlocker 1.7.3 (tu paste decia dashdoggy)' }
    @{ Name='OpenDLSS-NR';           Repo='maanHimself/OpenDLSS-NR';                 Releases=$true;  Tag=$null; Note='DLSS 5 Neural Rendering OpenNR (reimplementacion MIT)' }
    @{ Name='RHI-ShortFuse';         Repo='RankFTW/RHI';                             Releases=$true;  Tag=$null; Note='Binarios NR/OpenNR (nvngx_dlssnr.dll) RTX 20/30/40' }
    @{ Name='DirectX-Headers';       Repo='microsoft/DirectX-Headers';               Releases=$false; Tag=$null; Note='Agility SDK: codigo open source mas cercano (el SDK real va por NuGet)' }
)

# Paquetes NuGet (no son repos). .nupkg es un zip: se puede abrir con 7-Zip.
$NuGetPkgs = @(
    @{ Id='Microsoft.Direct3D.D3D12'; Version='1.620.2'; Note='Direct3D 12 Agility SDK 1.620.2' }
)

# --- Infra --------------------------------------------------------------------
$ReposDir    = Join-Path $BackupRoot 'repos'
$ReleasesDir = Join-Path $BackupRoot 'releases'
$NuGetDir    = Join-Path $BackupRoot 'nuget'
$null = New-Item -ItemType Directory -Force -Path $BackupRoot,$ReposDir,$ReleasesDir,$NuGetDir

$LogFile = Join-Path $BackupRoot ("backup_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + ".log")
try { Start-Transcript -Path $LogFile -Append | Out-Null } catch {}

$apiHeaders = @{ 'User-Agent' = 'Backup-LauncherPlugins'; 'Accept' = 'application/vnd.github+json' }
if ($env:GITHUB_TOKEN) { $apiHeaders['Authorization'] = "Bearer $($env:GITHUB_TOKEN)" }

$results = New-Object System.Collections.Generic.List[object]

function Get-DirSizeMB([string]$path) {
    if (-not (Test-Path $path)) { return 0 }
    try {
        $b = (Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue |
              Measure-Object -Property Length -Sum).Sum
        return [math]::Round(($b / 1MB), 1)
    } catch { return 0 }
}

function Invoke-GitHubApi([string]$url) {
    return Invoke-RestMethod -Uri $url -Headers $apiHeaders -Method Get -ErrorAction Stop
}

# --- 1) Mirrors + releases ----------------------------------------------------
foreach ($p in $Plugins) {
    $row = [ordered]@{
        Name=$p.Name; Repo=$p.Repo; Mirror='-'; Head='-'; Tag='-'; Assets=0; SizeMB=0; Status='ok'; Detail=''
    }
    Write-Host "`n=== $($p.Name)  [$($p.Repo)] ===" -ForegroundColor Cyan
    Write-Host "    $($p.Note)" -ForegroundColor DarkGray

    $gitDir = Join-Path $ReposDir ("{0}.git" -f ($p.Repo -replace '/','__'))
    $cloneUrl = "https://github.com/$($p.Repo).git"

    # Mirror
    if (-not $SkipMirrors) {
        try {
            if (Test-Path $gitDir) {
                Write-Host "    [git] actualizando mirror..." -ForegroundColor Yellow
                git --git-dir="$gitDir" remote update --prune 2>&1 | Out-Host
            } else {
                Write-Host "    [git] clonando mirror..." -ForegroundColor Yellow
                git clone --mirror $cloneUrl "$gitDir" 2>&1 | Out-Host
            }
            if ($LASTEXITCODE -ne 0) { throw "git salio con codigo $LASTEXITCODE" }
            $row.Mirror = $gitDir
            $row.Head   = (git --git-dir="$gitDir" rev-parse --short HEAD 2>$null)
            $row.SizeMB = Get-DirSizeMB $gitDir
        } catch {
            $row.Status = 'mirror-fail'; $row.Detail = "$_"
            Write-Host "    [git] ERROR: $_" -ForegroundColor Red
        }
    }

    # Releases
    if (-not $SkipReleases -and $p.Releases) {
        try {
            $raw = $null
            if ($p.Tag) {
                $raw = Invoke-GitHubApi "https://api.github.com/repos/$($p.Repo)/releases/tags/$($p.Tag)"
            } elseif ($AllReleases) {
                $raw = Invoke-GitHubApi "https://api.github.com/repos/$($p.Repo)/releases?per_page=100"
            } else {
                $raw = Invoke-GitHubApi "https://api.github.com/repos/$($p.Repo)/releases/latest"
            }

            # Normalizar a una lista plana de releases (una por release), venga como venga
            $relList = New-Object System.Collections.Generic.List[object]
            foreach ($item in @($raw)) { if ($item -is [System.Array]) { foreach ($x in $item) { $relList.Add($x) } } else { $relList.Add($item) } }

            foreach ($rel in $relList) {
                $tag = [string]$rel.tag_name
                if (-not $tag) { $tag = 'untagged' }
                $row.Tag = $tag
                $outDir = Join-Path $ReleasesDir $p.Name
                $outDir = Join-Path $outDir $tag
                $null = New-Item -ItemType Directory -Force -Path $outDir
                foreach ($a in @($rel.assets)) {
                    $assetName = [string]$a.name
                    $assetPath = Join-Path $outDir $assetName
                    if ((Test-Path $assetPath) -and ((Get-Item $assetPath).Length -eq $a.size)) {
                        Write-Host "    [rel] ya esta: $assetName" -ForegroundColor DarkGray
                    } else {
                        Write-Host "    [rel] bajando: $assetName ($([math]::Round($a.size/1MB,1)) MB)" -ForegroundColor Green
                        Invoke-WebRequest -Uri $a.browser_download_url -OutFile $assetPath -Headers @{ 'User-Agent'='Backup-LauncherPlugins' } -UseBasicParsing
                    }
                    $row.Assets++
                }
                # Snapshot del codigo fuente de esa release (por las dudas)
                $srcZip = Join-Path $outDir ("source_{0}.zip" -f $tag)
                if (-not (Test-Path $srcZip) -and $rel.zipball_url) {
                    try { Invoke-WebRequest -Uri $rel.zipball_url -OutFile $srcZip -Headers $apiHeaders -UseBasicParsing } catch {}
                }
            }
            if ($row.Assets -eq 0 -and -not $p.Tag) { $row.Detail = 'release sin assets' }
        } catch {
            $msg = "$_"
            if ($msg -match '404') {
                $row.Detail = ('sin releases' + $(if($row.Detail){"; $($row.Detail)"}));
                Write-Host "    [rel] sin releases publicadas" -ForegroundColor DarkGray
            } else {
                if ($row.Status -eq 'ok') { $row.Status = 'rel-fail' }
                $row.Detail = $msg
                Write-Host "    [rel] ERROR: $msg" -ForegroundColor Red
            }
        }
    }

    $results.Add([pscustomobject]$row)
}

# --- 2) NuGet (Agility SDK) ---------------------------------------------------
if (-not $SkipNuGet) {
    foreach ($n in $NuGetPkgs) {
        Write-Host "`n=== NuGet: $($n.Id) $($n.Version) ===" -ForegroundColor Cyan
        $row = [ordered]@{ Name="nuget:$($n.Id)"; Repo=$n.Id; Mirror='-'; Head='-'; Tag=$n.Version; Assets=0; SizeMB=0; Status='ok'; Detail=$n.Note }
        try {
            $idLower  = $n.Id.ToLower()
            $verLower = $n.Version.ToLower()
            $url  = "https://api.nuget.org/v3-flatcontainer/$idLower/$verLower/$idLower.$verLower.nupkg"
            $dest = Join-Path $NuGetDir "$($n.Id).$($n.Version).nupkg"
            if (Test-Path $dest) {
                Write-Host "    [nuget] ya esta: $dest" -ForegroundColor DarkGray
            } else {
                Write-Host "    [nuget] bajando $url" -ForegroundColor Green
                Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing
            }
            $row.Assets = 1
            $row.SizeMB = [math]::Round((Get-Item $dest).Length/1MB,1)
        } catch {
            $row.Status = 'nuget-fail'; $row.Detail = "$_"
            Write-Host "    [nuget] ERROR: $_" -ForegroundColor Red
            Write-Host "    Verifica versiones disponibles en: https://api.nuget.org/v3-flatcontainer/$($n.Id.ToLower())/index.json" -ForegroundColor Yellow
        }
        $results.Add([pscustomobject]$row)
    }
}

# --- 3) Manifest + resumen ----------------------------------------------------
$manifestCsv  = Join-Path $BackupRoot 'manifest.csv'
$manifestJson = Join-Path $BackupRoot 'manifest.json'
$results | Export-Csv -Path $manifestCsv -NoTypeInformation -Encoding UTF8
$results | ConvertTo-Json -Depth 4 | Out-File -FilePath $manifestJson -Encoding UTF8

Write-Host "`n==================== RESUMEN ====================" -ForegroundColor Cyan
$results | Format-Table Name,Tag,Assets,SizeMB,Status,Detail -AutoSize | Out-Host
$totalMB = ($results | Measure-Object -Property SizeMB -Sum).Sum
$fails   = @($results | Where-Object { $_.Status -ne 'ok' })
Write-Host ("Total (solo mirrors+nupkg medidos): {0} MB" -f $totalMB)
Write-Host ("Backup en: {0}" -f $BackupRoot)
Write-Host ("Manifest : {0}" -f $manifestCsv)
if ($fails.Count) {
    Write-Host ("`nCon problemas: {0}" -f ($fails.Name -join ', ')) -ForegroundColor Yellow
} else {
    Write-Host "`nTodo OK." -ForegroundColor Green
}

Write-Host "`nNota: 'DLSS 5 NR firmado (RTX 50)' y 'DLSS Ray Reconstruction' no son" -ForegroundColor DarkGray
Write-Host "repos propios; van dentro del driver/SDK oficial (cubiertos por NVIDIA/DLSS)." -ForegroundColor DarkGray

try { Stop-Transcript | Out-Null } catch {}

<#
 PARA RESTAURAR un repo desde su mirror:
   git clone <BackupRoot>\repos\owner__repo.git  carpeta-destino
 El mirror tiene todos los branches y tags; el clon normal te arma el working copy.
#>
