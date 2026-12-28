$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$distDir = Join-Path $repoRoot 'dist\RapihEuy'
$exePath = Join-Path $distDir 'RapihEuy.exe'
$sourceIcon = Join-Path $repoRoot 'rapih_ui\windows\runner\resources\app_icon.ico'
$distIcon = Join-Path $distDir 'app_icon.ico'

if (-not (Test-Path -LiteralPath $exePath)) {
    Write-Error "Built executable not found at '$exePath'. Run 'npm run build' first."
    exit 1
}

if (Test-Path -LiteralPath $sourceIcon) {
    $shouldCopyIcon = $true
    if (Test-Path -LiteralPath $distIcon) {
        $srcItem = Get-Item -LiteralPath $sourceIcon
        $dstItem = Get-Item -LiteralPath $distIcon
        if ($srcItem.LastWriteTimeUtc -le $dstItem.LastWriteTimeUtc -and $srcItem.Length -eq $dstItem.Length) {
            $shouldCopyIcon = $false
        }
    }
    if ($shouldCopyIcon) {
        Copy-Item -LiteralPath $sourceIcon -Destination $distIcon -Force
    }
}

$iconLocation = if (Test-Path -LiteralPath $distIcon) {
    "$distIcon,0"
} else {
    "$exePath,0"
}

$desktopDir = [Environment]::GetFolderPath('Desktop')
$programsDir = [Environment]::GetFolderPath('Programs')
$shortcutPaths = @(
    (Join-Path $desktopDir 'Rapih Euy.lnk'),
    (Join-Path $programsDir 'Rapih Euy.lnk')
)

$wsh = New-Object -ComObject WScript.Shell
try {
    foreach ($shortcutPath in $shortcutPaths) {
        $parentDir = Split-Path -Parent $shortcutPath
        if (-not (Test-Path -LiteralPath $parentDir)) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }

        $shortcut = $wsh.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $exePath
        $shortcut.WorkingDirectory = $distDir
        $shortcut.IconLocation = $iconLocation
        $shortcut.Description = 'Rapih Euy - PC Storage Manager'
        $shortcut.Save()
    }
} finally {
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($wsh)
}

Write-Host '[shortcut] Rapih Euy shortcuts installed:'
Write-Host "           Desktop    : $($shortcutPaths[0])"
Write-Host "           Start Menu : $($shortcutPaths[1])"
Write-Host "           Target     : $exePath"
Write-Host "           Icon       : $iconLocation"
