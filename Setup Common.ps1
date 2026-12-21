$ErrorActionPreference = 'Stop'
$byteEncoding = [Text.Encoding]::GetEncoding(28591)
$portNames = @('KeyLab 49 mk3 DAW', 'KeyLab 61 mk3 DAW', 'KeyLab 88 mk3 DAW')
$payload = @(
    'KeyLab Mixer.lua'
    'KeyLab Display Packets.lua'
    'KeyLab Pad Actions.lua'
    'KeyLab Strip Controls.lua'
    'KeyLab Mixer Modes.lua'
    'KeyLab FX Maps.lua'
    'KeyLab Send Controls.lua'
    'KeyLab MIDI.ps1'
)
$marker = '-- BEGIN KEYLAB REAPER MIXER'
$startupLines = @(
    $marker
    'do'
    '    local path = reaper.GetResourcePath() .. "/Scripts/KeyLab Mixer/KeyLab Mixer.lua"'
    '    local script, errorMessage = loadfile(path)'
    '    local ok = false'
    '    if script then ok, errorMessage = pcall(script) end'
    '    if not ok then'
    '        local log = io.open(reaper.GetResourcePath() .. "/Scripts/KeyLab Mixer/KeyLab Mixer.log", "a")'
    '        if log then log:write(tostring(errorMessage), "\n"); log:close() end'
    '    end'
    'end'
    '-- END KEYLAB REAPER MIXER'
)

function Get-ClosedProfile([string]$Path) {
    $profile = (Resolve-Path -LiteralPath $Path).ProviderPath
    $ini = Join-Path $profile 'reaper.ini'
    if (-not [IO.File]::Exists($ini)) { throw "No reaper.ini was found in $profile." }
    foreach ($process in Get-CimInstance Win32_Process -Filter "Name = 'reaper.exe'") {
        $config = [regex]::Match([string]$process.CommandLine, '(?i)(?:^|\s)-cfgfile\s+(?:"([^"]+)"|(\S+))')
        $active = if ($config.Success) { $config.Groups[1].Value + $config.Groups[2].Value }
        if (-not $active -or -not [IO.Path]::IsPathRooted($active) -or
            [IO.Path]::GetFullPath($active) -eq [IO.Path]::GetFullPath($ini)) {
            throw 'Close REAPER before installing or uninstalling the KeyLab mixer.'
        }
    }
    return $profile
}

function Read-ProfileText([string]$Path) {
    return $byteEncoding.GetString([IO.File]::ReadAllBytes($Path))
}

function Write-ProfileText([string]$Path, [string]$Value) {
    $scratch = $Path + '.' + [guid]::NewGuid().ToString('N')
    $backup = $scratch + '.bak'
    try {
        [IO.File]::WriteAllBytes($scratch, $byteEncoding.GetBytes($Value))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($scratch, $Path, $backup) }
        else { [IO.File]::Move($scratch, $Path) }
    } finally {
        [IO.File]::Delete($scratch)
        [IO.File]::Delete($backup)
    }
}

function Get-Ports([string]$Profile) {
    $path = Join-Path $Profile 'reaper-midihw.ini'
    if (-not [IO.File]::Exists($path)) {
        throw 'Open REAPER once with the KeyLab connected so it can register the DAW MIDI ports, then close it.'
    }
    $ports = @{}
    foreach ($entry in [regex]::Matches((Read-ProfileText $path), '(?m)^(in|on)(\d+)=([^\r\n]*)')) {
        $ports[$entry.Groups[1].Value + $entry.Groups[2].Value] = $entry.Groups[3].Value
    }
    return $ports
}

function Get-PortSlots($Ports, [string]$Name) {
    $inputIds = @($Ports.Keys | Where-Object { $_ -match '^in\d+$' -and $Ports[$_] -eq $Name })
    $outputIds = @($Ports.Keys | Where-Object { $_ -match '^on\d+$' -and $Ports[$_] -eq $Name })
    if ($inputIds.Count -ne 1 -or $outputIds.Count -ne 1) {
        throw "The REAPER profile does not identify one input and one output for $Name."
    }
    return @{ Input = $inputIds[0].Substring(2); Output = $outputIds[0].Substring(2) }
}

function Get-SurfaceBlock([string]$Text) {
    $block = [regex]::Match($Text, '(?m)^csurf_cnt=(\d+)(?:\r?\ncsurf_\d+=[^\r\n]*)*')
    $rows = @([regex]::Matches($block.Value, '(?m)^csurf_(\d+)=([^\r\n]*)'))
    if ($rows.Count -ne [regex]::Matches($Text, '(?m)^csurf_\d+=').Count -or
        ($block.Success -and [int]$block.Groups[1].Value -ne $rows.Count)) {
        throw 'The control-surface section is not in the expected REAPER format. No settings were changed.'
    }
    $values = @()
    foreach ($row in $rows) {
        if ([int]$row.Groups[1].Value -ne $values.Count) { throw 'The control-surface numbering is not contiguous.' }
        $values += $row.Groups[2].Value
    }
    return @{ Match = $block; Values = $values }
}

function Get-KeyLabSurfaces($Block, $Slots) {
    for ($index = 0; $index -lt $Block.Values.Count; $index++) {
        $row = $Block.Values[$index]
        $route = [regex]::Match($row, '^(MCU(?:EX)?\s+-?\d+\s+-?\d+\s+)(-?\d+)(\s+)(-?\d+)(.*)$')
        if (-not $route.Success) { continue }
        $inputMatches = $route.Groups[2].Value -eq $Slots.Input
        $outputMatches = $route.Groups[4].Value -eq $Slots.Output
        if ($inputMatches -xor $outputMatches) {
            throw "An MCU surface uses only one of the KeyLab DAW ports. Recheck that routing before continuing."
        }
        if ($inputMatches -and $outputMatches) { [pscustomobject]@{ Index = $index; Entry = $row } }
    }
}

function Set-SurfaceBlock([string]$Text, $Block, [string[]]$Values) {
    $newline = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = @("csurf_cnt=$($Values.Count)")
    for ($i = 0; $i -lt $Values.Count; $i++) { $lines += "csurf_$i=$($Values[$i])" }
    $replacement = $lines -join $newline
    if ($Block.Match.Success) {
        return $Text.Substring(0, $Block.Match.Index) + $replacement +
            $Text.Substring($Block.Match.Index + $Block.Match.Length)
    }
    $header = [regex]::Match($Text, '(?m)^\[REAPER\]\r?\n')
    if (-not $header.Success) { throw 'The REAPER settings header was not found.' }
    return $Text.Insert($header.Index + $header.Length, $replacement + $newline)
}

function Get-StartupHook([string]$Text) {
    $newline = if ($Text.Contains("`n") -and -not $Text.Contains("`r`n")) { "`n" } else { "`r`n" }
    return ($startupLines -join $newline) + $newline
}
