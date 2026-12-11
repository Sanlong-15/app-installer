# Install-from-USB.ps1
# Installs the apps saved in the "Installers" folder next to this file.
# No internet needed. Made by App Installer.
#   Double-click Install-from-USB.cmd, or run:  powershell -ExecutionPolicy Bypass -File Install-from-USB.ps1
#   -All      install everything without asking
#   -DryRun   only show what would be installed
#   -NoPause  do not wait for Enter at the end
#   -Shop     name printed at the top of the customer report (or put it in shop.txt)
# After installing it saves a report (shop details, PC health, apps and versions) on
# the Desktop and in the Reports folder on the stick. The report header comes from
# shop.txt next to this file: shop name on the first line, then phone, address, website.
param([switch]$All, [switch]$DryRun, [switch]$NoPause, [string]$Shop = 'App Installer')

$ErrorActionPreference = 'Continue'
$root = Join-Path $PSScriptRoot 'Installers'

function Stop-Here($code) {
  if (-not $NoPause) { Read-Host 'Press Enter to close' | Out-Null }
  exit $code
}

# Installers need administrator rights: ask once, then run again as administrator.
if (-not $DryRun) {
  $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
  if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argsList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($All) { $argsList += '-All' }
    if ($NoPause) { $argsList += '-NoPause' }
    $argsList += @('-Shop', "`"$Shop`"")
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argsList | Out-Null }
    catch { Write-Host 'Administrator rights are needed to install apps.' -ForegroundColor Yellow; Stop-Here 1 }
    exit 0
  }
}

if (-not (Test-Path -LiteralPath $root)) {
  Write-Host "No 'Installers' folder next to this script. Run Make-Offline-USB.ps1 first on a PC with internet." -ForegroundColor Yellow
  Stop-Here 1
}

# Read the few fields we need from the .yaml file that winget saved next to each installer.
function Read-Manifest([string]$path) {
  $t = Get-Content -LiteralPath $path -Raw
  $get = {
    param($key)
    if ($t -match "(?m)^[ \t]*-?[ \t]*$key[ \t]*:[ \t]*(.+?)[ \t]*$") {
      $v = $matches[1].Trim()
      if ($v.Length -ge 2 -and (($v[0] -eq "'" -and $v[-1] -eq "'") -or ($v[0] -eq '"' -and $v[-1] -eq '"'))) { $v = $v.Substring(1, $v.Length - 2) }
      return $v
    }
    return $null
  }
  [pscustomobject]@{
    Name    = (& $get 'PackageName')
    Version = (& $get 'PackageVersion')
    Type    = "$(& $get 'InstallerType')".ToLower()
    Silent  = (& $get 'Silent')
    Custom  = (& $get 'Custom')
  }
}

# PC health for the report. Each check is separate so one failure does not stop the rest.
function Get-PcHealth {
  $L = @()
  try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $L += ("Model    : $($cs.Manufacturer) $($cs.Model)").TrimEnd(); $L += ('RAM      : {0:N0} GB' -f ($cs.TotalPhysicalMemory / 1GB)) } catch {}
  try { $L += "Serial   : $((Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber)" } catch {}
  try { $L += "CPU      : $(@(Get-CimInstance Win32_Processor -ErrorAction Stop)[0].Name.Trim())" } catch {}
  try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $rv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $L += "Windows  : $($os.Caption) $($rv.DisplayVersion) (build $($os.BuildNumber))"
  } catch {}
  try {
    $lic = @(Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" -ErrorAction Stop)[0]
    $L += 'Activated: ' + $(if ($lic.LicenseStatus -eq 1) { 'Yes' } else { 'NO - needs a look' })
  } catch {}
  try { foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) { $L += ('Disk     : {0} ({1}, {2:N0} GB) health {3}' -f $d.FriendlyName, $d.MediaType, ($d.Size / 1GB), $d.HealthStatus) } } catch {}
  try { foreach ($v in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)) { if ($v.Size) { $L += ('Drive {0}: {1:N0} GB free of {2:N0} GB' -f $v.DeviceID.TrimEnd(':'), ($v.FreeSpace / 1GB), ($v.Size / 1GB)) } } } catch {}
  try {
    $full = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop)[0].FullChargedCapacity
    $des = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop)[0].DesignedCapacity
    if ($full -and $des) { $L += ('Battery  : {0:N0}% of its original capacity' -f (100 * $full / $des)) }
  } catch {}
  if (-not $L.Count) { $L += '(health details not available on this PC)' }
  return $L
}

# Job log: adds one line per job to jobs.csv on the USB stick (open it in Excel, or in the page's Job log).
function Get-JobPc {
  $m = ''; $sn = ''; $w = ''
  try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $m = ("$($cs.Manufacturer) $($cs.Model)").Trim() } catch {}
  try { $sn = "$((Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber)".Trim() } catch {}
  try { $w = "$((Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption)".Trim() } catch {}
  [pscustomobject]@{ Model = $m; Serial = $sn; Windows = $w }
}
function Add-JobLog([string]$dir, [string]$job, [string]$details, [string]$result) {
  if (-not $dir) { return }
  $dir = $dir.TrimEnd('\')
  if ($env:SystemDrive -and $dir -like "$($env:SystemDrive)*") { Write-Host 'Job log skipped: run this file from your USB stick to keep a job log (jobs.csv).' -ForegroundColor DarkGray; return }
  try {
    $pc = Get-JobPc
    $row = [pscustomobject]@{ Date = (Get-Date).ToString('yyyy-MM-dd HH:mm'); PC = $env:COMPUTERNAME; Model = $pc.Model; Serial = $pc.Serial; Windows = $pc.Windows; Job = $job; Details = $details; Result = $result }
    $f = Join-Path $dir 'jobs.csv'
    $row | Export-Csv -LiteralPath $f -Append -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
    Write-Host "Added to the job log: $f" -ForegroundColor DarkGray
  } catch { Write-Host "Could not add to the job log: $($_.Exception.Message)" -ForegroundColor Yellow }
}

# Same silent switches winget uses when an app's file does not list its own.
$defaultSwitches = @{
  msi      = '/quiet /norestart'
  wix      = '/quiet /norestart'
  burn     = '/quiet /norestart'
  nullsoft = '/S'
  inno     = '/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
}

function Install-One($yaml) {
  $m = Read-Manifest $yaml.FullName
  $stem = [IO.Path]::GetFileNameWithoutExtension($yaml.Name)
  $file = @(Get-ChildItem -LiteralPath $yaml.DirectoryName -File |
    Where-Object { $_.Extension -ne '.yaml' -and [IO.Path]::GetFileNameWithoutExtension($_.Name) -eq $stem })[0]
  if (-not $file) { return 'installer file is missing' }

  $sw = if ($m.Silent) { $m.Silent } else { $defaultSwitches[$m.Type] }
  if ($m.Custom) { $sw = ("$sw " + $m.Custom).Trim() }

  if ($m.Type -notin 'msi', 'wix', 'msix', 'appx', 'exe', 'burn', 'nullsoft', 'inno') { return "type '$($m.Type)' cannot be installed offline, run it by hand" }
  if ($m.Type -in 'exe', 'burn', 'nullsoft', 'inno' -and -not $sw) { return 'no silent setting known, run it by hand' }
  if ($DryRun) { return "would run [$($m.Type)] $($file.Name) $sw".Trim() }
  Unblock-File -LiteralPath $file.FullName -ErrorAction SilentlyContinue

  $p = $null
  switch ($m.Type) {
    { $_ -in 'msi', 'wix' } {
      $p = Start-Process msiexec.exe -ArgumentList "/i `"$($file.FullName)`" $sw" -Wait -PassThru
    }
    { $_ -in 'msix', 'appx' } {
      try { Add-AppxPackage -Path $file.FullName -ErrorAction Stop; return 'ok' }
      catch { return "error: $($_.Exception.Message)" }
    }
    { $_ -in 'exe', 'burn', 'nullsoft', 'inno' } {
      if (-not $sw) { return 'no silent setting known, run it by hand' }
      $p = Start-Process -FilePath $file.FullName -ArgumentList $sw -Wait -PassThru
    }
    default { return "type '$($m.Type)' cannot be installed offline, run it by hand" }
  }
  if ($p.ExitCode -in 0, 3010, 1641) { return 'ok' }
  return "exit code $($p.ExitCode)"
}

$apps = @(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name)
if (-not $apps.Count) { Write-Host 'The Installers folder is empty.' -ForegroundColor Yellow; Stop-Here 1 }

Write-Host ''
Write-Host "Apps on this USB stick ($($apps.Count)):" -ForegroundColor Cyan
for ($i = 0; $i -lt $apps.Count; $i++) { Write-Host ('{0,4}. {1}' -f ($i + 1), $apps[$i].Name) }
Write-Host ''

$answer = ''
if (-not $All) { $answer = Read-Host 'Press Enter to install all of them, or type numbers to pick some (for example 1,3,5)' }
if ([string]::IsNullOrWhiteSpace($answer)) { $pick = $apps }
else {
  $pick = @($answer -split '[,\s]+' | Where-Object { $_ -match '^\d+$' } |
    ForEach-Object { [int]$_ } | Where-Object { $_ -ge 1 -and $_ -le $apps.Count } |
    Select-Object -Unique | ForEach-Object { $apps[$_ - 1] })
  if (-not $pick.Count) { Write-Host 'No valid numbers, nothing to install.' -ForegroundColor Yellow; Stop-Here 1 }
}

$done = @{}
$results = @()
foreach ($app in $pick) {
  Write-Host ''
  Write-Host "== $($app.Name)" -ForegroundColor Cyan
  # Helper packages (for example VC++ runtimes) first, each only once.
  $depDir = Join-Path $app.FullName 'Dependencies'
  $deps = @()
  if (Test-Path -LiteralPath $depDir) { $deps = @(Get-ChildItem -LiteralPath $depDir -Filter *.yaml -File -Recurse) }
  foreach ($d in $deps) {
    if ($done.ContainsKey($d.Name)) { continue }
    $done[$d.Name] = $true
    $r = Install-One $d
    Write-Host "   needed first: $($d.BaseName) -> $r"
  }
  $mains = @(Get-ChildItem -LiteralPath $app.FullName -Filter *.yaml -File)
  if (-not $mains.Count) { $results += [pscustomobject]@{ App = $app.Name; Version = ''; Result = 'nothing downloaded for this app' }; continue }
  foreach ($y in $mains) {
    Write-Host "   installing $($y.BaseName)..."
    $r = Install-One $y
    Write-Host "   -> $r"
    $results += [pscustomobject]@{ App = $app.Name; Version = "$((Read-Manifest $y.FullName).Version)"; Result = $r }
  }
}

Write-Host ''
$results | Format-Table -AutoSize | Out-String | Write-Host
$bad = @($results | Where-Object { $_.Result -ne 'ok' -and $_.Result -notlike 'would run*' })
if ($bad.Count) { Write-Host "$($bad.Count) app(s) need a look (see the list above)." -ForegroundColor Yellow }
else { Write-Host 'All done.' -ForegroundColor Green }

# Customer report: a plain text receipt on the Desktop and on the stick.
if (-not $DryRun -and $results.Count) {
  $now = Get-Date
  $okCount = @($results | Where-Object { $_.Result -eq 'ok' }).Count
  $shopLines = @($Shop)
  $shopFile = Join-Path $PSScriptRoot 'shop.txt'
  if (Test-Path -LiteralPath $shopFile) { $t = @(Get-Content -LiteralPath $shopFile -ErrorAction SilentlyContinue | Where-Object { $_.Trim() }); if ($t.Count) { $shopLines = $t } }
  $lines = @("$($shopLines[0]) - App install report") + @($shopLines | Select-Object -Skip 1) + @(('=' * 60),
    "PC name : $env:COMPUTERNAME", ('Date    : ' + $now.ToString('yyyy-MM-dd HH:mm')), "Source  : offline USB stick", '', 'PC HEALTH') + @(Get-PcHealth) + @('',
    ('{0,-30} {1,-16} {2}' -f 'App', 'Version', 'Result'), ('-' * 60))
  foreach ($x in $results) {
    $res = if ($x.Result -eq 'ok') { 'Installed' } else { "Not installed: $($x.Result)" }
    $lines += ('{0,-30} {1,-16} {2}' -f $x.App, $x.Version, $res)
  }
  $lines += @('', "$okCount of $($results.Count) installed.")
  $name = "Install report $env:COMPUTERNAME $($now.ToString('yyyy-MM-dd HHmm')).txt"
  $saved = @()
  $desk = [Environment]::GetFolderPath('Desktop')
  if ($desk) { try { $f = Join-Path $desk $name; Set-Content -LiteralPath $f -Value $lines -Encoding UTF8 -ErrorAction Stop; $saved += $f } catch {} }
  try { $rd = Join-Path $PSScriptRoot 'Reports'; New-Item -ItemType Directory -Force -Path $rd -ErrorAction Stop | Out-Null; $f = Join-Path $rd $name; Set-Content -LiteralPath $f -Value $lines -Encoding UTF8 -ErrorAction Stop; $saved += $f } catch {}
  if ($saved.Count) { Write-Host ''; Write-Host 'Report saved:' -ForegroundColor Cyan; $saved | ForEach-Object { Write-Host "  $_" } }
  else { Write-Host 'Could not save the report.' -ForegroundColor Yellow }
  Add-JobLog $PSScriptRoot 'Install (USB)' (($results | ForEach-Object { $_.App }) -join ', ') "$okCount of $($results.Count) installed"
}
Stop-Here ([int]($bad.Count -gt 0))
