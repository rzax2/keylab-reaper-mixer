[CmdletBinding()]
param(
    [string]$ResourcePath = (Join-Path $env:APPDATA 'REAPER'),
    [ValidateSet('KeyLab 49 mk3 DAW','KeyLab 61 mk3 DAW','KeyLab 88 mk3 DAW')][string]$MidiPort,
    [switch]$Manual
)

. (Join-Path $PSScriptRoot 'Setup Common.ps1')
$profile = Get-ClosedProfile $ResourcePath
$ini = Join-Path $profile 'reaper.ini'
$scripts = Join-Path $profile 'Scripts'
$destination = Join-Path $scripts 'KeyLab Mixer'
$startup = Join-Path $scripts '__startup.lua'
if (Test-Path -LiteralPath $destination) { throw 'KeyLab Mixer already exists in this profile. Uninstall it before reinstalling.' }

$ports = Get-Ports $profile
if (-not $MidiPort) {
    $available = @($portNames | Where-Object { $ports.Values -contains $_ })
    if ($available.Count -ne 1) { throw 'REAPER must list exactly one supported KeyLab DAW port, or specify -MidiPort.' }
    $MidiPort = $available[0]
}
$slots = Get-PortSlots $ports $MidiPort
$before = Read-ProfileText $ini
$block = Get-SurfaceBlock $before
$matches = @(Get-KeyLabSurfaces $block $slots)
if ($matches.Count -gt 1) { throw 'More than one MCU surface uses the KeyLab DAW ports. No settings were changed.' }
$original = $null
if ($matches.Count -eq 1) { $original = $matches[0] }
$after = $before
if ($original) {
    $remaining = @(for ($index = 0; $index -lt $block.Values.Count; $index++) {
        if ($index -ne $original.Index) { $block.Values[$index] }
    })
    $after = Set-SurfaceBlock $before $block $remaining
}

$startupExisted = [IO.File]::Exists($startup)
$startupBefore = if ($startupExisted) { Read-ProfileText $startup } else { '' }
$hook = ''
if (-not $Manual) {
    if ($startupBefore.Contains($marker)) { throw 'The KeyLab startup hook already exists. No settings were changed.' }
    $hook = Get-StartupHook $startupBefore
}
foreach ($name in $payload) {
    if (-not [IO.File]::Exists((Join-Path $PSScriptRoot $name))) { throw "The package is missing $name." }
}

$iniChanged = $false
$startupChanged = $false
New-Item -ItemType Directory -Path $destination -ErrorAction Stop | Out-Null
try {
    $hashes = [ordered]@{}
    foreach ($name in $payload) {
        $target = Join-Path $destination $name
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $target
        Unblock-File -LiteralPath $target
        $hashes[$name] = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
    }
    [IO.File]::WriteAllText((Join-Path $destination 'midi-port.txt'), $MidiPort + [Environment]::NewLine)
    $state = [ordered]@{
        Version = 1; Release = '1.1.0'; Port = $MidiPort; Surface = $original; StartupHook = $hook;
        StartupExisted = $startupExisted; Hashes = $hashes
    }
    [IO.File]::WriteAllText((Join-Path $destination 'setup-state.json'), ($state | ConvertTo-Json -Depth 5))

    if ($after -ne $before) {
        Write-ProfileText $ini $after
        $iniChanged = $true
    }
    if ($hook) {
        $bom = [string][char]0xEF + [char]0xBB + [char]0xBF
        $offset = if ($startupBefore.StartsWith($bom, [StringComparison]::Ordinal)) { 3 } else { 0 }
        if ($startupBefore.Substring($offset).StartsWith('#!')) {
            $endOfShebang = $startupBefore.IndexOf([char]10, $offset)
            if ($endOfShebang -lt 0) { throw 'The startup script contains an unterminated shebang.' }
            $offset = $endOfShebang + 1
        }
        Write-ProfileText $startup ($startupBefore.Insert($offset, $hook))
        $startupChanged = $true
    }
} catch {
    if ($startupChanged) {
        if ($startupExisted) { Write-ProfileText $startup $startupBefore } else { [IO.File]::Delete($startup) }
    }
    if ($iniChanged) { Write-ProfileText $ini $before }
    foreach ($name in ($payload + 'midi-port.txt' + 'setup-state.json')) {
        [IO.File]::Delete((Join-Path $destination $name))
    }
    [IO.Directory]::Delete($destination)
    throw
}

Write-Output "Installed KeyLab Mixer 1.1.0 for $MidiPort in $destination."
Write-Output 'Use Pad Bank DAW for REAPER commands and banks A-D for musical notes.'
if ($original) { Write-Output 'Saved and removed the dedicated KeyLab MCU entry. Uninstall restores it.' }
if ($Manual) { Write-Output 'In REAPER, load Scripts/KeyLab Mixer/KeyLab Mixer.lua from the Action List.' }
else { Write-Output 'Automatic startup is enabled. Open REAPER with the KeyLab in DAW mode.' }
