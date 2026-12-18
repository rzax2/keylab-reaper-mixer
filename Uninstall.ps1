[CmdletBinding()]
param([string]$ResourcePath = (Join-Path $env:APPDATA 'REAPER'))

. (Join-Path $PSScriptRoot 'Setup Common.ps1')
$profile = Get-ClosedProfile $ResourcePath
$ini = Join-Path $profile 'reaper.ini'
$destination = Join-Path $profile 'Scripts/KeyLab Mixer'
$startup = Join-Path $profile 'Scripts/__startup.lua'
$statePath = Join-Path $destination 'setup-state.json'
if (-not [IO.File]::Exists($statePath)) { throw 'No KeyLab Mixer installation record exists in this profile.' }
$state = [IO.File]::ReadAllText($statePath) | ConvertFrom-Json
if ($state.Version -ne 1 -or $state.Port -notin $portNames) { throw 'The KeyLab Mixer installation record is not recognized.' }

$before = Read-ProfileText $ini
$after = $before
if ($state.Surface) {
    $slots = Get-PortSlots (Get-Ports $profile) $state.Port
    $block = Get-SurfaceBlock $before
    $matches = @(Get-KeyLabSurfaces $block $slots)
    if ($matches.Count -gt 1) { throw 'More than one MCU surface is already using the KeyLab DAW ports.' }
    if ($matches.Count -eq 0) {
        $original = [regex]::Match($state.Surface.Entry, '^(MCU(?:EX)?\s+-?\d+\s+-?\d+\s+)(-?\d+)(\s+)(-?\d+)(.*)$')
        if (-not $original.Success) { throw 'The saved MCU entry is not recognized.' }
        $entry = $original.Groups[1].Value + $slots.Input + $original.Groups[3].Value +
            $slots.Output + $original.Groups[5].Value
        $entries = [Collections.Generic.List[string]]::new()
        foreach ($row in $block.Values) { $entries.Add($row) }
        $entries.Insert([Math]::Min([int]$state.Surface.Index, $entries.Count), $entry)
        $after = Set-SurfaceBlock $before $block $entries.ToArray()
    }
}

$startupChanged = $false
if ($state.StartupHook -and [IO.File]::Exists($startup)) {
    $startupBefore = Read-ProfileText $startup
    $expectedHook = [string]$state.StartupHook
    $position = $startupBefore.IndexOf($expectedHook, [StringComparison]::Ordinal)
    if ($position -lt 0 -and $startupBefore.Contains($marker)) {
        $alternateHook = if ($expectedHook.Contains("`r`n")) { $expectedHook.Replace("`r`n", "`n") }
            else { $expectedHook.Replace("`n", "`r`n") }
        $position = $startupBefore.IndexOf($alternateHook, [StringComparison]::Ordinal)
        if ($position -ge 0) { $expectedHook = $alternateHook }
    }
    if ($position -ge 0) {
        $startupAfter = $startupBefore.Remove($position, $expectedHook.Length)
        if ($startupAfter.Contains($marker)) { throw 'More than one KeyLab startup entry was found.' }
        $startupChanged = $true
    } elseif ($startupBefore.Contains($marker)) {
        throw 'The KeyLab startup block was edited. Remove that marked block manually, then rerun Uninstall.'
    }
}

$iniChanged = $false
try {
    if ($after -ne $before) {
        Write-ProfileText $ini $after
        $iniChanged = $true
    }
    if ($startupChanged) {
        if (-not $state.StartupExisted -and $startupAfter.Length -eq 0) { [IO.File]::Delete($startup) }
        else { Write-ProfileText $startup $startupAfter }
    }
} catch {
    if ($iniChanged) { Write-ProfileText $ini $before }
    throw
}

foreach ($name in $payload) {
    $file = Join-Path $destination $name
    if (-not [IO.File]::Exists($file)) { continue }
    $savedHash = $state.Hashes.PSObject.Properties[$name].Value
    if ($savedHash -eq (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash) { [IO.File]::Delete($file) }
    else { Write-Warning "Kept the modified file $file" }
}
foreach ($name in 'midi-port.txt', 'KeyLab Mixer.log', 'setup-state.json') {
    [IO.File]::Delete((Join-Path $destination $name))
}
if (-not @(Get-ChildItem -LiteralPath $destination -Force).Count) { [IO.Directory]::Delete($destination) }
Write-Output "Uninstalled KeyLab Mixer from $profile."
if ($state.Surface) { Write-Output 'The KeyLab has its MCU entry back.' }
if (-not $state.StartupHook) { Write-Output 'If you loaded the Lua action manually, remove its entry from the REAPER Action List.' }
