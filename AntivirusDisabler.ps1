param([switch]$Restore)

$ErrorActionPreference = 'Continue'
$Root = Join-Path $env:ProgramData 'AVFreeze'
$BackupFile = Join-Path $Root 'backup.json'
$LogFile = Join-Path $Root 'avfreeze.log'
$TaskName = 'AVFreeze-Restore'
$DefenderServices = @('WinDefend', 'WdNisSvc', 'Sense', 'WdFilter', 'WdBoot')
$VendorRegex = '(?i)\b(avast|avg|avira|kaspersky|eset|ekrn|egui|bitdefender|bdagent|vsserv|mbam|malwarebytes|sophos|mcafee|mfe|norton|symantec|trendmicro|tmcc|webroot|panda|vipre|fsecure|f-secure|gdata|k7computing|comodo|cmdagent|cmdvirth|drweb|nod32|emsisoft|a2service|adaware|bullguard|crowdstrike|sentinelone|cylance|carbonblack|fireeye|traps)\b'
$PrefNames = @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableIOAVProtection', 'DisableScriptScanning', 'DisableBlockAtFirstSeen', 'DisableArchiveScanning', 'DisableEmailScanning', 'DisableRemovableDriveScanning', 'DisableScanningNetworkFiles', 'MAPSReporting', 'SubmitSamplesConsent', 'PUAProtection')
$DisablePrefs = [ordered]@{
    DisableRealtimeMonitoring     = $true
    DisableBehaviorMonitoring     = $true
    DisableIOAVProtection         = $true
    DisableScriptScanning         = $true
    DisableBlockAtFirstSeen       = $true
    DisableArchiveScanning        = $true
    DisableEmailScanning          = $true
    DisableRemovableDriveScanning = $true
    DisableScanningNetworkFiles   = $true
    MAPSReporting                 = 0
    SubmitSamplesConsent          = 2
    PUAProtection                 = 0
}
$StartModes = @{ 0 = 'boot'; 1 = 'system'; 2 = 'auto'; 3 = 'demand'; 4 = 'disabled' }
$RawUrl = 'https://raw.githubusercontent.com/ps1coseado/Antivirus-Disabler/main/AntivirusDisabler.ps1'
$SelfFile = if ($PSCommandPath) { $PSCommandPath } else { Join-Path $env:TEMP 'AntivirusDisabler.ps1' }
$PersistFile = Join-Path $Root 'AntivirusDisabler.ps1'

function Write-Log([string]$Message) {
    try {
        $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 -ErrorAction Stop
    } catch {}
}

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-StartValue([string]$Name) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    $item = Get-ItemProperty -LiteralPath $key -Name 'Start' -ErrorAction SilentlyContinue
    if ($null -eq $item -or $null -eq $item.Start) { return $null }
    return [int]$item.Start
}

function Get-Prefs {
    $prefs = [ordered]@{}
    try {
        $mp = Get-MpPreference -ErrorAction Stop
        foreach ($name in $PrefNames) {
            $prop = $mp.PSObject.Properties[$name]
            if ($prop) { $prefs[$name] = $prop.Value }
        }
    } catch {
        Write-Log "Get-MpPreference fallo: $($_.Exception.Message)"
    }
    return $prefs
}

function Get-DefenderTasks {
    $tasks = @()
    try {
        $tasks = @(Get-ScheduledTask -TaskPath '\Microsoft\Windows\Windows Defender\' -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{ Name = $_.TaskName; Path = $_.TaskPath; Disabled = ($_.State -eq 'Disabled') }
        })
    } catch {
        Write-Log "Get-ScheduledTask fallo: $($_.Exception.Message)"
    }
    return $tasks
}

function Get-ThirdPartyServices {
    $services = @()
    try {
        $services = @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object {
            $_.Name -notin $DefenderServices -and (
                $_.Name -match $VendorRegex -or $_.DisplayName -match $VendorRegex -or $_.PathName -match $VendorRegex
            )
        } | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; DisplayName = $_.DisplayName }
        })
    } catch {
        Write-Log "Win32_Service fallo: $($_.Exception.Message)"
    }
    return $services
}

function Get-ServiceSnapshot([string]$Name, [string]$DisplayName) {
    $start = Get-StartValue $Name
    if ($null -eq $start) { return $null }
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    $item = [ordered]@{
        Name       = $Name
        Start      = $start
        WasRunning = ($null -ne $svc -and $svc.Status -eq 'Running')
    }
    if ($DisplayName) { $item.DisplayName = $DisplayName }
    return [pscustomobject]$item
}

function Save-Backup($Data) {
    $tmp = "$BackupFile.tmp"
    $Data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding UTF8 -ErrorAction Stop
    Move-Item -LiteralPath $tmp -Destination $BackupFile -Force -ErrorAction Stop
}

function Read-Backup {
    if (-not (Test-Path -LiteralPath $BackupFile)) { return $null }
    try {
        return Get-Content -LiteralPath $BackupFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    } catch {
        Write-Log "Backup ilegible: $($_.Exception.Message)"
        return $null
    }
}

function Register-RestoreTask([int]$Seconds) {
    $arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Restore' -f $PersistFile
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddSeconds($Seconds + 2)
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force -ErrorAction Stop | Out-Null
}

function Remove-RestoreTask {
    try {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
    } catch {}
}

function Disable-Service([string]$Name) {
    $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
    & $sc config $Name start= disabled 2>&1 | Out-Null
    $configured = ($LASTEXITCODE -eq 0)
    & $sc stop $Name 2>&1 | Out-Null
    $state = $null
    for ($i = 0; $i -lt 10; $i++) {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -eq $svc) { $state = 'Gone'; break }
        $state = [string]$svc.Status
        if ($state -ne 'Running' -and $state -ne 'StopPending') { break }
        Start-Sleep -Milliseconds 250
    }
    return [pscustomobject]@{
        Configured = $configured
        Stopped    = ($state -ne 'Running' -and $state -ne 'StopPending')
        State      = $state
    }
}

function Disable-DefenderPrefs {
    $realtime = $false
    foreach ($name in $DisablePrefs.Keys) {
        try {
            $params = @{}
            $params[$name] = $DisablePrefs[$name]
            Set-MpPreference @params -ErrorAction Stop
            if ($name -eq 'DisableRealtimeMonitoring') { $realtime = $true }
        } catch {
            Write-Log "Set-MpPreference $name fallo: $($_.Exception.Message)"
        }
    }
    if ($realtime) {
        Start-Sleep -Milliseconds 600
        try {
            $status = Get-MpComputerStatus -ErrorAction Stop
            if ($status.RealTimeProtectionEnabled) { $realtime = $false }
        } catch {}
    }
    return $realtime
}

function Restore-State {
    $backup = Read-Backup
    if ($null -eq $backup) { return }
    Write-Log 'Iniciando restauracion'

    foreach ($task in @($backup.Tasks)) {
        if ($null -eq $task -or $task.Disabled) { continue }
        try {
            Enable-ScheduledTask -TaskName $task.Name -TaskPath $task.Path -ErrorAction Stop | Out-Null
        } catch {
            Write-Log "No se pudo reactivar tarea $($task.Name): $($_.Exception.Message)"
        }
    }

    foreach ($reg in @($backup.Reg)) {
        if ($null -eq $reg) { continue }
        try {
            if ($reg.Existed) {
                if (-not (Test-Path -LiteralPath $reg.Path)) { New-Item -Path $reg.Path -Force -ErrorAction Stop | Out-Null }
                New-ItemProperty -LiteralPath $reg.Path -Name $reg.Name -Value ([int]$reg.Old) -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            } elseif (Test-Path -LiteralPath $reg.Path) {
                Remove-ItemProperty -LiteralPath $reg.Path -Name $reg.Name -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Log "No se pudo restaurar registro $($reg.Name): $($_.Exception.Message)"
        }
    }

    $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
    $services = @($backup.Services)
    foreach ($svc in $services) {
        if ($null -eq $svc) { continue }
        $mode = $StartModes[[int]$svc.Start]
        if ($mode) { & $sc config $svc.Name start= $mode 2>&1 | Out-Null }
    }
    foreach ($svc in $services) {
        if ($null -eq $svc) { continue }
        if ($svc.WasRunning) { & $sc start $svc.Name 2>&1 | Out-Null }
    }
    Start-Sleep -Seconds 3

    if ($backup.Prefs) {
        foreach ($prop in $backup.Prefs.PSObject.Properties) {
            try {
                $params = @{}
                $params[$prop.Name] = $prop.Value
                Set-MpPreference @params -ErrorAction Stop | Out-Null
            } catch {
                Write-Log "No se pudo restaurar preferencia $($prop.Name): $($_.Exception.Message)"
            }
        }
    }

    Remove-RestoreTask
    $archive = Join-Path $Root ('backup.restored.{0:yyyyMMdd-HHmmss}.json' -f (Get-Date))
    try {
        Move-Item -LiteralPath $BackupFile -Destination $archive -Force -ErrorAction Stop
    } catch {
        Write-Log "No se pudo archivar backup: $($_.Exception.Message)"
    }
    Write-Log 'Restauracion completada'
}

function Disable-All([int]$Seconds) {
    Write-Log "Inicio desactivacion por $Seconds segundos"
    if (Test-Path -LiteralPath $BackupFile) { Restore-State }

    $prefs = Get-Prefs
    $tasks = @(Get-DefenderTasks)
    $third = @(Get-ThirdPartyServices)

    $services = @()
    foreach ($name in $DefenderServices) {
        $snap = Get-ServiceSnapshot $name $null
        if ($snap) { $services += $snap }
    }
    foreach ($item in $third) {
        $snap = Get-ServiceSnapshot $item.Name $item.DisplayName
        if ($snap) { $services += $snap }
    }

    $policies = @(
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender', 'DisableAntiSpyware', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender', 'DisableAntiVirus', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableRealtimeMonitoring', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableBehaviorMonitoring', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableIOAVProtection', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableScriptScanning', 1)
    )
    $reg = @()
    foreach ($p in $policies) {
        $existed = $false
        $old = $null
        if (Test-Path -LiteralPath $p[0]) {
            $current = Get-ItemProperty -LiteralPath $p[0] -Name $p[1] -ErrorAction SilentlyContinue
            if ($current -and $current.PSObject.Properties[$p[1]]) {
                $existed = $true
                $old = $current.PSObject.Properties[$p[1]].Value
            }
        }
        $reg += [pscustomobject]@{ Path = $p[0]; Name = $p[1]; Existed = $existed; Old = $old }
    }

    $backup = [ordered]@{
        Created  = (Get-Date).ToString('o')
        Expires  = (Get-Date).AddSeconds($Seconds).ToString('o')
        Script   = $PSCommandPath
        Prefs    = $prefs
        Tasks    = $tasks
        Services = $services
        Reg      = $reg
    }
    Save-Backup $backup

    $taskOk = $true
    try {
        Remove-RestoreTask
        Register-RestoreTask $Seconds
    } catch {
        $taskOk = $false
        Write-Log "No se pudo registrar tarea de respaldo: $($_.Exception.Message)"
    }

    foreach ($task in $tasks) {
        if ($task.Disabled) { continue }
        try {
            Disable-ScheduledTask -TaskName $task.Name -TaskPath $task.Path -ErrorAction Stop | Out-Null
        } catch {
            Write-Log "No se pudo desactivar tarea $($task.Name): $($_.Exception.Message)"
        }
    }

    foreach ($p in $policies) {
        try {
            if (-not (Test-Path -LiteralPath $p[0])) { New-Item -Path $p[0] -Force -ErrorAction Stop | Out-Null }
            New-ItemProperty -LiteralPath $p[0] -Name $p[1] -Value $p[2] -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Log "No se pudo escribir $($p[1]): $($_.Exception.Message)"
        }
    }

    $defenderPresent = (Get-StartValue 'WinDefend') -ne $null
    $defenderOk = $false
    if ($defenderPresent) { $defenderOk = Disable-DefenderPrefs }

    foreach ($name in $DefenderServices) {
        if ((Get-StartValue $name) -eq $null) { continue }
        $null = Disable-Service $name
    }

    $thirdResults = @()
    foreach ($item in $third) {
        $result = Disable-Service $item.Name
        $thirdResults += [pscustomobject]@{
            Name    = $item.Name
            Display = $item.DisplayName
            Ok      = ($result.Configured -and $result.Stopped)
            State   = $result.State
        }
        Write-Log ("Servicio {0}: configurado={1} estado={2}" -f $item.Name, $result.Configured, $result.State)
    }

    Write-Log ("Desactivacion terminada: Defender={0} terceros={1} tarea={2}" -f $defenderOk, $thirdResults.Count, $taskOk)
    return [pscustomobject]@{
        TaskOk          = $taskOk
        DefenderPresent = $defenderPresent
        DefenderOk      = $defenderOk
        ThirdParty      = $thirdResults
    }
}

function Get-DurationSeconds([string]$Text) {
    if ($null -eq $Text) { return 0 }
    $t = $Text.Trim().ToLowerInvariant().Replace(',', '.')
    if (-not $t) { return 0 }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    if ($t -match '^\d+(\.\d+)?$') {
        return [int][math]::Round(([double]::Parse($t, $inv)) * 60)
    }
    $rx = [regex]'(\d+(?:\.\d+)?)\s*(segundos?|segs?|minutos?|mins?|horas?|hrs?|s|m|h)(?![a-z])'
    $total = 0.0
    $pos = 0
    $found = $false
    foreach ($match in $rx.Matches($t)) {
        if ($t.Substring($pos, $match.Index - $pos).Trim() -ne '') { return 0 }
        $value = [double]::Parse($match.Groups[1].Value, $inv)
        $unit = $match.Groups[2].Value
        if ($unit.StartsWith('s')) { $total += $value }
        elseif ($unit.StartsWith('m')) { $total += $value * 60 }
        else { $total += $value * 3600 }
        $pos = $match.Index + $match.Length
        $found = $true
    }
    if (-not $found -or $t.Substring($pos).Trim() -ne '') { return 0 }
    return [int][math]::Round($total)
}

function Format-Duration([int]$Seconds) {
    if ($Seconds -lt 60) { return "${Seconds}s" }
    if ($Seconds -lt 3600) {
        $m = [int][math]::Floor($Seconds / 60)
        $s = $Seconds % 60
        if ($s -gt 0) { return "${m}m ${s}s" }
        return "${m}m"
    }
    $h = [int][math]::Floor($Seconds / 3600)
    $m = [int][math]::Floor(($Seconds % 3600) / 60)
    if ($m -gt 0) { return "${h}h ${m}m" }
    return "${h}h"
}

function Write-Step([string]$Message) {
    Write-Host '[*] ' -NoNewline -ForegroundColor Cyan
    Write-Host $Message
}

function Write-Ok([string]$Message, [string]$Indent = '') {
    if ($Indent) { Write-Host $Indent -NoNewline }
    Write-Host '[OK] ' -NoNewline -ForegroundColor Green
    Write-Host $Message -ForegroundColor Green
}

function Write-ProgressLine([double]$Percent, [string]$Status, [string]$Color = 'Gray') {
    $width = 28
    $filled = [int][math]::Round(($Percent / 100.0) * $width)
    if ($filled -gt $width) { $filled = $width }
    if ($filled -lt 0) { $filled = 0 }
    $full = [string][char]0x2588
    $empty = [string][char]0x2591
    $esc = [char]27
    $t = ([DateTime]::Now.Ticks % 600000000L) / 10000000.0
    $pulse = 0.72 + 0.28 * [math]::Sin($t * 6.2)
    $pal = @{
        'Green'    = @(70, 245, 140)
        'Cyan'     = @(0, 225, 255)
        'Yellow'   = @(255, 215, 80)
        'Red'      = @(255, 90, 90)
        'Gray'     = @(175, 185, 205)
        'DarkGray' = @(115, 120, 135)
        'White'    = @(240, 244, 255)
    }
    $base = $pal[$Color]
    if ($null -eq $base) { $base = @(175, 185, 205) }
    $keys = @(@(0, 225, 255), @(150, 70, 255), @(255, 65, 190), @(60, 245, 130))
    $br = [int](10 + 150 * (0.5 + 0.5 * [math]::Sin($t * 5.1)))
    $bg = [int](200 + 45 * [math]::Sin($t * 5.1 + 1.0))
    $out = New-Object System.Text.StringBuilder 2048
    [void]$out.Append("`r")
    [void]$out.Append($esc + '[38;2;' + $br + ';' + $bg + ';240m[')
    for ($i = 0; $i -lt $width; $i++) {
        if ($i -lt $filled) {
            $p = ($i / [double]$width) * 4.0 + $t * 2.6
            $k0 = [int][math]::Floor($p) % 4
            $k1 = ($k0 + 1) % 4
            $f = $p - [math]::Floor($p)
            $c0 = $keys[$k0]
            $c1 = $keys[$k1]
            $r = [int](($c0[0] + ($c1[0] - $c0[0]) * $f) * $pulse)
            $g = [int](($c0[1] + ($c1[1] - $c0[1]) * $f) * $pulse)
            $b = [int](($c0[2] + ($c1[2] - $c0[2]) * $f) * $pulse)
            [void]$out.Append($esc + '[38;2;' + $r + ';' + $g + ';' + $b + 'm' + $full)
        } else {
            [void]$out.Append($esc + '[38;2;62;68;86m' + $empty)
        }
    }
    [void]$out.Append($esc + '[38;2;' + $br + ';' + $bg + ';240m] ')
    $sr = [int]($base[0] * $pulse)
    $sg = [int]($base[1] * $pulse)
    $sb = [int]($base[2] * $pulse)
    [void]$out.Append($esc + '[38;2;' + $sr + ';' + $sg + ';' + $sb + 'm' + $Status.PadRight(38) + $esc + '[0m')
    Write-Host $out.ToString() -NoNewline
}

function Write-Typewriter([string]$Text, [string]$Color = 'Gray', [int]$DelayMs = 10) {
    $esc = [char]27
    $pal = @{
        'Green'    = @(80, 240, 140)
        'Cyan'     = @(0, 225, 255)
        'Yellow'   = @(255, 215, 80)
        'Red'      = @(255, 90, 90)
        'Gray'     = @(190, 195, 210)
        'DarkGray' = @(120, 125, 140)
        'White'    = @(240, 244, 255)
    }
    $rgb = $pal[$Color]
    if ($null -eq $rgb) { $rgb = @(190, 195, 210) }
    $body = $esc + '[38;2;' + $rgb[0] + ';' + $rgb[1] + ';' + $rgb[2] + 'm'
    [Console]::Out.Write($esc + '[38;2;0;225;255m[*] ')
    for ($i = 0; $i -lt $Text.Length; $i++) {
        [Console]::Out.Write($body + $Text[$i])
        if ($DelayMs -gt 0) {
            $jitter = (($i * 7) % 3) - 1
            Start-Sleep -Milliseconds ($DelayMs + $jitter)
        }
    }
    [Console]::Out.Write($esc + '[0m' + "`r`n")
}

function Show-Spinner([string]$Label = 'Iniciando', [int]$DurationMs = 900) {
    $esc = [char]27
    $frames = @('|', '/', '-', '\')
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $i = 0
    [Console]::Out.Write($esc + '[?25l')
    try {
        while ($sw.ElapsedMilliseconds -lt $DurationMs) {
            $k = ($sw.ElapsedMilliseconds / 90.0) % 4.0
            $k0 = [int][math]::Floor($k) % 4
            $k1 = ($k0 + 1) % 4
            $c0 = $script:SpinnerKeys[$k0]
            $c1 = $script:SpinnerKeys[$k1]
            $f = $k - [math]::Floor($k)
            $r = [int]($c0[0] + ($c1[0] - $c0[0]) * $f)
            $g = [int]($c0[1] + ($c1[1] - $c0[1]) * $f)
            $b = [int]($c0[2] + ($c1[2] - $c0[2]) * $f)
            $ch = $frames[$i % 4]
            [Console]::Out.Write("`r" + $esc + '[38;2;' + $r + ';' + $g + ';' + $b + 'm' + $ch + ' ' + $esc + '[38;2;205;212;235m' + $Label + '...' + $esc + '[0m' + $esc + '[K')
            $i++
            Start-Sleep -Milliseconds 80
        }
    } finally {
        [Console]::Out.Write("`r" + $esc + '[0m' + $esc + '[K' + $esc + '[?25h')
    }
}

$script:SpinnerKeys = @(@(0, 225, 255), @(150, 70, 255), @(255, 65, 190), @(60, 245, 130))


function Show-Banner {
    Clear-Host
    $rows = @(
        '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
        '000000000000004440000004100004444444104441044100004410444004444444000140000044000044444440000000'
        '000000000000044444000004400004444444404442444210004424444144444444000440000444000444444440000000'
        '044440000000044444400004444444444444404444444210004424444144404444000440000444000444444440000000'
        '144444100000044444440004414444444444444444444200004444444444404444410444004444114444444440000000'
        '144444410000044404440004414004441044244444444100004444442444401144410444004444114440000010000000'
        '144444440000044400440004414004441044244442444100004444442444401044410444004444114440000010000000'
        '144400444000444400444044411044441011124441144440041114442444401044014444001444110144440000000000'
        '144400144400444400044044422044441011124441144440042114442444401444014444001444110144444000000000'
        '144400044440444410044144411044444011114441044441041114442244444444014444001444100144444441000000'
        '144400004440444410004444411044444000014440001444041114441144444440004444000444100010004441000000'
        '144444444440444410004444411044444010014440001444041114441144400444004444000444100110004441000000'
        '044444444442244410004444410024442010014440000444440014441144440244412244444444014444444442000000'
        '044400044442144410000444400014441010014440000144410004441144441144411144444444014444444411000000'
        '044400024442144410000444400014441000014440000104400004441044441144411144444444014444444411000000'
        '011100044241100110000101100011011000014100000100410002400000141012411124101101011124101101000000'
        '012100044241100210000201100011011000014100000100410002400100241012411124101102011124211101000000'
        '001100012241100110000101100010010000014000000100410001200000140011411124101101010014101101000000'
        '000100011101100110000101110000000000001000000100110000101000110000111111100001010011000101000000'
        '001100011101100110000101100000010000001000000100110000101000110000111111100001010011000001000000'
        '000100011000000010000101100010000000001010000000110000101000110000100111101001010001000100000000'
        '000100011000000010000100000010000000001000000000110000101000110000100011100001010001000000000000'
        '000000011000000010000100000000000000001000000000100000100000110000000011100001000000000000000000'
        '000000000001000000000000000000000000001000000000010000100000010000000000100000000000000000000000'
        '000000001001000000000001000000000000001000000000010000100000010000000000100000000000000100000000'
        '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
        '000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000'
        '000000000000000000000000000000000000000000000000100000000000000000000000000000000000000000000000'
        '000000014444444000444400444444440000000000000000000000004444000014444444004444444400000000000000'
        '000000044444444400444410444444440044440000000044444000004444000024444444004444444400000000000000'
        '000000024444444400444400444444440044440000000044444400004444000024444444004440444400000000000000'
        '000000014444444444444114440000110144444000000444444440044441000024400044044440104441000000000000'
        '000000014444044444444224440000110144444410000444444444044441000044400004044440104442000000000000'
        '000000014440044442444114444400010144444441000244444444444441000014444000044440104441000000000000'
        '000000004440004441444110244400000144400444000144410044414440000012444400044440104401000000000000'
        '000000004440004441444110444444000144400044400144410444414441000012444400044440144401000000000000'
        '000000002440000441444100124444441144400014440144414444424441000012444000024444444000000000000000'
        '000000002444000041444100110004441144444444440144414440014441000012444004014444444400000000000000'
        '000000001444400040444100110004441144444444440144404400014440000012444044014440044400000000000000'
        '000000001244444401444114444444411044400044441144400444414444444411144444114444014441000000000000'
        '000000001244444401444114444444422044400044442144400144414444444411244444214444014442000000000000'
        '000000001244444401444014444444411024400044441124444444414444444411144444114444014441000000000000'
        '000000000114100100440010124101101011100044441112444444110111400011101110110124011241000000000000'
        '000000000114100101440010124101101011100044441112444440110111400011101100110124011241000000000000'
        '000000000102100200110110012001101001100022241111244411010111200010101100100012011121000000000000'
        '000000000101100100110110011000001001100011101111100000010000100000101000100011010111000000000000'
        '000000000001000100110110011000001001100011101111100000010000100000000000100011000010000000000000'
        '000000000101000100110110001000000000000011000000000000000000100000001000000011000010000000000000'
        '000000000101000100110110001000000000000011000000000001000100100000001000000011000010000000000000'
        '000000000001000000110000000000000000000011000000000000000000100000001000000001000000000000000000'
        '000000000001000000000000000000000000000000001000000000000000100000000000100001000000000000000000'
        '000000000001000000000000000000000000000000001000000000000000100000001000100001000000000000000000'
        '000000000100000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
        '000000000100000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
        '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
        '000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000'
)
$esc = [char]27
    $rst = $esc + '[0m'
    $upChar = [string][char]0x2580
    $lowChar = [string][char]0x2584
    $cells = 28 * 96
    $top = New-Object 'int[]' $cells
    $bot = New-Object 'int[]' $cells
    $thr = New-Object 'double[]' $cells
    for ($y = 0; $y -lt 28; $y++) {
        $lineTop = $rows[$y * 2]
        $lineBot = $rows[$y * 2 + 1]
        $yBase = $y * 96
        $rowPart = 0.62 * ($y / 27.0)
        for ($x = 0; $x -lt 96; $x++) {
            $idx = $yBase + $x
            $top[$idx] = [Convert]::ToInt32($lineTop[$x], 16)
            $bot[$idx] = [Convert]::ToInt32($lineBot[$x], 16)
            $hv = (([int64]$x * 73856093) -bxor ([int64]$y * 19349663)) -band 0xFFFFF
            $thr[$idx] = $rowPart + 0.38 * ($hv / 1048575.0)
        }
    }
    $glyphs = [char[]](@(48..57) + @(0xFF66..0xFF9D))
    $glyphCount = $glyphs.Length
    $sparkChars = @('*', '+', '.', ':')
    $keysR = @(0, 150, 255, 60)
    $keysG = @(225, 70, 65, 245)
    $keysB = @(255, 255, 190, 130)
    $shades = @(0.0, 0.34, 0.50, 0.70, 0.88, 1.0)
    $rainFg = @(
        '',
        ($esc + '[38;2;25;95;55m'),
        ($esc + '[38;2;35;130;72m'),
        ($esc + '[38;2;52;180;98m'),
        ($esc + '[38;2;85;232;128m'),
        ($esc + '[38;2;175;255;200m')
    )
    $colOff = New-Object 'double[]' 96
    $colSpeed = New-Object 'double[]' 96
    $colTrailBase = New-Object 'int[]' 96
    for ($x = 0; $x -lt 96; $x++) {
        $colOff[$x] = ((($x * 73 + 19) % 97) / 97.0) * 30.0 - 10.0
        $colSpeed[$x] = 1.1 + ((($x * 37 + 11) % 23) / 23.0) * 1.8
        $colTrailBase[$x] = 5 + (($x * 17 + 5) % 8)
    }
    try {
        $sig = '[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int n); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out int m); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, int m);'
        $k = Add-Type -MemberDefinition $sig -Name NativeConsole -Namespace BannerNative -PassThru -ErrorAction Stop
        $h = $k::GetStdHandle(-11)
        $mode = 0
        if ($k::GetConsoleMode($h, [ref]$mode)) { [void]$k::SetConsoleMode($h, $mode -bor 4) }
    } catch {}
    $frameMs = 75
    $totalFrames = 40
    $sw = [Diagnostics.Stopwatch]::StartNew()
    [Console]::Out.Write($esc + '[?25l' + $esc + '[2J' + $esc + '[H')
    try {
        for ($frame = 0; $frame -lt $totalFrames; $frame++) {
            if ($frame -lt 12) { $phase = 1 }
            elseif ($frame -lt 19) { $phase = 2 }
            elseif ($frame -lt 28) { $phase = 3 }
            elseif ($frame -lt 35) { $phase = 4 }
            else { $phase = 5 }
            $pf = 1.0
            $s31R = 0; $s31G = 240; $s31B = 255
            $grayMode = $false
            $rain = $false
            $mf = 0
            if ($phase -eq 1) {
                $rp = ($frame + 1) / 12.0 * 1.03
                if ($rp -gt 1.0) { $rp = 1.0 }
                $glow = $rp - 0.085
            } elseif ($phase -eq 2) {
                $rowShift = New-Object 'int[]' 28
                $rowInv = New-Object 'bool[]' 28
                for ($y = 0; $y -lt 28; $y++) {
                    $q = ($y * 37 + $frame * 53) % 11
                    if ($q -lt 3) {
                        $amp = (($y * 7 + $frame * 5) % 9) + 2
                        if ((($y + $frame) % 2) -eq 0) { $rowShift[$y] = $amp } else { $rowShift[$y] = -$amp }
                    }
                    $rowInv[$y] = ((($y * 13 + $frame * 29) % 7) -eq 0)
                }
                $s31R = 255; $s31G = 255; $s31B = 255
            } elseif ($phase -eq 3) {
                $beamX = ($frame - 19) * 11 + 4
                $bk = [int][math]::Floor((($frame - 19) / 9.0) * 4.0)
                if ($bk -gt 3) { $bk = 3 }
                $s31R = $keysR[$bk]; $s31G = $keysG[$bk]; $s31B = $keysB[$bk]
            } elseif ($phase -eq 4) {
                $rain = $true
                $mf = $frame - 28
            } else {
                $grayMode = $true
                $rain = $true
                $mf = $frame - 28
                $pfArr = @(1.22, 0.55, 1.32, 0.70, 1.0)
                $pf = $pfArr[$frame - 35]
            }
            if ($rain) {
                $colHead = New-Object 'int[]' 96
                $colTrail = New-Object 'int[]' 96
                for ($x = 0; $x -lt 96; $x++) {
                    $hd = (($colOff[$x] + $mf * $colSpeed[$x]) % 32.0) - 5.0
                    $colHead[$x] = [int][math]::Floor($hd)
                    $tr = $colTrailBase[$x]
                    if ($mf -gt 6) { $tr -= [int](($mf - 6) * 1.8) }
                    if ($tr -lt 0) { $tr = 0 }
                    $colTrail[$x] = $tr
                }
            }
            $fgLut = New-Object 'string[,]' 32,6
            $bgLut = New-Object 'string[,]' 32,6
            for ($s = 0; $s -lt 32; $s++) {
                if ($grayMode) {
                    $kr = 235.0; $kg = 240.0; $kb = 250.0
                } elseif ($s -eq 0) {
                    $kr = 238.0; $kg = 244.0; $kb = 255.0
                } elseif ($s -eq 31) {
                    $kr = [double]$s31R; $kg = [double]$s31G; $kb = [double]$s31B
                } else {
                    $p = (($s - 1) * 4.0) / 30.0
                    $k0 = [int][math]::Floor($p) % 4
                    $k1 = ($k0 + 1) % 4
                    $f = $p - [math]::Floor($p)
                    $kr = $keysR[$k0] + ($keysR[$k1] - $keysR[$k0]) * $f
                    $kg = $keysG[$k0] + ($keysG[$k1] - $keysG[$k0]) * $f
                    $kb = $keysB[$k0] + ($keysB[$k1] - $keysB[$k0]) * $f
                }
                for ($lv = 1; $lv -le 5; $lv++) {
                    $fct = $shades[$lv] * $pf
                    $rr = [int]($kr * $fct); if ($rr -gt 255) { $rr = 255 }
                    $gg = [int]($kg * $fct); if ($gg -gt 255) { $gg = 255 }
                    $bb = [int]($kb * $fct); if ($bb -gt 255) { $bb = 255 }
                    $fgLut[$s, $lv] = $rst + $esc + '[38;2;' + $rr + ';' + $gg + ';' + $bb + 'm'
                    $bgLut[$s, $lv] = $esc + '[48;2;' + $rr + ';' + $gg + ';' + $bb + 'm'
                }
            }
            $glowFg = $fgLut[31, 5]
            $fout = New-Object System.Text.StringBuilder 40000
            $dirty = $false
            for ($y = 0; $y -lt 28; $y++) {
                $yBase = $y * 96
                $sliceShift = 0
                $sliceInv = $false
                $sliceHue = 0
                if ($phase -eq 2) {
                    $sliceShift = $rowShift[$y]
                    $sliceInv = $rowInv[$y]
                    $sliceHue = (($y * 3 + $frame * 5) % 30) + 1
                }
                $rowFlicker = $false
                if ($phase -eq 5 -and (($y * 7 + $frame * 3) % 9) -eq 0) { $rowFlicker = $true }
                for ($x = 0; $x -lt 96; $x++) {
                    if ($phase -eq 1) {
                        $idx = $yBase + $x
                        if ($thr[$idx] -ge $rp) {
                            if ((($x * 8191 + $y * 131 + $frame * 601) % 431) -eq 0) {
                                [void]$fout.Append($rst).Append($glowFg).Append($sparkChars[($frame + $x + $y) % 4])
                                $dirty = $true
                            } elseif ($dirty) {
                                [void]$fout.Append($rst).Append(' ')
                                $dirty = $false
                            } else {
                                [void]$fout.Append(' ')
                            }
                            continue
                        }
                        $ti = $top[$idx]; $bi = $bot[$idx]
                        if ($ti -eq 0 -and $bi -eq 0) {
                            if ($dirty) { [void]$fout.Append($rst).Append(' '); $dirty = $false } else { [void]$fout.Append(' ') }
                            continue
                        }
                        $hue = 0
                        if ($thr[$idx] -gt $glow) { $hue = 31 }
                    } elseif ($phase -eq 2) {
                        $sx = $x + $sliceShift
                        if ($sx -lt 0) { $sx += 96 } elseif ($sx -ge 96) { $sx -= 96 }
                        $idx = $yBase + $sx
                        $ti = $top[$idx]; $bi = $bot[$idx]
                        if ($sliceInv) {
                            if ($ti -gt 0) { $ti = 6 - $ti }
                            if ($bi -gt 0) { $bi = 6 - $bi }
                        }
                        $hue = $sliceHue
                    } elseif ($phase -eq 3) {
                        $idx = $yBase + $x
                        $ti = $top[$idx]; $bi = $bot[$idx]
                        $hue = 1 + (($x * 3 + $y * 5 + $frame * 2) % 30)
                        if ($x -ge ($beamX - 1) -and $x -le ($beamX + 1)) { $hue = 31 }
                    } else {
                        $idx = $yBase + $x
                        $ti = $top[$idx]; $bi = $bot[$idx]
                        if ($ti -eq 0 -and $bi -eq 0) {
                            $emitted = $false
                            if ($rain) {
                                $tr = $colTrail[$x]
                                if ($tr -gt 0) {
                                    $d = $colHead[$x] - $y
                                    if ($d -ge 0 -and $d -lt $tr) {
                                        $cl = 5
                                        if ($d -gt 0) {
                                            $cl = 5 - [int][math]::Ceiling(($d * 4.0) / $tr)
                                            if ($cl -lt 1) { $cl = 1 }
                                        }
                                        $gch = $glyphs[([int64]($x * 7 + $y * 13 + $frame * 3)) % $glyphCount]
                                        [void]$fout.Append($rst).Append($rainFg[$cl]).Append($gch)
                                        $dirty = $true
                                        $emitted = $true
                                    }
                                }
                            }
                            if (-not $emitted) {
                                if ((($x * 8191 + $y * 131 + $frame * 997) % 389) -eq 0) {
                                    $gch = $glyphs[([int64]($x * 11 + $y * 17 + $frame * 5)) % $glyphCount]
                                    [void]$fout.Append($rst).Append($rainFg[5]).Append($gch)
                                    $dirty = $true
                                } elseif ($dirty) {
                                    [void]$fout.Append($rst).Append(' ')
                                    $dirty = $false
                                } else {
                                    [void]$fout.Append(' ')
                                }
                            }
                            continue
                        }
                        if ($phase -eq 4) {
                            $hue = 1 + (($x * 3 + $y * 5 + $frame * 2) % 30)
                        } else {
                            $hue = 0
                            if ($rowFlicker) {
                                if ($ti -gt 1) { $ti-- }
                                if ($bi -gt 1) { $bi-- }
                            }
                        }
                    }
                    if ($ti -eq 0 -and $bi -eq 0) {
                        if ($dirty) { [void]$fout.Append($rst).Append(' '); $dirty = $false } else { [void]$fout.Append(' ') }
                        continue
                    }
                    if ($ti -eq 0) {
                        $fgCode = $fgLut[$hue, $bi]
                        [void]$fout.Append($fgCode).Append($lowChar)
                        $dirty = $true
                    } elseif ($bi -eq 0) {
                        $fgCode = $fgLut[$hue, $ti]
                        [void]$fout.Append($fgCode).Append($upChar)
                        $dirty = $true
                    } else {
                        $fgCode = $fgLut[$hue, $ti]
                        $bgCode = $bgLut[$hue, $bi]
                        [void]$fout.Append($fgCode).Append($bgCode).Append($upChar)
                        $dirty = $true
                    }
                }
                [void]$fout.Append($rst).Append("`r`n")
                $dirty = $false
            }
            $wait = $frame * $frameMs - $sw.ElapsedMilliseconds
            if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
            [Console]::Out.Write($esc + '[H' + $fout.ToString())
        }
        $fExact = @('', ($esc + '[38;2;8;8;8m'), ($esc + '[38;2;58;58;58m'), ($esc + '[38;2;98;98;98m'), ($esc + '[38;2;178;178;178m'), ($esc + '[38;2;238;238;238m'))
        $bExact = @('', ($esc + '[48;2;8;8;8m'), ($esc + '[48;2;58;58;58m'), ($esc + '[48;2;98;98;98m'), ($esc + '[48;2;178;178;178m'), ($esc + '[48;2;238;238;238m'))
        $final = New-Object System.Text.StringBuilder 40000
        for ($y = 0; $y -lt 28; $y++) {
            $yBase = $y * 96
            for ($x = 0; $x -lt 96; $x++) {
                $idx = $yBase + $x
                $ti = $top[$idx]; $bi = $bot[$idx]
                if ($ti -eq 0 -and $bi -eq 0) {
                    [void]$final.Append($rst).Append(' ')
                } elseif ($ti -eq 0) {
                    [void]$final.Append($rst).Append($fExact[$bi]).Append($lowChar)
                } elseif ($bi -eq 0) {
                    [void]$final.Append($rst).Append($fExact[$ti]).Append($upChar)
                } else {
                    [void]$final.Append($rst).Append($fExact[$ti]).Append($bExact[$bi]).Append($upChar)
                }
            }
            [void]$final.Append("`r`n")
        }
        [void]$final.Append("`r`n").Append(' ' * 36).Append($esc).Append('[38;2;128;128;128mHecho por: @psicoseado').Append($rst).Append("`r`n`r`n")
        $wait = $totalFrames * $frameMs - $sw.ElapsedMilliseconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
        [Console]::Out.Write($esc + '[H' + $final.ToString())
    } finally {
        [Console]::Out.Write($esc + '[0m' + $esc + '[?25h')
    }
}

function Invoke-Main {
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $OutputEncoding = [System.Text.Encoding]::UTF8
    } catch {}
    & "$env:SystemRoot\System32\chcp.com" 65001 | Out-Null

    if (-not $PSCommandPath) {
        try {
            Invoke-RestMethod -Uri $RawUrl -UseBasicParsing -ErrorAction Stop | Set-Content -LiteralPath $SelfFile -Encoding UTF8 -ErrorAction Stop
        } catch {
            if (-not (Test-Path -LiteralPath $SelfFile)) {
                Write-Host "No se pudo descargar el script: $($_.Exception.Message)" -ForegroundColor Red
                Start-Sleep -Seconds 3
                return
            }
        }
    }

    if (-not (Test-Admin)) {
        if ($Restore) { exit 1 }
        try {
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$SelfFile`"")
            $process = Start-Process powershell.exe -Verb RunAs -ArgumentList $argList -PassThru -ErrorAction Stop
            $process.WaitForExit()
        } catch {
            Write-Host 'Elevacion cancelada o denegada.' -ForegroundColor Yellow
            Start-Sleep -Seconds 2
        }
        return
    }

    New-Item -ItemType Directory -Path $Root -Force -ErrorAction SilentlyContinue | Out-Null
    try {
        $sourcePath = (Resolve-Path -LiteralPath $SelfFile -ErrorAction Stop).Path
        $targetPath = if (Test-Path -LiteralPath $PersistFile) { (Resolve-Path -LiteralPath $PersistFile).Path } else { $PersistFile }
        if ($sourcePath -ne $targetPath) {
            Copy-Item -LiteralPath $SelfFile -Destination $PersistFile -Force -ErrorAction Stop
        }
    } catch {
        Write-Log "No se pudo guardar copia persistente: $($_.Exception.Message)"
    }

    if ($Restore) {
        Restore-State
        return
    }

    Show-Banner

    $answer = Read-Host 'Quieres desactivar el antivirus? (S/N)'
    if ($answer.Trim() -notmatch '^(s|si|y|yes)$') {
        Write-Host 'Cancelado.' -ForegroundColor DarkGray
        return
    }

    $total = 0
    while ($total -le 0) {
        $raw = Read-Host 'Por cuanto tiempo? (ej. 30s, 1m, 2h, 1h, 1.5h)'
        $value = Get-DurationSeconds $raw
        if ($value -le 0) {
            Write-Host '  Tiempo invalido. Usa ej: 20s, 1m, 1h30m, 20' -ForegroundColor Yellow
        } elseif ($value -gt 86400) {
            Write-Host '  Maximo 24h.' -ForegroundColor Yellow
        } else {
            $total = $value
        }
    }

    $expires = (Get-Date).AddSeconds($total)
    Write-Host ''
    Show-Spinner 'Iniciando' 900
    $mins = ([math]::Round($total / 60.0, 1)).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)
    Write-Typewriter 'Iniciando desactivacion del antivirus...' 'Cyan' 8
    Write-Typewriter ("Tiempo seleccionado: {0} ({1} segundos / {2} minutos)" -f (Format-Duration $total), $total, $mins) 'Gray' 6
    Write-Step ("Expira a las: {0:HH:mm:ss}" -f $expires)
    Write-Host ''
    Write-Step 'Desactivando Windows Defender...'
    $result = Disable-All $total

    $components = @()
    if ($result.DefenderPresent) {
        if ($result.DefenderOk) {
            Write-Ok 'Windows Defender desactivado' '    '
            $components += 'Windows Defender'
        } else {
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            Write-Host 'Windows Defender sigue activo (Tamper Protection o acceso denegado)' -ForegroundColor Yellow
            Write-Log 'Defender no se pudo desactivar completamente'
        }
    }
    foreach ($item in $result.ThirdParty) {
        if ($item.Ok) {
            Write-Ok ("{0} desactivado" -f $item.Display) '    '
            $components += $item.Display
        } else {
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            Write-Host ("{0} no se pudo desactivar (estado: {1})" -f $item.Display, $item.State) -ForegroundColor Yellow
            Write-Log ("Tercero no desactivado: {0} ({1})" -f $item.Display, $item.State)
        }
    }
    if (-not $result.TaskOk) {
        Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
        Write-Host 'No se pudo crear la tarea de respaldo; no cierres esta ventana' -ForegroundColor Yellow
    }
    Write-Host ''

    if ($components.Count -eq 0) {
        Write-Host '[!] No se pudo desactivar ningun componente.' -ForegroundColor Red
        Remove-RestoreTask
        Restore-State
        Write-Host ''
        [void](Read-Host 'Presiona Enter para salir')
        return
    }

    Write-Ok 'Desactivacion completada!'
    Write-Step ("Componentes desactivados ({0}):" -f $components.Count)
    foreach ($name in $components) { Write-Host ("  - {0}" -f $name) }
    Write-Host ''
    Write-Step 'Temporizador de reactivacion iniciado...'
    Write-Step ("El antivirus se reactivara en {0}" -f (Format-Duration $total))
    Write-Host ''

    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $elapsed = $watch.Elapsed.TotalSeconds
        if ($elapsed -ge $total) { break }
        $pct = [math]::Min(100.0, ($elapsed / $total) * 100.0)
        $left = [int][math]::Ceiling($total - $elapsed)
        if ($left -lt 0) { $left = 0 }
        Write-ProgressLine $pct ("Reactivando en {0} ({1}%)" -f (Format-Duration $left), [int]$pct)
        Start-Sleep -Milliseconds 150
    }
    $watch.Stop()

    Remove-RestoreTask
    Write-ProgressLine 100 'Reactivando antivirus...'
    Write-Host ''
    Restore-State
    Write-Host ''
    Write-Ok 'Antivirus reactivado!'
    Write-Host ''
    Write-ProgressLine 100 'Completed! (100%)' 'Green'
    Write-Host ''
    Write-Host ''
    [void](Read-Host 'Presiona Enter para salir')
}

Invoke-Main
