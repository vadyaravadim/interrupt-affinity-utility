# Live check of the script on the real system. The `live` job of
# vadyaravadim/latency-toolbox-ci runs this file on windows-2022, windows-2025 and
# windows-11-arm, under Windows PowerShell 5.1 and pwsh, with the script run by the
# same PowerShell. It runs the script with -Status and -Status -ShowAll, compares
# both tables with what Get-PnpDevice and the registry say on this machine, and
# checks that neither run changes anything. It never proves the Out-GridView
# pickers, a registry write or an undo file: -Status is the only mode that runs
# without a window.
param(
    [Parameter(Mandatory)][string]$Script,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Ps
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Script = (Resolve-Path -LiteralPath $Script).Path
$folder = Split-Path -Parent $Script
# The registry exports go into a folder of their own, so the check of $Root below
# sees only what the script may leave there.
$work = Join-Path $Root "interrupt-affinity-utility-live-$PID"
New-Item -ItemType Directory -Path $work -Force | Out-Null
$problems = New-Object 'Collections.Generic.List[string]'
$label = 'start'

# The classes the script keeps without -ShowAll and the policy names it prints,
# both as in the script: the check expects the cells the script shows.
$includeClassGuids = @(
    '{4d36e968-e325-11ce-bfc1-08002be10318}',  # Display
    '{4d36e972-e325-11ce-bfc1-08002be10318}',  # Net
    '{4d36e96c-e325-11ce-bfc1-08002be10318}',  # Media
    '{36fc9e60-c465-11cf-8056-444553540000}'   # USB host controllers
)
$audioBusServices = @('HDAudBus', 'IntcAudioBus')
$policyNames = @{
    0 = 'MachineDefault'
    1 = 'AllCloseProcessors'
    2 = 'OneCloseProcessor'
    3 = 'AllProcessors'
    4 = 'SpecifiedProcessors'
    5 = 'SpreadMessages'
    6 = 'Steered (system)'
}

function Write-Note([string[]]$Lines) { foreach ($l in $Lines) { Write-Host $l } }
function Add-Problem([string]$Text) { $problems.Add("$label - $Text"); Write-Host "PROBLEM: $Text" }

function Get-DeviceCells([string]$Path) {
    # The policy and core cells of one device, read here from the registry.
    $policy = 'Default'
    $cores = '-'
    if (Test-Path -LiteralPath $Path) {
        $key = Get-Item -LiteralPath $Path
        $dp = $key.GetValue('DevicePolicy')
        if ($null -ne $dp) {
            $dpInt = $dp -as [int]
            $policy = if ($null -ne $dpInt -and $policyNames[$dpInt]) { $policyNames[$dpInt] } else { "Unknown ($dp)" }
        }
        $aso = $key.GetValue('AssignmentSetOverride')
        if ($null -ne $aso) {
            $mask = $null
            if ($aso -is [byte[]]) {
                $padded = New-Object byte[] 8
                [Array]::Copy($aso, $padded, [Math]::Min($aso.Length, 8))
                $mask = [BitConverter]::ToUInt64($padded, 0)
            } elseif ($aso -is [int])  { $mask = [BitConverter]::ToUInt32([BitConverter]::GetBytes($aso), 0) }
            elseif ($aso -is [long]) { $mask = [BitConverter]::ToUInt64([BitConverter]::GetBytes($aso), 0) }
            if ($null -eq $mask) {
                $cores = "Unreadable ($aso)"
            } else {
                $set = @(0..63 | Where-Object { ($mask -shr $_) -band 1 })
                $cores = '-'
                if ($set.Count) {
                    $start = $prev = $set[0]
                    $list = New-Object 'Collections.Generic.List[string]'
                    foreach ($i in @($set | Select-Object -Skip 1)) {
                        if ($i -ne $prev + 1) {
                            $list.Add($(if ($start -eq $prev) { "$start" } else { "$start-$prev" }))
                            $start = $i
                        }
                        $prev = $i
                    }
                    $list.Add($(if ($start -eq $prev) { "$start" } else { "$start-$prev" }))
                    $cores = $list -join ','
                }
            }
        }
    }
    [pscustomobject]@{ Policy = $policy; Cores = $cores }
}

function Get-Devices {
    # Every present PCI device with an Interrupt Management key, and whether the
    # script lists it without -ShowAll.
    foreach ($d in @(Get-PnpDevice -PresentOnly)) {
        if ($d.InstanceId -notlike 'PCI\*' -or -not $d.FriendlyName) { continue }
        $im = "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters\Interrupt Management"
        if (-not (Test-Path -LiteralPath $im)) { continue }
        [pscustomobject]@{
            Name  = $d.FriendlyName
            Path  = "$im\Affinity Policy"
            Shown = ($d.ClassGuid -in $includeClassGuids -or $d.Service -in $audioBusServices)
        }
    }
}

function Get-AffinityLines([string]$Tag) {
    # Every value under an "Interrupt Management\Affinity Policy" key of a present
    # or removed PCI device, exported from the registry.
    $file = Join-Path $work "$Tag-pci.reg"
    & reg.exe export 'HKLM\SYSTEM\CurrentControlSet\Enum\PCI' $file /y | Out-Null
    if ($LASTEXITCODE) { throw "reg export of Enum\PCI failed with exit code $LASTEXITCODE" }
    $key = ''
    foreach ($line in [IO.File]::ReadAllLines($file)) {
        if ($line -match '^\[(.+)\]$') { $key = $Matches[1] }
        elseif ($key -like '*\Device Parameters\Interrupt Management\Affinity Policy' -and $line) { "$key :: $($line.Trim())" }
    }
}

function Get-UndoFiles { @(Get-ChildItem -LiteralPath $folder -Filter 'affinity_undo_*.reg' | ForEach-Object Name | Sort-Object) }
function Get-RootFiles {
    # What the script could leave in the folder the pipeline hands over: an undo
    # file, or a saved copy of the script. Other files there belong to other programs.
    @(Get-ChildItem -LiteralPath $Root |
        Where-Object { $_.Name -like 'affinity_undo_*.reg' -or $_.Name -like 'interrupt-affinity-utility*' } |
        ForEach-Object Name | Sort-Object)
}

function Invoke-Utility([string[]]$Switches) {
    $ErrorActionPreference = 'Continue'
    $out = @(& $Ps -NoProfile -ExecutionPolicy Bypass -File $Script @Switches 2>&1 |
        ForEach-Object { "$_" -replace '\x1b\[[0-9;]*[A-Za-z]', '' })
    $code = $LASTEXITCODE
    Write-Note "> interrupt-affinity-utility.ps1 $($Switches -join ' ')"
    $out | ForEach-Object { Write-Host "  $_" }
    if ($code -ne 0) { Add-Problem "exit code $code" }
    if (@($out | Where-Object { $_ -match '^ERROR:' }).Count) { Add-Problem 'the run printed an ERROR: line' }
    return , @($out)
}

function Get-TableRows([string[]]$Out) {
    # Rows of "Format-Table Name, Policy, Cores -AutoSize -Wrap". Column edges come
    # from the header line: Windows PowerShell 5.1 pads a cell past the width of its
    # dashes, so the dash line is not where the cells start. A device name of
    # about 100 characters or more makes the table wider than the output, and the
    # table then shows Name and Policy only: the Cores column is left out.
    $head = -1
    for ($i = 0; $i -lt $Out.Count; $i++) {
        if ($Out[$i] -match '^\s*Name\s+Policy(\s+Cores)?\s*$') { $head = $i; break }
    }
    if ($head -lt 0) { return @() }
    $policyStart = $Out[$head].IndexOf(' Policy') + 1
    $coresStart = $Out[$head].IndexOf(' Cores') + 1
    $rows = New-Object 'Collections.Generic.List[object]'
    for ($i = $head + 1; $i -lt $Out.Count -and $Out[$i].Trim(); $i++) {
        $line = $Out[$i]
        if ($line -match '^-+( +-+)*\s*$' -or $line.Length -le $policyStart) { continue }
        # A row may end before the Cores column: PowerShell 7 trims trailing blanks.
        $policyEnd = [Math]::Min($(if ($coresStart) { $coresStart } else { $line.Length }), $line.Length)
        $policy = $line.Substring($policyStart, $policyEnd - $policyStart).Trim()
        if (-not $policy) { continue }
        $rows.Add([pscustomobject]@{
            Name   = $line.Substring(0, $policyStart).Trim()
            Policy = $policy
            Cores  = $(if ($coresStart -and $line.Length -gt $coresStart) { $line.Substring($coresStart).Trim() } else { '' })
        })
    }
    $rows.ToArray()
}

function Test-Run([string]$Name, [string[]]$Out, [object[]]$Devices, [bool]$ShowAll) {
    $rows = @(Get-TableRows $Out)
    $hasCores = @($Out | Where-Object { $_ -match '^\s*Name\s+Policy\s+Cores\s*$' }).Count -gt 0
    # The script prints the hidden count only when it hid at least one device.
    $hiddenMatch = [regex]::Match(($Out -join "`n"), '(?m)^(\d+) more device\(s\)')
    $hidden = if ($hiddenMatch.Success) { [int]$hiddenMatch.Groups[1].Value } else { 0 }
    $none = @($Out | Where-Object { $_ -match '^No matching devices found' }).Count
    $shown = @($Devices | Where-Object { $_.Shown })
    Write-Note "rows: $($rows.Count), hidden: $hidden, empty note: $none, PCI devices with an Interrupt Management key: $($Devices.Count), listed without -ShowAll: $($shown.Count)"

    if (@($Out | Where-Object { $_ -match '^\s*INTERRUPT AFFINITY UTILITY ' }).Count -ne 1) { Add-Problem 'the banner is printed exactly once' }
    if ($none) {
        # The script prints this line instead of a table and before the hidden count.
        if ($ShowAll -and $Devices.Count) { Add-Problem "-ShowAll lists no device for $($Devices.Count) PCI device(s)" }
        elseif (-not $ShowAll -and $shown.Count) { Add-Problem "-Status lists no device for $($shown.Count) device(s) the default filter keeps" }
        elseif ($rows.Count) { Add-Problem 'a run that found no matching device still prints device rows' }
    } else {
        if (-not $rows.Count) {
            Add-Problem 'the run printed neither a table nor the empty-filter line'
        } elseif ($ShowAll -and $rows.Count -ne $Devices.Count) {
            Add-Problem "$($rows.Count) rows for $($Devices.Count) PCI device(s) with an Interrupt Management key"
        } elseif (-not $ShowAll -and ($rows.Count -ne $shown.Count -or $hidden -ne ($Devices.Count - $shown.Count))) {
            Add-Problem "$($rows.Count) rows and $hidden hidden device(s), expected $($shown.Count) and $($Devices.Count - $shown.Count)"
        }
        if (-not $hasCores) {
            Write-Host 'NOTE: a device name makes the table wider than the output, so the Cores column is not shown and the core cells are NOT PROVEN'
        }
    }
    $unmatched = 0
    foreach ($row in $rows) {
        $d = @($Devices | Where-Object { $_.Name -eq $row.Name })
        if ($d.Count -ne 1) { $unmatched++; continue }
        $cells = Get-DeviceCells $d[0].Path
        if ($row.Policy -ne $cells.Policy) { Add-Problem "$($row.Name): the table says $($row.Policy), the registry says $($cells.Policy)" }
        if ($hasCores -and $row.Cores -ne $cells.Cores) { Add-Problem "$($row.Name): the table says $($row.Cores) core(s), the registry says $($cells.Cores)" }
    }
    if ($unmatched) { Write-Host "NOTE: $unmatched row(s) of $Name have a name that belongs to no single device, so their cells are not checked" }
}

$nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$psVersion = & $Ps -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
Write-Note "$($nt.ProductName) $($nt.DisplayVersion), build $($nt.CurrentBuild).$($nt.UBR), $($cpu.Name.Trim()), $env:PROCESSOR_ARCHITECTURE"
Write-Note "PowerShell $($PSVersionTable.PSVersion) runs the check, $psVersion runs the script"
Write-Note "Elevated: $(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))"

$devices = @(Get-Devices)
foreach ($d in $devices) {
    $cells = Get-DeviceCells $d.Path
    $flag = if ($d.Shown) { 'listed' } else { 'hidden without -ShowAll' }
    Write-Note "  $($d.Name) | $($cells.Policy) | $($cells.Cores) | $flag"
}
if (-not $devices.Count) { Write-Note 'NOTE: no PCI device with an Interrupt Management key on this machine, so the tables hold no row to compare' }

$before = @(Get-AffinityLines 'before')
$undoBefore = @(Get-UndoFiles)
$rootBefore = @(Get-RootFiles)
Write-Note "affinity values before: $($before.Count)"

$label = '-Status'
$status = Invoke-Utility @('-Status')
Test-Run '-Status' $status $devices $false

$label = '-Status -ShowAll'
$all = Invoke-Utility @('-Status', '-ShowAll')
Test-Run '-Status -ShowAll' $all $devices $true

$label = 'after the runs'
$after = @(Get-AffinityLines 'after')
$changed = @(Compare-Object $before $after)
if ($changed.Count) { Add-Problem 'a value under an Affinity Policy key changed between before and after'; $changed | ForEach-Object { Write-Host "  $($_.SideIndicator) $($_.InputObject)" } }
if (@(Compare-Object $undoBefore @(Get-UndoFiles)).Count) { Add-Problem 'an undo file appeared or disappeared' }
if (@(Compare-Object $rootBefore @(Get-RootFiles)).Count) { Add-Problem 'the script left a file in the folder the pipeline hands over' }

Write-Note ''
Write-Note "Problems: $($problems.Count)"
$problems | ForEach-Object { Write-Host "  $_" }
exit ([int]($problems.Count -gt 0))
