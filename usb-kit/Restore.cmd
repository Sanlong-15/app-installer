<# : App Installer - double-click this file to run it
@echo off
setlocal
set "AI_SELF=%~f0"
set "AI_DIR=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:AI_SELF))) %*"
exit /b
#>
# Restore.cmd - App Installer
# Shared by Backup and Restore.
$ErrorActionPreference = 'Continue'
$here = if ($env:AI_DIR) { $env:AI_DIR.TrimEnd('\') } elseif ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
function Format-Size([double]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }
$skipNames = @('desktop.ini', 'thumbs.db')
function Get-FolderStats([string]$p) {
  $f = @(Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $skipNames -notcontains $_.Name.ToLower() })
  [pscustomobject]@{ Files = $f.Count; Bytes = [double]($f | Measure-Object Length -Sum).Sum }
}
# robocopy exit codes below 8 mean success (1 = files copied, 0 = nothing to copy).
function Copy-Tree([string]$src, [string]$dst, [switch]$KeepNewer) {
  $a = @($src, $dst, '/E', '/R:1', '/W:1', '/XJ', '/MT:8', '/NFL', '/NDL', '/NP', '/NJH', '/NJS', '/XF', 'desktop.ini', 'thumbs.db')
  if ($KeepNewer) { $a += '/XO' }
  & robocopy @a | Out-Null
  return $LASTEXITCODE
}
function Stop-Here($code) { if ($env:AI_SELF) { Read-Host 'Press Enter to close' | Out-Null }; exit $code }
function Get-ShopHeader([string]$t) { @('QF Fix Computer - ' + $t) }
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
# Restore - App Installer. After reinstalling Windows: sign in AS THE CUSTOMER, then double-click
# Restore.cmd on the USB stick or external drive that has the Backups folder.
# Puts the files back into this user's folders (newer files already on the PC are kept),
# restores browser bookmarks and adds the saved Wi-Fi networks.
function Get-KnownFolder([string]$name) {
  switch ($name) {
    'Desktop'   { [Environment]::GetFolderPath('Desktop') }
    'Documents' { [Environment]::GetFolderPath('MyDocuments') }
    'Pictures'  { [Environment]::GetFolderPath('MyPictures') }
    'Videos'    { [Environment]::GetFolderPath('MyVideos') }
    'Music'     { [Environment]::GetFolderPath('MyMusic') }
    'Favorites' { [Environment]::GetFolderPath('Favorites') }
    'Downloads' { Join-Path $env:USERPROFILE 'Downloads' }
    default     { Join-Path $env:USERPROFILE $name }
  }
}
$bk = Join-Path $here 'Backups'
$sets = @(Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
if (-not $sets.Count) { Write-Host "No Backups folder next to this file ($here). Run Backup.cmd first." -ForegroundColor Yellow; Stop-Here 1 }
Write-Host ''
Write-Host 'Backups on this drive (newest first):' -ForegroundColor Cyan
for ($i = 0; $i -lt $sets.Count; $i++) { Write-Host ('{0,4}. {1}' -f ($i + 1), $sets[$i].Name) }
$a = Read-Host 'Press Enter for the newest one, or type its number'
$set = if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $sets.Count) { $sets[[int]$a - 1] } else { $sets[0] }
$users = @(Get-ChildItem -LiteralPath $set.FullName -Directory | Where-Object { $_.Name -notlike '_*' })
if (-not $users.Count) { Write-Host 'That backup has no user folders.' -ForegroundColor Yellow; Stop-Here 1 }
$from = $users[0]
if ($users.Count -gt 1) {
  Write-Host ''
  Write-Host 'This backup has more than one user:' -ForegroundColor Cyan
  for ($i = 0; $i -lt $users.Count; $i++) { Write-Host ('{0,4}. {1}' -f ($i + 1), $users[$i].Name) }
  $match = @($users | Where-Object { $_.Name -eq $env:USERNAME })
  $def = if ($match.Count) { $match[0] } else { $users[0] }
  $a = Read-Host "Which one goes into this account ($env:USERNAME)? Press Enter for $($def.Name), or type its number"
  $from = if ($a -match '^\d+$' -and [int]$a -ge 1 -and [int]$a -le $users.Count) { $users[[int]$a - 1] } else { $def }
}
Write-Host ''
Write-Host "Restoring $($set.Name)\$($from.Name) into this account ($env:USERNAME)." -ForegroundColor Cyan

$rows = @()
foreach ($f in @(Get-ChildItem -LiteralPath $from.FullName -Directory | Where-Object { $_.Name -notlike '_*' })) {
  $dst = Get-KnownFolder $f.Name
  Write-Host "Copying $($f.Name) -> $dst ..." -ForegroundColor Cyan
  $want = (Get-FolderStats $f.FullName).Files
  $code = Copy-Tree $f.FullName $dst -KeepNewer
  $rows += [pscustomobject]@{ Folder = $f.Name; Files = $want; To = $dst; Result = $(if ($code -lt 8) { 'ok' } else { "copy errors (robocopy code $code)" }) }
}

$bm = @()
$bdir = Join-Path $from.FullName '_Browsers'
if (Test-Path -LiteralPath $bdir) {
  Read-Host 'Close Chrome, Edge and Firefox if they are open, then press Enter to restore bookmarks' | Out-Null
  foreach ($b in @(@('Chrome', (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data')), @('Edge', (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data')))) {
    foreach ($pf in @(Get-ChildItem -LiteralPath (Join-Path $bdir $b[0]) -Directory -ErrorAction SilentlyContinue)) {
      $src = Join-Path $pf.FullName 'Bookmarks'
      if (-not (Test-Path -LiteralPath $src)) { continue }
      $d = Join-Path $b[1] $pf.Name
      if (-not (Test-Path -LiteralPath $d)) {
        $why = if (-not (Test-Path -LiteralPath $b[1])) { "$($b[0]) is not installed or not opened yet. Install it, open it once" } elseif ($pf.Name -eq 'Default') { "$($b[0]) has not been opened yet. Open it once" } else { "$($b[0]) has no '$($pf.Name)' profile yet. Add a second profile in $($b[0])" }
        $fd = Join-Path ([Environment]::GetFolderPath('Desktop')) "Restored bookmarks\$($b[0]) $($pf.Name)"
        New-Item -ItemType Directory -Force -Path $fd | Out-Null; Copy-Item -LiteralPath $src -Destination $fd -Force
        $bm += "$($b[0]) ($($pf.Name)): $why, then run Restore.cmd again. (File saved in Desktop\Restored bookmarks.)"
        continue
      }
      $t = Join-Path $d 'Bookmarks'
      if (Test-Path -LiteralPath $t) { Copy-Item -LiteralPath $t -Destination "$t.before-restore" -Force -ErrorAction SilentlyContinue }
      try { Copy-Item -LiteralPath $src -Destination $t -Force -ErrorAction Stop; $bm += "$($b[0]) ($($pf.Name)): restored" } catch { $bm += "$($b[0]) ($($pf.Name)): NOT restored - close $($b[0]) and run again" }
    }
  }
  $ffBk = @(Get-ChildItem -LiteralPath (Join-Path $bdir 'Firefox') -Directory -ErrorAction SilentlyContinue)
  if ($ffBk.Count) {
    $ffNew = @(Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'Mozilla\Firefox\Profiles') -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.Name -notlike '*default-release*' })
    if ($ffNew.Count) {
      foreach ($n in 'places.sqlite', 'favicons.sqlite') {
        $s = Join-Path $ffBk[0].FullName $n; $t = Join-Path $ffNew[0].FullName $n
        if (Test-Path -LiteralPath $s) {
          if (Test-Path -LiteralPath $t) { Copy-Item -LiteralPath $t -Destination "$t.before-restore" -Force -ErrorAction SilentlyContinue }
          Copy-Item -LiteralPath $s -Destination $t -Force -ErrorAction SilentlyContinue
        }
      }
      $bm += "Firefox: bookmarks restored into profile $($ffNew[0].Name)"
    } else {
      $d = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Restored bookmarks\Firefox'
      New-Item -ItemType Directory -Force -Path $d | Out-Null; Copy-Item -Path (Join-Path $ffBk[0].FullName '*') -Destination $d -Force
      $bm += 'Firefox: not installed yet - files saved in Desktop\Restored bookmarks. Install Firefox, open it once, then run Restore.cmd again.'
    }
  }
}

$wf = @()
$wdir = Join-Path $set.FullName '_Keys and WiFi\WiFi'
foreach ($x in @(Get-ChildItem -LiteralPath $wdir -Filter *.xml -File -ErrorAction SilentlyContinue)) {
  netsh wlan add profile filename="$($x.FullName)" user=current | Out-Null
  $wf += "$($x.BaseName -replace '^(Wi-Fi|WLAN)[^-]*-', ''): " + $(if ($LASTEXITCODE -eq 0) { 'added' } else { 'not added' })
}

$now = Get-Date
$lines = @(Get-ShopHeader 'Restore report') + @(('=' * 76), "PC name : $env:COMPUTERNAME", "Account : $env:USERNAME", ('Date    : ' + $now.ToString('yyyy-MM-dd HH:mm')), "From    : $($set.Name)\$($from.Name)", '',
  ('{0,-12} {1,8}  {2,-12} {3}' -f 'Folder', 'Files', 'Result', 'Put back in'), ('-' * 76))
$lines += @($rows | ForEach-Object { '{0,-12} {1,8}  {2,-12} {3}' -f $_.Folder, $_.Files, $_.Result, $_.To })
if ($bm.Count) { $lines += @('', 'BROWSER BOOKMARKS') + @($bm | ForEach-Object { "- $_" }) }
if ($wf.Count) { $lines += @('', 'WI-FI NETWORKS') + @($wf | ForEach-Object { "- $_" }) }
$keysTxt = Join-Path $set.FullName '_Keys and WiFi\Keys and WiFi.txt'
if (Test-Path -LiteralPath $keysTxt) { $lines += @('', "Product keys: see $keysTxt") }
$report = Join-Path ([Environment]::GetFolderPath('Desktop')) "Restore report $env:COMPUTERNAME $($now.ToString('yyyy-MM-dd HHmm')).txt"
try { Set-Content -LiteralPath $report -Value $lines -Encoding UTF8 -ErrorAction Stop; Write-Host ''; Write-Host "Report saved on the Desktop: $(Split-Path $report -Leaf)" -ForegroundColor Cyan } catch {}
$lines | Select-Object -Skip 5 | ForEach-Object { Write-Host $_ }
$okCount = @($rows | Where-Object { $_.Result -eq 'ok' }).Count
Add-JobLog $here 'Restore' "$($set.Name)\$($from.Name) -> $env:USERNAME" "$okCount of $($rows.Count) folders ok"
Write-Host ''
Write-Host 'Restore finished.' -ForegroundColor Green
Stop-Here 0