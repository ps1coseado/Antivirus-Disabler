param(
    [switch]$Restore,
    [switch]$Yes,
    [string]$Duration = ''
)

$ErrorActionPreference = 'Continue'
$Root = Join-Path $env:ProgramData 'AVFreeze'
$BackupFile = Join-Path $Root 'backup.json'
$LogFile = Join-Path $Root 'avfreeze.log'
$TaskName = 'AVFreeze-Restore'
$DefenderServices = @('WinDefend', 'WdNisSvc', 'Sense', 'WdFilter', 'WdBoot', 'WdNisDrv')
$RawUrl = 'https://raw.githubusercontent.com/ps1coseado/Antivirus-Disabler/main/AntivirusDisabler.ps1'
$SelfFile = if ($PSCommandPath) { $PSCommandPath } else { Join-Path $env:TEMP 'AntivirusDisabler.ps1' }
$PersistFile = Join-Path $Root 'AntivirusDisabler.ps1'
$StartModes = @{ 0 = 'boot'; 1 = 'system'; 2 = 'auto'; 3 = 'demand'; 4 = 'disabled' }

# Preferencia -> valor. Todas se intentan; cada una se registra en el backup para restaurar.
$DisablePrefs = [ordered]@{
    DisableRealtimeMonitoring                    = $true
    DisableBehaviorMonitoring                    = $true
    DisableIOAVProtection                        = $true
    DisableScriptScanning                        = $true
    DisableBlockAtFirstSeen                      = $true
    DisableArchiveScanning                       = $true
    DisableEmailScanning                         = $true
    DisableRemovableDriveScanning                = $true
    DisableScanningNetworkFiles                  = $true
    DisableCatchupFullScan                       = $true
    DisableCatchupQuickScan                      = $true
    DisableScanningMappedNetworkDrivesForFullScan = $true
    MAPSReporting                                = 0
    SubmitSamplesConsent                         = 2
    PUAProtection                                = 0
    EnableNetworkProtection                      = 0
}
$PrefNames = @($DisablePrefs.Keys)

# Claves de Tamper Protection: se copian al backup y se restauran al final.
$TamperRegs = @(
    @('HKLM:\SOFTWARE\Microsoft\Windows Defender\Features', 'TamperProtection', 0),
    @('HKLM:\SOFTWARE\Microsoft\Windows Defender\Features', 'TamperProtectionSource', 0)
)

# Tokens de proveedores. Se comparan como subcadenas (sin \b) porque los servicios
# usan camelCase: AvastWscReporter, AvgService, McAfeeFramework, etc.
$BaseVendorTokens = @(
    'avast', 'asw', 'aswsp', 'aswsnx', 'aswmonflt', 'aswrdr', 'aswkbd', 'aswfsblk', 'aswstm',
    'aswnethub', 'aswnetsec', 'aswelam', 'aswengsrv', 'aswb',
    'avg', 'avgntflt', 'avgmfx64', 'avgnsx', 'avgboot',
    'avira', 'avguard', 'avgnt', 'avscan', 'avcenter', 'avwebgrd', 'avmailc', 'avfwsvc',
    'avipbb', 'avkmgr', 'avnotify', 'avira ',
    'kaspersky', 'klnagent', 'klservice', 'klif', 'klhk', 'klflt', 'klbackupflt', 'klim6',
    'klkbdflt', 'klmouflt', 'klupd', 'klpflt', 'klav', 'avp.exe', 'avpui',
    'eset', 'ekrn', 'egui', 'eraagent', 'eamonm', 'ehdrv', 'epfw', 'edevmon', 'eelam', 'eset ',
    'bitdefender', 'vsserv', 'bdagent', 'bdsrv', 'bdex', 'bdservicehost', 'updatesrv',
    'bdredline', 'bdntwrk', 'bdwtxag', 'bdsubwiz', 'bdselfpr', 'bdfwfpf', 'bdfilespy', 'bdidrv', 'trufos',
    'malwarebytes', 'mbam', 'mbamchameleon', 'mbamswissarmy',
    'sophos', 'savservice', 'swi_service', 'swc_service', 'hmpalert', 'sophosagent',
    'sophosautoupdate', 'savonaccess', 'savrt', 'sophosfs',
    'mcafee', 'trellix', 'mcshield', 'mcapexe', 'mcmpfsvc', 'mfemms', 'mfevtp', 'mfefire',
    'mfeann', 'mfeesp', 'mfehidk', 'masvc', 'mfe',
    'norton', 'symantec', 'sepmaster', 'smcservice', 'ccsvchst', 'snac', 'symefa', 'srtsp',
    'symevent', 'symds', 'ironx', 'savservice',
    'trendmicro', 'trend micro', 'tmcc', 'tmntsrv', 'tmbmsrv', 'tmlisten', 'ntrtscan',
    'ds_agent', 'pccntmon', 'tmpfw', 'tmxpflt', 'tmevtmgr', 'tmcomm', 'tmactmon', 'tmnciesc',
    'tmpreflt', 'vsapint', 'tmfilter',
    'webroot', 'wrsa', 'wrsvc', 'wrss',
    'panda', 'psanhost', 'pavsrv', 'pavdrv', 'pavflt', 'pshm',
    'vipre', 'sbamsvc', 'sbamtr', 'sbam',
    'fsecure', 'f-secure', 'fsav', 'fsdev', 'fsma', 'fsul', 'fshoster', 'fsfd', 'fsfilter',
    'fsfw', 'fspef', 'fsredir', 'fssmb', 'fsbts',
    'gdata', 'g data', 'gdservice', 'gdserv', 'avk',
    'k7computing', 'k7sentry', 'k7fwsrvc', 'k7emlpxy', 'k7',
    'comodo', 'xcitium', 'cmdagent', 'cmdvirth', 'cmdguard', 'cmderd', 'cmdkbd', 'cmdhlp',
    'drweb', 'dr.web', 'dwengine', 'dwnetfilter', 'dwfilter', 'spidergate',
    'emsisoft', 'a2service', 'a2guard', 'a2cmd', 'a2acc', 'a2act', 'a2file', 'a2reg', 'a2net', 'a2proc',
    'adaware', 'lavasoft',
    'bullguard',
    'crowdstrike', 'csfalcon', 'csagent',
    'sentinelone', 'sentinelagent', 'sentinelhelperservice', 'sentinelstaticengine', 'sentinel',
    'cylance', 'cylancesvc',
    'carbonblack', 'cbdefense',
    'fireeye', 'xagt',
    'huntress', 'huntressagent', 'huntressupdater',
    'rapid7', 'ir_agent',
    'tanium', 'taniumclient',
    'arcticwolf',
    'qualys', 'qualysagent',
    'secureage', 'nanoav', 'escan', 'zillya', 'totalav', 'total defense', 'pcmatic', 'pc matic',
    'superantispyware', 'saservice', 'iobit', 'iobitunsvr', 'rising', 'jiangmin', 'huorong',
    'sysdiag', 'qihoo', '360total', '360fsflt', '360rp', '360netmon', 'qh360',
    'ahnlab', 'alyac', 'estsoft', 'v3lite', 'v3main',
    'pc tools', 'pctools', 'pctav', 'zscaler', 'netskope', 'forcepoint'
)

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

function Get-ServiceTypeValue([string]$Name) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    $item = Get-ItemProperty -LiteralPath $key -Name 'Type' -ErrorAction SilentlyContinue
    if ($null -eq $item -or $null -eq $item.Type) { return $null }
    return [int]$item.Type
}

function Get-DelayedValue([string]$Name) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    $item = Get-ItemProperty -LiteralPath $key -Name 'DelayedAutostart' -ErrorAction SilentlyContinue
    if ($null -eq $item -or $null -eq $item.DelayedAutostart) { return $false }
    return ([int]$item.DelayedAutostart -ne 0)
}

function Get-MpStatus {
    try { return Get-MpComputerStatus -ErrorAction Stop } catch { return $null }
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

function Get-SecurityCenterProducts {
    $out = @()
    try {
        $out = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{
                Name  = [string]$_.displayName
                State = ('0x{0:X}' -f [int]$_.productState)
                Path  = [string]$_.pathToSignedProductExe
            }
        })
    } catch {
        Write-Log "SecurityCenter2 fallo: $($_.Exception.Message)"
    }
    return $out
}

function Initialize-VendorData {
    $tokens = New-Object 'System.Collections.Generic.List[string]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($t in $BaseVendorTokens) {
        if ($t -and $seen.Add($t)) { $tokens.Add($t) }
    }

    $script:Products = @(Get-SecurityCenterProducts)
    $generic = @(
        'windows', 'windows defender', 'microsoft', 'defender', 'system32', 'program', 'program files',
        'programdata', 'common files', 'security', 'antivirus', 'anti-virus', 'protection', 'software',
        'corporate', 'business', 'premium', 'internet', 'total', 'endpoint', 'cloud', 'agent', 'service',
        'services', 'suite', 'free', 'plus', 'pro', 'advanced', 'essentials', 'edition', 'x64', 'x86',
        'users', 'local', 'appdata', 'company', 'inc', 'ltd', 'llc', 'corp', 'corporation',
        'technologies', 'technology', 'labs', 'lab', 'systems', 'system', 'app', 'apps', 'bin', 'data',
        'update', 'updater', 'home', 'personal', 'small', 'office', 'server', 'client', 'core',
        'wsc', 'proxy', 'exe', 'dll', 'sys', 'the', 'and', 'for', 'with', 'new', 'one'
    )

    foreach ($p in $script:Products) {
        if (-not $p) { continue }
        if ($p.Name -match '(?i)microsoft|windows defender') { continue }
        $candidates = @()
        if ($p.Name) {
            $candidates += ($p.Name -split '[^A-Za-z0-9]+')
        }
        if ($p.Path) {
            try {
                $dir = Split-Path -Parent $p.Path
                $leaf = Split-Path -Leaf $dir
                $candidates += ($leaf -split '[^A-Za-z0-9]+')
                $parentLeaf = Split-Path -Leaf (Split-Path -Parent $dir)
                $candidates += ($parentLeaf -split '[^A-Za-z0-9]+')
                $candidates += [IO.Path]::GetFileNameWithoutExtension($p.Path)
            } catch {}
        }
        foreach ($c in $candidates) {
            $c = ([string]$c).Trim().ToLowerInvariant()
            if ($c.Length -lt 3) { continue }
            if ($generic -contains $c) { continue }
            if ($c -match '^(v?\d+(\.\d+)*|x64|x86|win\d+|amd64)$') { continue }
            if ($seen.Add($c)) { $tokens.Add($c) }
        }
    }

    $escaped = @($tokens | Sort-Object { $_.Length } -Descending | ForEach-Object { [regex]::Escape($_) })
    $pattern = '(?i)(' + ($escaped -join '|') + ')'
    $script:VendorRegex = New-Object System.Text.RegularExpressions.Regex($pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Test-VendorMatch([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    if ($null -eq $script:VendorRegex) { Initialize-VendorData }
    return $script:VendorRegex.IsMatch($Text)
}

function Get-VendorTasks {
    $tasks = @()
    $all = @()
    try {
        $all = @(Get-ScheduledTask -ErrorAction Stop)
    } catch {
        Write-Log "Get-ScheduledTask fallo: $($_.Exception.Message)"
        return $tasks
    }
    foreach ($t in $all) {
        $candidate = $false
        $path = [string]$t.TaskPath
        if ($path -like '\Microsoft\Windows\Windows Defender\*') {
            $candidate = $true
        } elseif ($path -like '\Microsoft\*') {
            $candidate = $false
        } elseif ((Test-VendorMatch ([string]$t.TaskName)) -or (Test-VendorMatch $path)) {
            $candidate = $true
        } else {
            foreach ($a in @($t.Actions)) {
                if ($null -eq $a) { continue }
                if ($a.Execute -and (Test-VendorMatch ([string]$a.Execute))) { $candidate = $true; break }
                if ($a.Arguments -and (Test-VendorMatch ([string]$a.Arguments))) { $candidate = $true; break }
            }
        }
        if ($candidate) {
            $tasks += [pscustomobject]@{
                Name     = [string]$t.TaskName
                Path     = $path
                Disabled = ($t.State -eq 'Disabled')
            }
        }
    }
    return $tasks
}

function Get-ThirdPartyServices {
    $excluded = @(
        'WinDefend', 'WdNisSvc', 'Sense', 'WdFilter', 'WdBoot', 'WdNisDrv', 'wscsvc',
        'SecurityHealthService', 'SecurityHealth', 'WinDefend', 'MpsSvc', 'Schedule', 'RpcSs',
        'svchost', 'explorer'
    )
    $list = @()
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

    try {
        $all = @(Get-CimInstance Win32_Service -ErrorAction Stop)
        foreach ($s in $all) {
            if ($excluded -contains $s.Name) { continue }
            if ((Test-VendorMatch ([string]$s.Name)) -or
                (Test-VendorMatch ([string]$s.DisplayName)) -or
                (Test-VendorMatch ([string]$s.PathName))) {
                if ($names.Add([string]$s.Name)) {
                    $list += [pscustomobject]@{
                        Name        = [string]$s.Name
                        DisplayName = [string]$s.DisplayName
                        PathName    = [string]$s.PathName
                        Kind        = 'Service'
                    }
                }
            }
        }
    } catch {
        Write-Log "Win32_Service fallo: $($_.Exception.Message)"
    }

    try {
        $base = 'HKLM:\SYSTEM\CurrentControlSet\Services'
        foreach ($k in @(Get-ChildItem -LiteralPath $base -ErrorAction Stop)) {
            $name = [string]$k.PSChildName
            if ($excluded -contains $name) { continue }
            $props = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ($null -eq $props -or $null -eq $props.Type) { continue }
            $type = [int]$props.Type
            $isDriver = (($type -band 0x1) -ne 0) -or (($type -band 0x2) -ne 0)
            $isUserSvc = (($type -band 0x30) -ne 0)
            if (-not $isDriver -or $isUserSvc) { continue }
            $image = [string]$props.ImagePath
            if ((Test-VendorMatch $name) -or (Test-VendorMatch $image)) {
                if ($names.Add($name)) {
                    $list += [pscustomobject]@{
                        Name        = $name
                        DisplayName = "Driver $name"
                        PathName    = $image
                        Kind        = 'Driver'
                    }
                }
            }
        }
    } catch {
        Write-Log "Driver scan fallo: $($_.Exception.Message)"
    }
    return $list
}

function Get-ServiceSnapshot([string]$Name, [string]$DisplayName, [string]$Kind = 'Service') {
    $start = Get-StartValue $Name
    if ($null -eq $start) { return $null }
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    $item = [ordered]@{
        Name       = $Name
        Start      = $start
        Delayed    = (Get-DelayedValue $Name)
        WasRunning = ($null -ne $svc -and $svc.Status -eq 'Running')
        Kind       = $Kind
    }
    if ($DisplayName) { $item.DisplayName = $DisplayName }
    return [pscustomobject]$item
}

function Get-RegSnapshot([string]$Path, [string]$Name) {
    $existed = $false
    $old = $null
    if (Test-Path -LiteralPath $Path) {
        $current = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
        if ($current -and $current.PSObject.Properties[$Name]) {
            $existed = $true
            $old = $current.PSObject.Properties[$Name].Value
        }
    }
    return [pscustomobject]@{ Path = $Path; Name = $Name; Existed = $existed; Old = $old }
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
    $res = [ordered]@{ Name = $Name; Configured = $false; Stopped = $false; State = 'Unknown'; Reason = '' }
    $scOut = & sc.exe config $Name start= disabled 2>&1
    if ($LASTEXITCODE -eq 0) {
        $res.Configured = $true
    } else {
        # Autoproteccion bloquea sc: escribir Start=4 directo en el registro.
        try {
            $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
            Set-ItemProperty -LiteralPath $key -Name 'Start' -Value 4 -Type DWord -ErrorAction Stop
            $res.Configured = $true
        } catch {
            $res.Reason = ($scOut | Out-String).Trim()
            if (-not $res.Reason) { $res.Reason = $_.Exception.Message }
        }
    }

    $stopOut = & sc.exe stop $Name 2>&1
    for ($i = 0; $i -lt 16; $i++) {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -eq $svc) { $res.State = 'Stopped'; $res.Stopped = $true; break }
        if ($svc.Status -eq 'Stopped') { $res.State = 'Stopped'; $res.Stopped = $true; break }
        Start-Sleep -Milliseconds 250
    }
    if (-not $res.Stopped) {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($svc) { $res.State = [string]$svc.Status } else { $res.State = 'Unknown' }
        if (-not $res.Reason) {
            $txt = ($stopOut | Out-String).Trim()
            if ($txt) { $res.Reason = $txt } else { $res.Reason = "Estado: $($res.State)" }
        }
    }
    return [pscustomobject]$res
}

function Disable-Driver([string]$Name) {
    $res = [ordered]@{ Name = $Name; Configured = $false; Stopped = $false; State = 'Driver (requiere reinicio)'; Reason = '' }
    $scOut = & sc.exe config $Name start= disabled 2>&1
    if ($LASTEXITCODE -eq 0) {
        $res.Configured = $true
    } else {
        try {
            $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
            Set-ItemProperty -LiteralPath $key -Name 'Start' -Value 4 -Type DWord -ErrorAction Stop
            $res.Configured = $true
        } catch {
            $res.Reason = ($scOut | Out-String).Trim()
            if (-not $res.Reason) { $res.Reason = $_.Exception.Message }
        }
    }

    $null = & sc.exe stop $Name 2>&1
    Start-Sleep -Milliseconds 300
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $svc -or $svc.Status -eq 'Stopped') {
        $res.Stopped = $true
        $res.State = 'Stopped'
    }
    return [pscustomobject]$res
}

function Disable-DefenderPrefs {
    $ok = 0
    $fail = 0
    $errors = @()
    $supported = @()
    try { $supported = @((Get-Command Set-MpPreference -ErrorAction Stop).Parameters.Keys) } catch {}
    foreach ($name in $PrefNames) {
        if ($supported.Count -gt 0 -and ($supported -notcontains $name)) { continue }
        $val = $DisablePrefs[$name]
        try {
            $splat = @{ $name = $val; ErrorAction = 'Stop' }
            Set-MpPreference @splat
            $ok++
        } catch {
            $fail++
            if ($errors.Count -lt 3) { $errors += $_.Exception.Message }
        }
    }
    return [pscustomobject]@{ Applied = $ok; Failed = $fail; Errors = $errors }
}

function Stop-VendorProcesses {
    $self = [System.Diagnostics.Process]::GetCurrentProcess().Id
    $protect = @(
        'powershell', 'pwsh', 'conhost', 'cmd', 'explorer', 'WindowsTerminal', 'OpenConsole',
        'services', 'wininit', 'lsass', 'csrss', 'smss', 'winlogon', 'SecurityHealthService',
        'wscsvc', 'svchost', 'System', 'Idle', 'Registry', 'Memory Compression'
    )
    $stopped = @()
    $blocked = @()
    $procs = @()
    try { $procs = @(Get-CimInstance Win32_Process -ErrorAction Stop) } catch {
        Write-Log "Win32_Process fallo: $($_.Exception.Message)"
        return [pscustomobject]@{ Stopped = $stopped; Blocked = $blocked }
    }
    foreach ($p in $procs) {
        if ([int]$p.ProcessId -eq $self) { continue }
        $pname = [string]$p.Name
        $base = [IO.Path]::GetFileNameWithoutExtension($pname)
        if ($protect -contains $base) { continue }
        $exe = [string]$p.ExecutablePath
        if (-not (Test-VendorMatch $pname) -and -not (Test-VendorMatch $exe)) { continue }
        try {
            Stop-Process -Id ([int]$p.ProcessId) -Force -ErrorAction Stop
            $stopped += $pname
        } catch {
            $blocked += $pname
        }
    }
    return [pscustomobject]@{ Stopped = $stopped; Blocked = $blocked }
}

function Restore-State {
    $data = Read-Backup
    if ($null -eq $data) { Write-Log 'Restore: sin backup'; return $false }

    foreach ($t in @($data.Tasks)) {
        if ($null -eq $t) { continue }
        if ($t.Disabled) { continue }
        try {
            Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop | Out-Null
        } catch {
            try {
                $task = Get-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop
                $task.Settings.Enabled = $true
                Set-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
            } catch { Write-Log "Restore tarea $($t.Name) fallo: $($_.Exception.Message)" }
        }
    }

    foreach ($r in @($data.Reg)) {
        if ($null -eq $r) { continue }
        try {
            if ($r.Existed) {
                if (-not (Test-Path -LiteralPath $r.Path)) { $null = New-Item -Path $r.Path -Force }
                Set-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $r.Old -ErrorAction Stop
            } elseif (Test-Path -LiteralPath $r.Path) {
                Remove-ItemProperty -LiteralPath $r.Path -Name $r.Name -ErrorAction SilentlyContinue
            }
        } catch { Write-Log "Restore reg $($r.Path)\$($r.Name) fallo: $($_.Exception.Message)" }
    }

    foreach ($s in @($data.Services)) {
        if ($null -eq $s -or -not $s.Name) { continue }
        $startVal = [int]$s.Start
        $mode = $StartModes[$startVal]
        if (-not $mode) { $mode = 'demand' }
        if ($startVal -eq 2 -and $s.Delayed) { $mode = 'delayed-auto' }
        $configured = $false
        $null = & sc.exe config $s.Name start= $mode 2>&1
        if ($LASTEXITCODE -eq 0) { $configured = $true }
        if (-not $configured) {
            try {
                $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)"
                Set-ItemProperty -LiteralPath $key -Name 'Start' -Value $startVal -Type DWord -ErrorAction Stop
                if ($s.Delayed) { Set-ItemProperty -LiteralPath $key -Name 'DelayedAutostart' -Value 1 -Type DWord -ErrorAction SilentlyContinue }
                $configured = $true
            } catch {
                Write-Log "Restore servicio $($s.Name) fallo: $($_.Exception.Message)"
            }
        }
        if ($s.WasRunning) { $null = & sc.exe start $s.Name 2>&1 }
    }

    try {
        foreach ($name in $PrefNames) {
            if ($data.Prefs -and $data.Prefs.PSObject.Properties[$name]) {
                $val = $data.Prefs.PSObject.Properties[$name].Value
                $splat = @{ $name = $val; ErrorAction = 'SilentlyContinue' }
                Set-MpPreference @splat
            }
        }
    } catch { Write-Log "Restore preferencias fallo: $($_.Exception.Message)" }

    Remove-RestoreTask
    try {
        $archive = Join-Path $Root ("backup-restored-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
        Move-Item -LiteralPath $BackupFile -Destination $archive -Force -ErrorAction Stop
    } catch {}
    Write-Log 'Restore completado'
    return $true
}

function Disable-All([int]$Seconds) {
    Write-Log "Disable-All inicio (duracion=${Seconds}s)"
    $result = [ordered]@{
        TaskOk          = $false
        DefenderPresent = $false
        DefenderOk      = $false
        TamperBefore    = $false
        TamperAfter     = $false
        DefenderPrefs   = $null
        ThirdParty      = @()
        Products        = @()
        Services        = @()
        Tasks           = 0
        Processes       = $null
        Errors          = @()
    }

    # Si habia una ejecucion previa sin restaurar, restaurar antes de re-snapshotear.
    $previous = Read-Backup
    if ($previous) { $null = Restore-State }

    $prefsBefore = Get-Prefs
    $products = @(Get-SecurityCenterProducts)
    $result.Products = $products

    $mpBefore = Get-MpStatus
    $tamperBefore = $false
    if ($mpBefore -and $mpBefore.PSObject.Properties['IsTamperProtected']) {
        $tamperBefore = [bool]$mpBefore.IsTamperProtected
    }
    $result.TamperBefore = $tamperBefore
    $result.DefenderPresent = ($null -ne $mpBefore) -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows Defender')

    $tasks = @(Get-VendorTasks)
    $third = @(Get-ThirdPartyServices)

    # Snapshots de servicios: Defender, terceros y servicio auxiliar de seguridad.
    $serviceSnaps = @()
    foreach ($name in $DefenderServices) {
        $snap = Get-ServiceSnapshot -Name $name -DisplayName 'Microsoft Defender' -Kind 'Defender'
        if ($snap) { $serviceSnaps += $snap }
    }
    foreach ($item in $third) {
        $snap = Get-ServiceSnapshot -Name $item.Name -DisplayName $item.DisplayName -Kind $item.Kind
        if ($snap) { $serviceSnaps += $snap }
    }
    $shsSnap = Get-ServiceSnapshot -Name 'SecurityHealthService' -DisplayName 'Seguridad de Windows' -Kind 'Aux'
    if ($shsSnap) { $serviceSnaps += $shsSnap }

    $policyDefs = @(
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender', 'DisableAntiSpyware', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender', 'DisableAntiVirus', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableRealtimeMonitoring', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableBehaviorMonitoring', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableIOAVProtection', 1),
        @('HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection', 'DisableScriptScanning', 1)
    )
    $regPlan = @()
    foreach ($d in @($policyDefs) + @($TamperRegs)) {
        $regPlan += [pscustomobject]@{ Path = $d[0]; Name = $d[1]; Value = $d[2]; Snap = (Get-RegSnapshot $d[0] $d[1]) }
    }
    $regSnaps = @($regPlan | ForEach-Object { $_.Snap })

    $backup = [ordered]@{
        Version  = 2
        Created  = (Get-Date).ToString('o')
        Expires  = (Get-Date).AddSeconds($Seconds + 2).ToString('o')
        Script   = $PersistFile
        Prefs    = $prefsBefore
        Tasks    = $tasks
        Services = $serviceSnaps
        Reg      = $regSnaps
        Products = $products
    }
    try {
        Save-Backup $backup
    } catch {
        $result.Errors += "Backup: $($_.Exception.Message)"
        Write-Log "Backup fallo: $($_.Exception.Message)"
    }

    try {
        Register-RestoreTask $Seconds
        $result.TaskOk = $true
    } catch {
        $result.Errors += "Tarea de restauracion: $($_.Exception.Message)"
        Write-Log "Register-RestoreTask fallo: $($_.Exception.Message)"
    }

    # Tareas programadas de terceros y de Defender.
    foreach ($t in $tasks) {
        if ($t.Disabled) { continue }
        try {
            Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop | Out-Null
            $result.Tasks++
        } catch {
            Write-Log "Disable-ScheduledTask $($t.Path)$($t.Name) fallo: $($_.Exception.Message)"
        }
    }

    # Politicas de Defender.
    foreach ($r in $regPlan) {
        try {
            if (-not (Test-Path -LiteralPath $r.Path)) { $null = New-Item -Path $r.Path -Force -ErrorAction Stop }
            Set-ItemProperty -LiteralPath $r.Path -Name $r.Name -Value $r.Value -Type DWord -ErrorAction Stop
        } catch {
            Write-Log "Reg $($r.Path)\$($r.Name) fallo: $($_.Exception.Message)"
        }
    }

    # Tamper Protection: bajar el servicio de seguridad y reescribir las claves.
    if ($tamperBefore) {
        $null = & sc.exe stop SecurityHealthService 2>&1
        Start-Sleep -Milliseconds 800
        foreach ($tr in $TamperRegs) {
            try {
                if (-not (Test-Path -LiteralPath $tr[0])) { $null = New-Item -Path $tr[0] -Force -ErrorAction Stop }
                Set-ItemProperty -LiteralPath $tr[0] -Name $tr[1] -Value $tr[2] -Type DWord -ErrorAction Stop
            } catch { Write-Log "Tamper $($tr[1]) fallo: $($_.Exception.Message)" }
        }
        Start-Sleep -Milliseconds 400
        foreach ($tr in $TamperRegs) {
            try { Set-ItemProperty -LiteralPath $tr[0] -Name $tr[1] -Value $tr[2] -Type DWord -ErrorAction SilentlyContinue } catch {}
        }
    }

    $prefRes = Disable-DefenderPrefs
    $result.DefenderPrefs = $prefRes

    # Servicios de Defender (servicios y drivers).
    $defenderResults = @()
    foreach ($name in $DefenderServices) {
        $type = Get-ServiceTypeValue $name
        if ($null -eq $type) { continue }
        $isDrv = ((($type -band 0x1) -ne 0) -or (($type -band 0x2) -ne 0)) -and (($type -band 0x30) -eq 0)
        if ($isDrv) { $res = Disable-Driver $name } else { $res = Disable-Service $name }
        $defenderResults += $res
        Write-Log ("Defender {0}: Configured={1} Stopped={2} State={3} {4}" -f $name, $res.Configured, $res.Stopped, $res.State, $res.Reason)
    }
    $result.Services = $defenderResults

    # Servicios y drivers de terceros.
    $thirdResults = @()
    foreach ($item in $third) {
        if ($item.Kind -eq 'Driver') { $res = Disable-Driver $item.Name } else { $res = Disable-Service $item.Name }
        $entry = [pscustomobject]@{
            Name        = $item.Name
            DisplayName = $item.DisplayName
            Kind        = $item.Kind
            Configured  = $res.Configured
            Stopped     = $res.Stopped
            State       = $res.State
            Reason      = $res.Reason
        }
        $thirdResults += $entry
        Write-Log ("Tercero {0} [{1}]: Configured={2} Stopped={3} State={4} {5}" -f $item.Name, $item.Kind, $res.Configured, $res.Stopped, $res.State, $res.Reason)
    }
    $result.ThirdParty = $thirdResults

    $result.Processes = Stop-VendorProcesses

    # Estado final de Defender.
    $mpAfter = Get-MpStatus
    $tamperAfter = $false
    if ($mpAfter -and $mpAfter.PSObject.Properties['IsTamperProtected']) {
        $tamperAfter = [bool]$mpAfter.IsTamperProtected
    }
    $result.TamperAfter = $tamperAfter
    if ($result.DefenderPresent) {
        $rt = $null
        if ($mpAfter -and $mpAfter.PSObject.Properties['RealTimeProtectionEnabled']) {
            $rt = [bool]$mpAfter.RealTimeProtectionEnabled
        }
        if ($null -ne $rt) {
            $result.DefenderOk = (-not $rt)
        } else {
            $result.DefenderOk = ($prefRes.Applied -gt 0 -and $prefRes.Failed -eq 0)
        }
    }

    Write-Log ("Disable-All fin: DefenderOk={0} Terceros={1} Tareas={2} TaskOk={3}" -f $result.DefenderOk, $thirdResults.Count, $result.Tasks, $result.TaskOk)
    return [pscustomobject]$result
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
    $glyphs = [char[]](@(48..57) + @(65..90))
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
            if ($Yes) { $argList += '-Yes' }
            if ($Duration) { $argList += @('-Duration', "`"$Duration`"") }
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

    if (-not $Yes) {
        $answer = Read-Host 'Quieres desactivar el antivirus? (S/N)'
        if ($answer.Trim() -notmatch '^(s|si|y|yes)$') {
            Write-Host 'Cancelado.' -ForegroundColor DarkGray
            return
        }
    }

    $total = 0
    if ($Duration) {
        $preset = Get-DurationSeconds $Duration
        if ($preset -ge 1 -and $preset -le 86400) { $total = $preset }
    }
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
    Write-Step 'Desactivando Windows Defender y antivirus de terceros...'
    $result = Disable-All $total

    $components = @()
    if ($result.DefenderPresent) {
        if ($result.DefenderOk) {
            Write-Ok 'Windows Defender desactivado' '    '
            $components += 'Windows Defender'
        } else {
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            if ($result.TamperAfter) {
                Write-Host 'Windows Defender sigue activo (Tamper Protection activo; usar modo seguro si persiste)' -ForegroundColor Yellow
            } else {
                Write-Host 'Windows Defender sigue activo (acceso denegado o proteccion del sistema)' -ForegroundColor Yellow
            }
            Write-Log 'Defender no se pudo desactivar completamente'
        }
    }

    foreach ($item in $result.ThirdParty) {
        $label = $item.DisplayName
        if (-not $label) { $label = $item.Name }
        if ($item.Kind -eq 'Driver') { $label = "$label [driver]" }
        if ($item.Configured) {
            $note = ''
            if (-not $item.Stopped) {
                if ($item.Kind -eq 'Driver') { $note = ' (se apaga al reiniciar)' }
                else { $note = " (sigue en $($item.State) hasta reiniciar)" }
            }
            Write-Ok ("{0} desactivado{1}" -f $label, $note) '    '
            $components += $label
        } else {
            $reason = ''
            if ($item.Reason) {
                $reason = ' - ' + ($item.Reason -replace '\s+', ' ')
                if ($reason.Length -gt 90) { $reason = $reason.Substring(0, 90) + '...' }
            }
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            Write-Host ("{0} no se pudo desactivar (estado: {1}){2}" -f $label, $item.State, $reason) -ForegroundColor Yellow
            Write-Log ("Tercero no desactivado: {0} ({1}){2}" -f $label, $item.State, $reason)
        }
    }

    if ($result.Services -and $result.Services.Count -gt 0) {
        $defFail = @($result.Services | Where-Object { -not $_.Configured })
        if ($defFail.Count -gt 0) {
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            Write-Host ("{0} servicio(s)/driver(s) de Defender bloqueados: {1}" -f $defFail.Count, (($defFail | ForEach-Object { $_.Name }) -join ', ')) -ForegroundColor Yellow
        }
    }
    if ($result.Tasks -gt 0) {
        Write-Ok ("{0} tarea(s) programada(s) desactivada(s)" -f $result.Tasks) '    '
    }
    if ($result.Processes) {
        if ($result.Processes.Stopped.Count -gt 0) {
            Write-Ok ("{0} proceso(s) de antivirus cerrado(s)" -f $result.Processes.Stopped.Count) '    '
        }
        if ($result.Processes.Blocked.Count -gt 0) {
            Write-Host '    [!] ' -NoNewline -ForegroundColor Yellow
            Write-Host ("{0} proceso(s) no se pudieron cerrar (autoproteccion)" -f $result.Processes.Blocked.Count) -ForegroundColor Yellow
        }
    }
    if ($result.Products -and $result.Products.Count -gt 0) {
        Write-Step 'Productos de seguridad detectados:'
        foreach ($p in $result.Products) { Write-Host ("    - {0} [{1}]" -f $p.Name, $p.State) }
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
        if (-not $Yes) { [void](Read-Host 'Presiona Enter para salir') }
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
    if (-not $Yes) { [void](Read-Host 'Presiona Enter para salir') }
}

Invoke-Main

