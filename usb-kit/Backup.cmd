<# : App Installer - double-click this file to run it
@echo off
setlocal
set "AI_SELF=%~f0"
set "AI_DIR=%~dp0"
net session >nul 2>&1 || (echo Asking for administrator rights... & powershell -NoProfile -Command "Start-Process -FilePath $env:AI_SELF -Verb RunAs" & exit /b)
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:AI_SELF))) %*"
exit /b
#>
# Backup.cmd - App Installer
$Folders = @('Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites')
$DoBrowsers = $true
$DoKeys = $true
# Shared by Backup and Restore.
$ErrorActionPreference = 'Continue'
$here = if ($env:AI_DIR) { $env:AI_DIR.TrimEnd('\') } elseif ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
function Format-Size([double]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }
$skipNames = @('desktop.ini', 'thumbs.db')
function Get-FolderStats([string]$p) {
  $all = @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $skipNames -notcontains $_.Name.ToLower() })
  # Online-only OneDrive files (not saved on this PC) carry the Offline / RecallOnDataAccess marks.
  $f = @($all | Where-Object { ([int]$_.Attributes -band 0x401000) -eq 0 })
  [pscustomobject]@{ Files = $f.Count; Bytes = [double]($f | Measure-Object Length -Sum).Sum; Online = $all.Count - $f.Count }
}
# robocopy exit codes below 8 mean success (1 = files copied, 0 = nothing to copy).
function Copy-Tree([string]$src, [string]$dst, [switch]$KeepNewer, [switch]$OneDrive) {
  $a = @($src, $dst, '/E', '/R:1', '/W:1', '/MT:8', '/NFL', '/NDL', '/NP', '/NJH', '/NJS', '/XF', 'desktop.ini', 'thumbs.db')
  $a += $(if ($OneDrive) { '/XA:O' } else { '/XJ' })  # OneDrive: skip online-only files
  if ($KeepNewer) { $a += '/XO' }
  & robocopy @a | Out-Null
  return $LASTEXITCODE
}
function Stop-Here($code) { if ($env:AI_SELF) { Read-Host 'Press Enter to close' | Out-Null }; exit $code }
# Reads the product key stored in the registry (DigitalProductId). On PCs activated by a
# digital licence this can be a generic key, which is normal.
function ConvertFrom-ProductId([byte[]]$id) {
  if (-not $id -or $id.Length -lt 67) { return '' }
  $key = [byte[]]$id[52..66]
  $isWin8 = [int][Math]::Floor($key[14] / 6) -band 1
  $key[14] = ($key[14] -band 0xF7) -bor (($isWin8 -band 2) * 4)
  $chars = 'BCDFGHJKMPQRTVWXY2346789'
  $out = ''; $last = 0
  for ($i = 24; $i -ge 0; $i--) {
    $cur = 0
    for ($j = 14; $j -ge 0; $j--) {
      $cur = $cur * 256 + $key[$j]
      $key[$j] = [byte][Math]::Floor($cur / 24)
      $cur = $cur % 24
    }
    $out = $chars[$cur] + $out
    $last = $cur
  }
  if ($isWin8 -eq 1) { $s = $out.Substring(1); $out = $s.Substring(0, $last) + 'N' + $s.Substring($last) }
  return ($out.Substring(0, 5) + '-' + $out.Substring(5, 5) + '-' + $out.Substring(10, 5) + '-' + $out.Substring(15, 5) + '-' + $out.Substring(20, 5))
}
function Get-WindowsKeyFromRegistry {
  try { return ConvertFrom-ProductId (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).DigitalProductId } catch { return '' }
}
function Get-ShopHeader([string]$t) { @('QF Technology - ' + $t) }
# Backup - App Installer. Run Backup.cmd FROM YOUR USB STICK OR EXTERNAL DRIVE before reinstalling Windows.
# Copies each user's files (and optionally browser bookmarks, Wi-Fi passwords and product keys)
# into Backups\<PC name> <date> on that drive. Restore.cmd puts them back after the reinstall.
if ($env:SystemDrive -and $here -like "$($env:SystemDrive)*") {
  Write-Host "This file is on the PC's own drive ($here)." -ForegroundColor Yellow
  Write-Host 'Copy Backup.cmd to your USB stick or external drive and run it from there.' -ForegroundColor Yellow
  Stop-Here 1
}
$stamp = Get-Date -Format 'yyyy-MM-dd HHmm'
$root = Join-Path $here "Backups\$env:COMPUTERNAME $stamp"

# Which user accounts are on this PC
$profiles = @()
try { $profiles = @(Get-CimInstance Win32_UserProfile -ErrorAction Stop | Where-Object { -not $_.Special -and $_.LocalPath -and (Test-Path -LiteralPath $_.LocalPath) -and $_.LocalPath -notmatch '\\(defaultuser\d*|Default|Public)$' } | ForEach-Object { $_.LocalPath }) } catch {}
if (-not $profiles.Count) { $profiles = @(Get-ChildItem -LiteralPath "$env:SystemDrive\Users" -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(Public|Default|Default User|All Users|defaultuser\d*)$' } | ForEach-Object { $_.FullName }) }
if (-not $profiles.Count) { Write-Host 'No user accounts found.' -ForegroundColor Yellow; Stop-Here 1 }

Write-Host ''
Write-Host "Backup of $env:COMPUTERNAME - measuring folders (this can take a minute)..." -ForegroundColor Cyan
$plan = @(); $notes = @()
foreach ($p in $profiles) {
  $user = Split-Path $p -Leaf
  foreach ($f in $Folders) {
    $src = Join-Path $p $f
    if (Test-Path -LiteralPath $src) { $st = Get-FolderStats $src; if ($st.Files) { $plan += [pscustomobject]@{ User = $user; Folder = $f; Src = $src; Files = $st.Files; Bytes = $st.Bytes } } }
  }
  foreach ($od in @(Get-ChildItem -LiteralPath $p -Directory -Filter 'OneDrive*' -ErrorAction SilentlyContinue)) {
    $st = Get-FolderStats $od.FullName
    if ($st.Files) { $plan += [pscustomobject]@{ User = $user; Folder = $od.Name; Src = $od.FullName; Files = $st.Files; Bytes = $st.Bytes; OneDrive = $true } }
    if ($st.Online) { $notes += "${user}: $($st.Online) file(s) in $($od.Name) are only online, not on this PC, so they are not copied. Check them at onedrive.com before you reinstall Windows." }
  }
}
# What this backup does NOT copy, so nothing is forgotten before Windows is reinstalled
$other = @()
$stdUser = $Folders + @('Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'Downloads', 'Favorites', 'Contacts', 'Links', 'Saved Games', 'Searches', '3D Objects', 'AppData', 'MicrosoftEdgeBackups', 'IntelGraphicsProfiles')
$stdRoot = @('Windows', 'Windows.old', 'Program Files', 'Program Files (x86)', 'Program Files (Arm)', 'ProgramData', 'Users', 'PerfLogs', 'Recovery', 'MSOCache', 'OneDriveTemp', 'inetpub', 'Intel', 'AMD', 'NVIDIA', 'Drivers', 'Dell', 'HP', 'SWSetup', 'System.sav', 'eSupport')
function Test-HasFiles($i) { if ($i.PSIsContainer) { [bool](Get-ChildItem -LiteralPath $i.FullName -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1) } else { $true } }
foreach ($p in $profiles) {
  $other += @(Get-ChildItem -LiteralPath $p -ErrorAction SilentlyContinue | Where-Object { $stdUser -notcontains $_.Name -and $_.Name -notmatch '^(OneDrive|\.|ntuser)' } | Where-Object { Test-HasFiles $_ } | ForEach-Object { $_.FullName })
  $other += @(Get-ChildItem -LiteralPath (Join-Path $p 'AppData\Local\Microsoft\Outlook') -Filter *.pst -File -ErrorAction SilentlyContinue | ForEach-Object { "$($_.FullName) (Outlook emails)" })
  if (@('AppData\Local\Google\Chrome\User Data', 'AppData\Local\Microsoft\Edge\User Data', 'AppData\Roaming\Mozilla\Firefox\Profiles' | Where-Object { Test-Path -LiteralPath (Join-Path $p $_) }).Count) {
    $notes += "$(Split-Path $p -Leaf): passwords saved in the browser are not copied. Ask the customer to turn on sync or export them first."
  }
}
$other += @(Get-ChildItem -LiteralPath "$env:SystemDrive\" -ErrorAction SilentlyContinue | Where-Object { $stdRoot -notcontains $_.Name -and $_.Name -notmatch '^[$.]' } | Where-Object { Test-HasFiles $_ } | ForEach-Object { $_.FullName })
$total = [double]($plan | Measure-Object Bytes -Sum).Sum
Write-Host ''
Write-Host ('{0,-20} {1,-12} {2,10} {3,10}' -f 'User', 'Folder', 'Files', 'Size')
foreach ($x in $plan) { Write-Host ('{0,-20} {1,-12} {2,10} {3,10}' -f $x.User, $x.Folder, $x.Files, (Format-Size $x.Bytes)) }
Write-Host ("Total: {0}" -f (Format-Size $total)) -ForegroundColor Cyan
$notes | ForEach-Object { Write-Host "Note: $_" -ForegroundColor Yellow }
if ($other.Count) {
  Write-Host 'NOT in this backup. Look inside, and copy by hand what the customer needs:' -ForegroundColor Yellow
  $other | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
  if ($other.Count -gt 20) { Write-Host "  and $($other.Count - 20) more (all are in the backup report)" -ForegroundColor Yellow }
}
$free = $null; try { $free = ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($here))).AvailableFreeSpace } catch {}
if ($free -ne $null) {
  Write-Host ("Free space on the backup drive: {0}" -f (Format-Size $free))
  if ($free -lt $total * 1.02) { Write-Host 'Not enough free space on the backup drive. Free up space or use a bigger drive.' -ForegroundColor Yellow; Stop-Here 1 }
}
Write-Host ''
$ans = Read-Host "Press Enter to back up to $root (or type N to stop)"
if ($ans -match '^[nN]') { Write-Host 'Stopped. Nothing was copied.'; Stop-Here 0 }
New-Item -ItemType Directory -Force -Path $root | Out-Null

$rows = @()
foreach ($x in $plan) {
  Write-Host "Copying $($x.User)\$($x.Folder) ($(Format-Size $x.Bytes))..." -ForegroundColor Cyan
  $dst = Join-Path $root "$($x.User)\$($x.Folder)"
  $code = Copy-Tree $x.Src $dst -OneDrive:([bool]$x.OneDrive)
  $done = (Get-FolderStats $dst).Files
  $res = if ($code -lt 8 -and $done -ge $x.Files) { 'ok' } elseif ($code -lt 8) { "$($x.Files - $done) file(s) not copied (in use or locked)" } else { "copy errors (robocopy code $code)" }
  $rows += [pscustomobject]@{ User = $x.User; Folder = $x.Folder; Files = $x.Files; Copied = $done; Size = (Format-Size $x.Bytes); Result = $res }
}

# Browser bookmarks (Chrome, Edge: Bookmarks file per browser profile; Firefox: places.sqlite + favicons.sqlite)
$bm = @()
if ($DoBrowsers) {
  foreach ($p in $profiles) {
    $user = Split-Path $p -Leaf
    foreach ($b in @(@('Chrome', 'AppData\Local\Google\Chrome\User Data'), @('Edge', 'AppData\Local\Microsoft\Edge\User Data'))) {
      $ud = Join-Path $p $b[1]
      foreach ($bf in @(Get-ChildItem -LiteralPath $ud -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'Bookmarks') })) {
        $d = Join-Path $root "$user\_Browsers\$($b[0])\$($bf.Name)"
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        try { Copy-Item -LiteralPath (Join-Path $bf.FullName 'Bookmarks') -Destination $d -Force -ErrorAction Stop; $bm += "$user - $($b[0]) ($($bf.Name)) bookmarks" } catch { $bm += "$user - $($b[0]) ($($bf.Name)) bookmarks NOT copied" }
      }
    }
    foreach ($ff in @(Get-ChildItem -LiteralPath (Join-Path $p 'AppData\Roaming\Mozilla\Firefox\Profiles') -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'places.sqlite') })) {
      $d = Join-Path $root "$user\_Browsers\Firefox\$($ff.Name)"
      New-Item -ItemType Directory -Force -Path $d | Out-Null
      $okF = $true
      foreach ($n in 'places.sqlite', 'favicons.sqlite') { $s = Join-Path $ff.FullName $n; if (Test-Path -LiteralPath $s) { try { Copy-Item -LiteralPath $s -Destination $d -Force -ErrorAction Stop } catch { $okF = $false } } }
      $bm += "$user - Firefox ($($ff.Name)) bookmarks" + $(if ($okF) { '' } else { ' NOT copied (close Firefox and run again)' })
    }
  }
  if (-not $bm.Count) { $bm += 'No Chrome, Edge or Firefox bookmarks found' }
}

# Wi-Fi passwords and product keys
$keyLines = @()
if ($DoKeys) {
  $kd = Join-Path $root '_Keys and WiFi'
  New-Item -ItemType Directory -Force -Path (Join-Path $kd 'WiFi') | Out-Null
  $keyLines += 'WINDOWS'
  $oem = ''; try { $oem = "$((Get-CimInstance SoftwareLicensingService -ErrorAction Stop).OA3xOriginalProductKey)".Trim() } catch {}
  $keyLines += '  Key in the BIOS (OEM)   : ' + $(if ($oem) { $oem } else { 'none (normal for self-built PCs and older PCs)' })
  $reg = Get-WindowsKeyFromRegistry
  if ($reg) { $keyLines += "  Installed key (registry): $reg" }
  try {
    $lic = @(Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" -ErrorAction Stop)[0]
    if ($lic) { $keyLines += "  Edition / licence       : $($lic.Name) / $($lic.Description)"; $keyLines += "  Key ends with           : $($lic.PartialProductKey)"; $keyLines += '  Activated               : ' + $(if ($lic.LicenseStatus -eq 1) { 'Yes' } else { 'No' }) }
  } catch {}
  $keyLines += '  Most Windows 10/11 PCs have a digital licence and activate again by themselves after a reinstall of the same edition.'
  $keyLines += ''
  $keyLines += 'OFFICE'
  $off = @()
  try { $c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction Stop; if ($c2r.ProductReleaseIds) { $off += "  $($c2r.ProductReleaseIds) (version $($c2r.VersionToReport))" } } catch {}
  $off += @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match '^Microsoft (Office|365)' } | ForEach-Object { "  $($_.DisplayName)" } | Sort-Object -Unique)
  $keyLines += $(if ($off.Count) { $off } else { '  No Microsoft Office found' })
  $keyLines += '  Microsoft 365 and Office 2019/2021/2024 are tied to the customer''s Microsoft account: they sign in again, no key needed.'
  $keyLines += ''
  $keyLines += 'WI-FI NETWORKS'
  try { netsh wlan export profile key=clear folder="$(Join-Path $kd 'WiFi')" | Out-Null } catch {}
  $wifi = @(Get-ChildItem -LiteralPath (Join-Path $kd 'WiFi') -Filter *.xml -File -ErrorAction SilentlyContinue)
  foreach ($w in $wifi) {
    try { [xml]$x = Get-Content -LiteralPath $w.FullName -Raw; $nm = $x.WLANProfile.name; $pw = $x.WLANProfile.MSM.security.sharedKey.keyMaterial
      $keyLines += ('  {0,-32} password: {1}' -f $nm, $(if ($pw) { $pw } else { '(none / not saved)' })) } catch {}
  }
  if (-not $wifi.Count) { $keyLines += '  No saved Wi-Fi networks (or this PC has no Wi-Fi)' }
  $keyLines += ''
  $keyLines += 'KEEP THIS FILE PRIVATE: it contains Wi-Fi passwords. Delete the "_Keys and WiFi" folder when the job is done.'
  Set-Content -LiteralPath (Join-Path $kd 'Keys and WiFi.txt') -Value (@("Keys and Wi-Fi - $env:COMPUTERNAME - $stamp", ('=' * 60)) + $keyLines) -Encoding UTF8
}

# Report on the backup drive
$okCount = @($rows | Where-Object { $_.Result -eq 'ok' }).Count
$lines = @(Get-ShopHeader 'Backup report') + @(('=' * 76), "PC name : $env:COMPUTERNAME", "Date    : $stamp", "Saved to: $root", '',
  ('{0,-18} {1,-11} {2,8} {3,8} {4,10}  {5}' -f 'User', 'Folder', 'Files', 'Copied', 'Size', 'Result'), ('-' * 76))
$lines += @($rows | ForEach-Object { '{0,-18} {1,-11} {2,8} {3,8} {4,10}  {5}' -f $_.User, $_.Folder, $_.Files, $_.Copied, $_.Size, $_.Result })
$lines += @('', "Total: $(Format-Size $total). $okCount of $($rows.Count) folders copied completely.")
if ($bm.Count) { $lines += @('', 'BROWSER BOOKMARKS') + @($bm | ForEach-Object { "- $_" }) }
if ($DoKeys) { $lines += @('', 'KEYS AND WI-FI: saved in "_Keys and WiFi\Keys and WiFi.txt" (kept separate because it has passwords).') }
if ($other.Count) { $lines += @('', 'NOT IN THIS BACKUP (copy by hand what the customer needs)') + @($other | ForEach-Object { "- $_" }) }
if ($notes.Count) { $lines += @('', 'NOTES') + @($notes | ForEach-Object { "- $_" }) }
$bad = @($rows | Where-Object { $_.Result -ne 'ok' }).Count + @($bm | Where-Object { $_ -match 'NOT copied' }).Count
$verdict = if ($bad) { "BACKUP IS NOT COMPLETE: $bad item(s) were not copied fully. Do NOT reinstall Windows yet. Close open programs and run Backup again, or copy those files by hand." }
  elseif (-not $rows.Count) { 'NO FILES WERE FOUND TO COPY. Check the PC before you reinstall Windows.' } else { '' }
if ($verdict) { $lines += @('', $verdict) }
if (Test-Path -LiteralPath $root) { Set-Content -LiteralPath (Join-Path $root 'Backup report.txt') -Value $lines -Encoding UTF8 }
Write-Host ''
$lines | Select-Object -Skip 4 | Where-Object { -not $verdict -or $_ -ne $verdict } | ForEach-Object { Write-Host $_ }
Write-Host ''
if ($verdict) { Write-Host $verdict -ForegroundColor Red } else { Write-Host 'Backup finished. After reinstalling Windows, sign in as the customer and double-click Restore.cmd on this drive.' -ForegroundColor Green }
Stop-Here 0