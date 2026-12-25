<#
===============================================================================
 Backup-LauncherPlugins-GUI.ps1
 Versión con interfaz gráfica del backup de repos/plugins del launcher
 (DLSS / FSR / XeSS / frame-gen, estilo OptiScaler).

 - Ventana con checkboxes para elegir qué respaldar
 - Selector de carpeta destino
 - Barra de progreso + log en vivo (corre en segundo plano, no se cuelga)
 - Botón "Abrir carpeta" al terminar

 Hace lo mismo que la versión de consola: mirror completo de cada repo +
 binarios de la última release + Agility SDK (NuGet).

 USO:
   Click derecho -> "Ejecutar con PowerShell"
   o:  powershell -ExecutionPolicy Bypass -File .\Backup-LauncherPlugins-GUI.ps1

 REQUISITOS: git en el PATH · PowerShell 5.1+ (Windows 11) · internet
===============================================================================
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# --- Configuración de plugins (misma que la versión de consola) ---------------
$Plugins = @(
    @{ Name='SDL3';                  Repo='libsdl-org/SDL';                          Releases=$true;  Tag=$null }
    @{ Name='NVIDIA-DLSS';           Repo='NVIDIA/DLSS';                             Releases=$true;  Tag=$null }
    @{ Name='NVIDIA-Streamline';     Repo='NVIDIA-RTX/Streamline';                   Releases=$true;  Tag=$null }
    @{ Name='NVIDIA-Streamline-old'; Repo='NVIDIAGameWorks/Streamline';              Releases=$false; Tag=$null }
    @{ Name='NVIDIA-Reflex';         Repo='NVIDIA-RTX/Reflex';                       Releases=$true;  Tag=$null }
    @{ Name='AMD-FidelityFX-SDK';    Repo='GPUOpen-LibrariesAndSDKs/FidelityFX-SDK'; Releases=$true;  Tag=$null }
    @{ Name='Intel-XeSS';            Repo='intel/xess';                              Releases=$true;  Tag=$null }
    @{ Name='DLSS-INT8-dlssg_sm86';  Repo='sdli1995/dlssg_for_sm86';                 Releases=$true;  Tag=$null }
    @{ Name='MFG-Unlocker';          Repo='dashdogy/MFG-Unlocker';                   Releases=$true;  Tag=$null }
    @{ Name='OpenDLSS-NR';           Repo='maanHimself/OpenDLSS-NR';                 Releases=$true;  Tag=$null }
    @{ Name='RHI-ShortFuse';         Repo='RankFTW/RHI';                             Releases=$true;  Tag=$null }
    @{ Name='DirectX-Headers';       Repo='microsoft/DirectX-Headers';               Releases=$false; Tag=$null }
)
$NuGetPkgs = @(
    @{ Id='Microsoft.Direct3D.D3D12'; Version='1.620.2' }
)

# --- Form ---------------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Backup de plugins del launcher'
$form.ClientSize = New-Object System.Drawing.Size(706, 636)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

$lblDest = New-Object System.Windows.Forms.Label
$lblDest.Text = 'Carpeta destino:'; $lblDest.Location = '12,12'; $lblDest.AutoSize = $true
$form.Controls.Add($lblDest)

$txtDest = New-Object System.Windows.Forms.TextBox
$txtDest.Location = '12,32'; $txtDest.Size = '564,23'
$script:autoDefault = Join-Path (Get-Location) ('launcher-plugins-backup_' + (Get-Date -Format 'yyyyMMdd_HHmmssfff'))
$txtDest.Text = $script:autoDefault
$form.Controls.Add($txtDest)

$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text = 'Examinar…'; $btnBrowse.Location = '584,31'; $btnBrowse.Size = '110,25'
$btnBrowse.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    if (Test-Path $txtDest.Text) { $dlg.SelectedPath = $txtDest.Text }
    if ($dlg.ShowDialog() -eq 'OK') { $txtDest.Text = $dlg.SelectedPath }
})
$form.Controls.Add($btnBrowse)

$grp = New-Object System.Windows.Forms.GroupBox
$grp.Text = 'Plugins a respaldar'; $grp.Location = '12,64'; $grp.Size = '682,206'
$form.Controls.Add($grp)

$clb = New-Object System.Windows.Forms.CheckedListBox
$clb.Location = '10,20'; $clb.Size = '662,176'; $clb.CheckOnClick = $true
$clb.Font = New-Object System.Drawing.Font('Consolas', 9)
foreach ($p in $Plugins) { [void]$clb.Items.Add(('{0,-24} {1}' -f $p.Name, $p.Repo), $true) }
$grp.Controls.Add($clb)

# Opciones
$chkMirror = New-Object System.Windows.Forms.CheckBox
$chkMirror.Text = 'Mirror completo (historial, branches, tags)'; $chkMirror.Location = '12,278'; $chkMirror.AutoSize = $true; $chkMirror.Checked = $true
$form.Controls.Add($chkMirror)

$chkReleases = New-Object System.Windows.Forms.CheckBox
$chkReleases.Text = 'Bajar binarios de la última release'; $chkReleases.Location = '12,300'; $chkReleases.AutoSize = $true; $chkReleases.Checked = $true
$form.Controls.Add($chkReleases)

$chkAll = New-Object System.Windows.Forms.CheckBox
$chkAll.Text = 'Bajar TODAS las releases (más pesado)'; $chkAll.Location = '12,322'; $chkAll.AutoSize = $true
$form.Controls.Add($chkAll)

$chkNuget = New-Object System.Windows.Forms.CheckBox
$chkNuget.Text = 'Bajar Agility SDK (NuGet)'; $chkNuget.Location = '380,278'; $chkNuget.AutoSize = $true; $chkNuget.Checked = $true
$form.Controls.Add($chkNuget)

$lblTok = New-Object System.Windows.Forms.Label
$lblTok.Text = 'GitHub token (opcional):'; $lblTok.Location = '380,302'; $lblTok.AutoSize = $true
$form.Controls.Add($lblTok)

$txtToken = New-Object System.Windows.Forms.TextBox
$txtToken.Location = '380,322'; $txtToken.Size = '240,23'; $txtToken.UseSystemPasswordChar = $true
$form.Controls.Add($txtToken)

# Botones
$btnStart = New-Object System.Windows.Forms.Button
$btnStart.Text = 'Iniciar backup'; $btnStart.Location = '12,356'; $btnStart.Size = '150,32'
$form.Controls.Add($btnStart)

$btnOpen = New-Object System.Windows.Forms.Button
$btnOpen.Text = 'Abrir carpeta'; $btnOpen.Location = '170,356'; $btnOpen.Size = '120,32'; $btnOpen.Enabled = $false
$btnOpen.Add_Click({ if (Test-Path $txtDest.Text) { Start-Process explorer.exe $txtDest.Text } })
$form.Controls.Add($btnOpen)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = 'Cerrar'; $btnClose.Location = '614,356'; $btnClose.Size = '80,32'
$btnClose.Add_Click({ $form.Close() })
$form.Controls.Add($btnClose)

$pb = New-Object System.Windows.Forms.ProgressBar
$pb.Location = '12,398'; $pb.Size = '682,18'; $pb.Minimum = 0; $pb.Maximum = 1
$form.Controls.Add($pb)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = 'Listo para empezar.'; $lblStatus.Location = '12,420'; $lblStatus.AutoSize = $true
$form.Controls.Add($lblStatus)

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = '12,442'; $txtLog.Size = '682,182'; $txtLog.Multiline = $true
$txtLog.ScrollBars = 'Vertical'; $txtLog.ReadOnly = $true; $txtLog.BackColor = 'Black'; $txtLog.ForeColor = 'Lime'
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$form.Controls.Add($txtLog)

# --- Estado compartido con el worker -----------------------------------------
$sync = [hashtable]::Synchronized(@{})
$sync.Log      = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
$sync.Progress = 0
$sync.Max      = 1
$sync.Status   = ''
$sync.Done     = $false
$script:psWorker = $null
$script:rsWorker = $null
$script:handle   = $null

# --- Timer que vuelca el log del worker a la UI ------------------------------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 200
$timer.Add_Tick({
    while ($sync.Log.Count -gt 0) {
        $line = $sync.Log.Dequeue()
        $txtLog.AppendText([string]$line + "`r`n")
    }
    $txtLog.SelectionStart = $txtLog.TextLength
    $txtLog.ScrollToCaret()
    $pb.Maximum = [Math]::Max(1, [int]$sync.Max)
    $pb.Value   = [Math]::Min([int]$sync.Progress, $pb.Maximum)
    if ($sync.Status) { $lblStatus.Text = [string]$sync.Status }
    if ($sync.Done) {
        $timer.Stop()
        if ($script:psWorker -and $script:handle) { try { $script:psWorker.EndInvoke($script:handle) } catch {} ; $script:psWorker.Dispose() }
        if ($script:rsWorker) { try { $script:rsWorker.Close() } catch {} }
        $btnStart.Enabled = $true
        $btnOpen.Enabled  = $true
        $lblStatus.Text   = 'Terminado.'
    }
})

# --- Scriptblock que corre el backup en segundo plano ------------------------
$worker = {
    param($sync, $Dest, $Plugins, $NuGetPkgs, $DoMirror, $DoReleases, $AllReleases, $DoNuGet, $Token)

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    function L($m) { $sync.Log.Enqueue($m) }

    try {
        $ReposDir    = Join-Path $Dest 'repos'
        $ReleasesDir = Join-Path $Dest 'releases'
        $NuGetDir    = Join-Path $Dest 'nuget'
        New-Item -ItemType Directory -Force -Path $Dest,$ReposDir,$ReleasesDir,$NuGetDir | Out-Null

        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            L '[ERROR] git no está en el PATH. Instalá Git y volvé a intentar.'
            $sync.Done = $true; return
        }

        $apiHeaders = @{ 'User-Agent'='Backup-LauncherPlugins'; 'Accept'='application/vnd.github+json' }
        if ($Token) { $apiHeaders['Authorization'] = "Bearer $Token" }

        $results = New-Object System.Collections.Generic.List[object]
        $sync.Max = $Plugins.Count + $(if ($DoNuGet) { $NuGetPkgs.Count } else { 0 })
        $step = 0

        foreach ($p in $Plugins) {
            $sync.Status = "Procesando $($p.Name)…"
            L ""
            L "=== $($p.Name)  [$($p.Repo)] ==="
            $row = [ordered]@{ Name=$p.Name; Repo=$p.Repo; Head='-'; Tag='-'; Assets=0; SizeMB=0; Status='ok'; Detail='' }

            $gitDir = Join-Path $ReposDir ("{0}.git" -f ($p.Repo -replace '/','__'))
            $url = "https://github.com/$($p.Repo).git"

            if ($DoMirror) {
                try {
                    if (Test-Path $gitDir) {
                        L "  [git] actualizando mirror…"
                        $out = & git --git-dir="$gitDir" remote update --prune 2>&1
                    } else {
                        L "  [git] clonando mirror…"
                        $out = & git clone --mirror $url "$gitDir" 2>&1
                    }
                    if ($LASTEXITCODE -ne 0) { throw (($out | Select-Object -Last 3) -join ' | ') }
                    $row.Head = (& git --git-dir="$gitDir" rev-parse --short HEAD 2>$null)
                    $b = (Get-ChildItem -LiteralPath $gitDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                    $row.SizeMB = [math]::Round($b/1MB,1)
                    L "  [git] OK ($($row.SizeMB) MB, HEAD $($row.Head))"
                } catch {
                    $row.Status='mirror-fail'; $row.Detail="$_"; L "  [git] ERROR: $_"
                }
            }

            if ($DoReleases -and $p.Releases) {
                try {
                    $raw = $null
                    if ($p.Tag)            { $raw = Invoke-RestMethod "https://api.github.com/repos/$($p.Repo)/releases/tags/$($p.Tag)" -Headers $apiHeaders }
                    elseif ($AllReleases)  { $raw = Invoke-RestMethod "https://api.github.com/repos/$($p.Repo)/releases?per_page=100" -Headers $apiHeaders }
                    else                   { $raw = Invoke-RestMethod "https://api.github.com/repos/$($p.Repo)/releases/latest" -Headers $apiHeaders }

                    # Normalizar a una lista plana de releases (una por release), venga como venga
                    $relList = New-Object System.Collections.Generic.List[object]
                    foreach ($item in @($raw)) { if ($item -is [System.Array]) { foreach ($x in $item) { $relList.Add($x) } } else { $relList.Add($item) } }

                    foreach ($rel in $relList) {
                        $tag = [string]$rel.tag_name
                        if (-not $tag) { $tag = 'untagged' }
                        $row.Tag = $tag
                        $outDir = Join-Path $ReleasesDir $p.Name
                        $outDir = Join-Path $outDir $tag
                        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
                        foreach ($a in @($rel.assets)) {
                            $assetName = [string]$a.name
                            $assetPath = Join-Path $outDir $assetName
                            if ((Test-Path $assetPath) -and ((Get-Item $assetPath).Length -eq $a.size)) {
                                L "  [rel] ya esta: $assetName"
                            } else {
                                L "  [rel] bajando: $assetName ($([math]::Round($a.size/1MB,1)) MB)"
                                Invoke-WebRequest $a.browser_download_url -OutFile $assetPath -Headers @{ 'User-Agent'='Backup-LauncherPlugins' } -UseBasicParsing
                            }
                            $row.Assets++
                        }
                    }
                    if ($row.Assets -eq 0) { L "  [rel] release sin binarios" }
                } catch {
                    if ("$_" -match '404') { L "  [rel] sin releases publicadas"; if (-not $row.Detail) { $row.Detail='sin releases' } }
                    else { if ($row.Status -eq 'ok') { $row.Status='rel-fail' }; $row.Detail="$_"; L "  [rel] ERROR: $_" }
                }
            }

            $results.Add([pscustomobject]$row)
            $step++; $sync.Progress = $step
        }

        if ($DoNuGet) {
            foreach ($n in $NuGetPkgs) {
                $sync.Status = "NuGet $($n.Id) $($n.Version)…"
                L ""; L "=== NuGet: $($n.Id) $($n.Version) ==="
                $row = [ordered]@{ Name="nuget:$($n.Id)"; Repo=$n.Id; Head='-'; Tag=$n.Version; Assets=0; SizeMB=0; Status='ok'; Detail='' }
                try {
                    $idL = $n.Id.ToLower(); $vL = $n.Version.ToLower()
                    $url = "https://api.nuget.org/v3-flatcontainer/$idL/$vL/$idL.$vL.nupkg"
                    $dest = Join-Path $NuGetDir "$($n.Id).$($n.Version).nupkg"
                    if (Test-Path $dest) { L "  [nuget] ya está" }
                    else { L "  [nuget] bajando $($n.Version)…"; Invoke-WebRequest $url -OutFile $dest -UseBasicParsing }
                    $row.Assets = 1; $row.SizeMB = [math]::Round((Get-Item $dest).Length/1MB,1)
                    L "  [nuget] OK ($($row.SizeMB) MB)"
                } catch {
                    $row.Status='nuget-fail'; $row.Detail="$_"
                    L "  [nuget] ERROR: $_  (ver versiones: https://api.nuget.org/v3-flatcontainer/$($n.Id.ToLower())/index.json)"
                }
                $results.Add([pscustomobject]$row)
                $step++; $sync.Progress = $step
            }
        }

        # Manifest
        try {
            $results | Export-Csv -Path (Join-Path $Dest 'manifest.csv') -NoTypeInformation -Encoding UTF8
            $results | ConvertTo-Json -Depth 4 | Out-File (Join-Path $Dest 'manifest.json') -Encoding UTF8
        } catch {}

        $fails = @($results | Where-Object { $_.Status -ne 'ok' })
        L ""; L "==================== RESUMEN ===================="
        foreach ($r in $results) { L ("  {0,-24} tag={1,-14} assets={2,-3} {3,6}MB  {4}" -f $r.Name,$r.Tag,$r.Assets,$r.SizeMB,$r.Status) }
        if ($fails.Count) { L ""; L ("Con problemas: " + ($fails.Name -join ', ')) } else { L ""; L "Todo OK." }
        $sync.Status = $(if ($fails.Count) { "Terminado con $($fails.Count) con problemas." } else { 'Terminado OK.' })
    } catch {
        L "[ERROR FATAL] $_"
    } finally {
        $sync.Done = $true
    }
}

# --- Arranque ----------------------------------------------------------------
$btnStart.Add_Click({
    if (-not $txtDest.Text) { [System.Windows.Forms.MessageBox]::Show('Elegí una carpeta destino.'); return }
    # Si no cambiaron el destino por defecto, refrescar el timestamp (fecha_hora_ms) al momento de correr
    if ($txtDest.Text -eq $script:autoDefault) {
        $script:autoDefault = Join-Path (Get-Location) ('launcher-plugins-backup_' + (Get-Date -Format 'yyyyMMdd_HHmmssfff'))
        $txtDest.Text = $script:autoDefault
    }
    $sel = @()
    foreach ($i in $clb.CheckedIndices) { $sel += $Plugins[$i] }
    if ($sel.Count -eq 0 -and -not $chkNuget.Checked) { [System.Windows.Forms.MessageBox]::Show('No seleccionaste nada.'); return }

    $txtLog.Clear()
    $sync.Progress = 0; $sync.Max = 1; $sync.Done = $false; $sync.Status = 'Iniciando…'
    $btnStart.Enabled = $false; $btnOpen.Enabled = $false

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript([string]$worker).AddParameters(@{
        sync        = $sync
        Dest        = $txtDest.Text
        Plugins     = $sel
        NuGetPkgs   = $NuGetPkgs
        DoMirror    = [bool]$chkMirror.Checked
        DoReleases  = [bool]$chkReleases.Checked
        AllReleases = [bool]$chkAll.Checked
        DoNuGet     = [bool]$chkNuget.Checked
        Token       = $txtToken.Text
    })
    $script:psWorker = $ps
    $script:rsWorker = $rs
    $script:handle   = $ps.BeginInvoke()
    $timer.Start()
})

$form.Add_FormClosing({
    try { $timer.Stop() } catch {}
    if ($script:psWorker) { try { $script:psWorker.Stop() } catch {} ; try { $script:psWorker.Dispose() } catch {} }
    if ($script:rsWorker) { try { $script:rsWorker.Close() } catch {} }
})

[void]$form.ShowDialog()
