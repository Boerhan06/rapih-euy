param(
  [string]$InstallPath = "D:\VSBuildTools",
  [string]$TempRoot = "D:\VSBuildTools\_tmp"
)

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  Write-Host "Script ini harus dijalankan lewat PowerShell 'Run as Administrator'." -ForegroundColor Yellow
  Write-Host "Klik kanan PowerShell -> Run as Administrator, lalu jalankan:" -ForegroundColor Cyan
  Write-Host "  cd `"$PSScriptRoot\..`"; powershell -ExecutionPolicy Bypass -File scripts\setup-windows-toolchain.ps1"
  exit 1
}

$setupExe = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\setup.exe"
if (-not (Test-Path $setupExe)) {
  Write-Error "Visual Studio Installer (setup.exe) tidak ditemukan di: $setupExe"
  exit 1
}

$cDrive = Get-PSDrive C
$freeC_GB = [math]::Round($cDrive.Free / 1GB, 2)
Write-Host "Free space di C: $freeC_GB GB"
if ($freeC_GB -lt 3.5) {
  Write-Warning "Ruang kosong di drive C: tersisa $freeC_GB GB. Windows 11 SDK umumnya butuh ~2-3.5 GB di C:\Program Files (x86)\Windows Kits\10."
}

$staleTemp = Join-Path $env:TEMP "drvg3ll4"
if (Test-Path $staleTemp) {
  Write-Host "Membersihkan sisa temp download VS sebelumnya ($staleTemp)..."
  Remove-Item -Path $staleTemp -Recurse -Force -ErrorAction SilentlyContinue
}

New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null
$env:TEMP = $TempRoot
$env:TMP = $TempRoot

Write-Host "Melengkapi Visual Studio Build Tools di $InstallPath ..." -ForegroundColor Cyan
$setupArgs = @(
  "modify",
  "--installPath", $InstallPath,
  "--add", "Microsoft.VisualStudio.Workload.VCTools",
  "--add", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
  "--add", "Microsoft.VisualStudio.Component.VC.CMake.Project",
  "--add", "Microsoft.VisualStudio.Component.Windows11SDK.22621",
  "--nocache",
  "--passive",
  "--norestart",
  "--locale", "en-US"
)

$proc = Start-Process -FilePath $setupExe -ArgumentList $setupArgs -Wait -PassThru
Remove-Item -Path $TempRoot -Recurse -Force -ErrorAction SilentlyContinue

if ($proc.ExitCode -ne 0) {
  Write-Error "VS Build Tools setup gagal dengan exit code $($proc.ExitCode)."
  exit $proc.ExitCode
}

Write-Host "VS Build Tools selesai dilengkapi. Silakan jalankan: npm run build" -ForegroundColor Green
