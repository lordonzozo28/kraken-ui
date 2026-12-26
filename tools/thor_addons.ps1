# Put the Kraken add-ons on an Android handheld (the Thor) over adb, and turn them all on.
#
#   tools\thor_addons.ps1 [-Extra <a folder of more add-ons>]
#
# Layers, later ones winning: Ashita's own libs (common, imgui, settings...), this repo's
# kraken-ui/ashita/addons, then each -Extra folder (one holding addons/ or ashita/addons/, or the
# addons folder itself). An -Extra with ashita/config also brings its settings, and its
# ashita/scripts/default.txt says which add-ons load, in order. Takes effect the next time the game
# starts; it does not close the game.
param(
    [string[]]$Extra = @(),
    [string]$Ashita = 'C:\Ashita\addons',
    [string]$Adb = 'adb',
    [string]$Package = 'com.rubymatrix.xionanything'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$data = "/sdcard/Android/data/$Package/files/data"

function Resolve-Addons([string]$dir) {
    foreach ($sub in @('ashita\addons', 'addons', '')) {
        $p = if ($sub) { Join-Path $dir $sub } else { $dir }
        if (Test-Path (Join-Path $p 'libs')) { return $p }
        if ($sub -eq '' -and (Test-Path $p)) { return $p }
    }
    throw "no add-ons folder in $dir"
}

$stage = Join-Path ([IO.Path]::GetTempPath()) ("thor-addons-" + [guid]::NewGuid().ToString('n').Substring(0, 8))
$addons = Join-Path $stage 'addons'
New-Item -ItemType Directory -Force (Join-Path $addons 'libs') | Out-Null
try {
    if (Test-Path (Join-Path $Ashita 'libs')) {
        Copy-Item -Recurse -Force (Join-Path $Ashita 'libs\*') (Join-Path $addons 'libs')
    } else { Write-Warning "no Ashita libs at $Ashita\libs (common.lua, imgui.lua...): add-ons may not load" }
    $sources = @(Join-Path $root 'kraken-ui\ashita\addons') + @($Extra | ForEach-Object { Resolve-Addons $_ })
    foreach ($s in $sources) {
        Write-Host "adding $s"
        Copy-Item -Recurse -Force (Join-Path $s '*') $addons
    }
    $order = @()
    foreach ($e in $Extra) {
        $conf = Join-Path $e 'ashita\config'
        if (Test-Path $conf) {
            Write-Host "adding $conf"
            Copy-Item -Recurse -Force $conf $stage
        }
        $load = Join-Path $e 'ashita\scripts\default.txt'
        if (Test-Path $load) {
            $order = @(Get-Content $load | ForEach-Object { if ($_ -match '^\s*/addon\s+load\s+(\S+)') { $Matches[1] } })
        }
    }
    $all = Get-ChildItem $addons -Directory | Where-Object { $_.Name -ne 'libs' -and (Test-Path (Join-Path $_.FullName "$($_.Name).lua")) } | ForEach-Object Name
    $names = if ($order.Count) { @($order | Where-Object { $all -contains $_ }) } else { $all }
    $tar = Join-Path $stage 'addons.tar'
    $parts = @('addons') + @(if (Test-Path (Join-Path $stage 'config')) { 'config' })
    & "$env:SystemRoot\System32\tar.exe" -cf $tar -C $stage @parts
    & $Adb push $tar /sdcard/Download/thor-addons.tar | Out-Null
    # unpacked as the app (run-as): folders the game made are its own, closed to adb's shell
    & $Adb shell "mkdir -p $data/ashita; cat /sdcard/Download/thor-addons.tar | run-as $Package tar -mxf - -C $data/ashita; rm /sdcard/Download/thor-addons.tar"
    # every add-on on (a failed load is saved as off; this turns them back on)
    $cfg = "# Config > Addons: the addons that load with the game (on) and the ones known but left off.`n" + (($names | ForEach-Object { "$_ = on" }) -join "`n") + "`n"
    $cfgFile = Join-Path $stage 'addons.cfg'
    [IO.File]::WriteAllText($cfgFile, $cfg, (New-Object Text.UTF8Encoding $false))
    & $Adb push $cfgFile "$data/addons.cfg" | Out-Null
    Write-Host ("on the device, all on: " + ($names -join ', '))
    Write-Host 'restart the game to load them (installing a build restarts it too)'
} finally {
    Remove-Item -Recurse -Force $stage
}
