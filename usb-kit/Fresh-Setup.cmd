<# : App Installer - double-click this file to run it
@echo off
setlocal
set "AI_SELF=%~f0"
set "AI_DIR=%~dp0"
net session >nul 2>&1 || (echo Asking for administrator rights... & powershell -NoProfile -Command "Start-Process -FilePath $env:AI_SELF -Verb RunAs" & exit /b)
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:AI_SELF))) %*"
exit /b
#>
# Fresh-Setup.cmd - App Installer
$Opt = @{ ads = $true; search = $true; taskbar = $true; left = $false; explorer = $true; power = $true; time = $true; khmer = $true; privacy = $true; edge = $true }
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
# Fresh Windows setup - App Installer. Run it right after installing Windows, signed in as the customer.
# Changes this user's settings (and a few PC settings when it has administrator rights).
$ErrorActionPreference = 'Continue'
$log = @()
function Set-Reg([string]$path, [string]$name, $value, [string]$type = 'DWord') {
  try {
    if (-not (Test-Path -LiteralPath $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }
    New-ItemProperty -LiteralPath $path -Name $name -Value $value -PropertyType $type -Force -ErrorAction Stop | Out-Null
    return $true
  } catch { return $false }
}
$isAdmin = $false
try { $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch {}
$build = 0; try { $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).CurrentBuildNumber } catch {}
$win11 = $build -ge 22000
$cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
Write-Host "Fresh Windows setup for $env:USERNAME on $env:COMPUTERNAME..." -ForegroundColor Cyan

if ($Opt.ads) {
  $ok = $true
  foreach ($n in 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled', 'SubscribedContent-310093Enabled', 'SystemPaneSuggestionsEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled', 'PreInstalledAppsEnabled', 'OemPreInstalledAppsEnabled', 'RotatingLockScreenOverlayEnabled') { $ok = (Set-Reg $cdm $n 0) -and $ok }
  $ok = (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0) -and $ok
  $ok = (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0) -and $ok
  $ok = (Set-Reg $adv 'Start_IrisRecommendations' 0) -and $ok
  $log += $(if ($ok) { 'Ads, tips and suggested apps turned off (Start, lock screen, "finish setting up" screens)' } else { 'Ads and suggestions: some settings could not be changed' })
}
if ($Opt.search) {
  $ok = Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 1
  $ok = (Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1) -and $ok
  $ok = (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0) -and $ok
  $log += $(if ($ok) { 'Search: small search icon on the taskbar, no Bing web results in Start' } else { 'Search settings could not all be changed' })
}
if ($Opt.taskbar) {
  $done = @(); $hand = ''
  if (Set-Reg $adv 'ShowTaskViewButton' 0) { $done += 'Task view' }
  if ($win11) {
    if (Set-Reg $adv 'TaskbarMn' 0) { $done += 'Chat' }
    if (Set-Reg $adv 'TaskbarDa' 0) { $done += 'Widgets' } else { $hand = ' Widgets: turn off by hand in Settings > Personalisation > Taskbar (Windows blocks this change).' }
  } else {
    if (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Feeds' 'ShellFeedsTaskbarViewMode' 2) { $done += 'News and interests' }
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\People' 'PeopleBand' 0 | Out-Null
  }
  if ($Opt.left -and $win11) { if (Set-Reg $adv 'TaskbarAl' 0) { $done += 'Start button moved to the left' } }
  $log += "Taskbar tidied: $($done -join ', ') hidden.$hand"
}
if ($Opt.explorer) {
  $ok = Set-Reg $adv 'HideFileExt' 0
  $ok = (Set-Reg $adv 'LaunchTo' 1) -and $ok
  $ok = (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel' '{20D04FE0-3AEA-1069-A2D8-08002B30309D}' 0) -and $ok
  $log += $(if ($ok) { 'File Explorer: shows file extensions, opens on "This PC", This PC icon on the desktop' } else { 'File Explorer settings could not all be changed' })
}
if ($Opt.power) {
  $laptop = $false; try { $laptop = [bool](Get-CimInstance Win32_Battery -ErrorAction Stop) } catch {}
  & powercfg /change monitor-timeout-ac 15 2>$null | Out-Null
  & powercfg /change standby-timeout-ac $(if ($laptop) { 30 } else { 0 }) 2>$null | Out-Null
  & powercfg /change monitor-timeout-dc 5 2>$null | Out-Null
  & powercfg /change standby-timeout-dc 15 2>$null | Out-Null
  $log += $(if ($laptop) { 'Power: plugged in, screen off 15 min and sleep 30 min; on battery 5 / 15 min' } else { 'Power: screen off after 15 min, the PC never sleeps' })
}
if ($Opt.time) {
  if ($isAdmin) {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\tzautoupdate' 'Start' 3 | Out-Null
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'Type' 'NTP' 'String' | Out-Null
    try { Start-Service w32time -ErrorAction Stop; & w32tm /resync /force 2>$null | Out-Null } catch {}
    $tz = ''; try { $tz = (Get-TimeZone).DisplayName } catch {}
    $log += "Time: set time zone automatically and synced the clock (now: $tz)"
  } else { $log += 'Time zone: skipped (needs administrator rights)' }
}
if ($Opt.khmer) {
  # Adds the Khmer (NIDA) keyboard after the keyboards that are already there. The display language stays the same.
  try {
    $nida = '0453:00010453'
    $ll = Get-WinUserLanguageList -ErrorAction Stop
    $km = @($ll | Where-Object { $_.LanguageTag -match '^km(-|$)' })[0]
    if ($km -and $km.InputMethodTips -contains $nida) { $log += 'Khmer keyboard: already on (Windows key + Space switches)' }
    else {
      if (-not $km) { $ll.Add('km-KH'); $km = $ll[$ll.Count - 1]; $km.InputMethodTips.Clear() }
      $km.InputMethodTips.Add($nida)
      Set-WinUserLanguageList -LanguageList $ll -Force -ErrorAction Stop
      $now2 = @(Get-WinUserLanguageList -ErrorAction Stop | ForEach-Object { $_ } | Where-Object { $_.InputMethodTips -contains $nida })
      $log += $(if ($now2.Count) { 'Khmer keyboard (NIDA) added. Windows key + Space switches between keyboards' } else { 'Khmer keyboard could not be added: add it by hand in Settings > Time & language > Language' })
    }
  } catch { $log += 'Khmer keyboard could not be added: add it by hand in Settings > Time & language > Language' }
}
if ($Opt.privacy) {
  $ok = Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0
  $ok = (Set-Reg 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1) -and $ok
  $ok = (Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Start_TrackProgs' 0) -and $ok
  $log += $(if ($ok) { 'Privacy: no tailored ads from diagnostic data, websites cannot read the language list' } else { 'Privacy settings could not all be changed' })
}
if ($Opt.edge) {
  if ($isAdmin) {
    $e = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    $ok = Set-Reg $e 'HideFirstRunExperience' 1
    $ok = (Set-Reg $e 'ShowRecommendationsEnabled' 0) -and $ok
    $ok = (Set-Reg $e 'PromotionalTabsEnabled' 0) -and $ok
    $log += $(if ($ok) { 'Edge: no first-run pages or pop-up promotions' } else { 'Edge settings could not all be changed' })
  } else { $log += 'Edge: skipped (needs administrator rights)' }
}
# Restart Explorer so taskbar and Explorer changes show now
try { Get-Process explorer -ErrorAction Stop | Stop-Process -Force -ErrorAction Stop; Start-Sleep -Seconds 2; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe } } catch {}

$now = Get-Date
$lines = @(Get-ShopHeader 'Fresh Windows setup') + @(('=' * 60), "PC name : $env:COMPUTERNAME", "User    : $env:USERNAME", ('Date    : ' + $now.ToString('yyyy-MM-dd HH:mm')), '', 'DONE') + @($log | ForEach-Object { "- $_" })
$lines += @('', 'Some changes show fully after signing out and in again.')
Write-Host ''; $log | ForEach-Object { Write-Host "  $_" }
$f = Join-Path ([Environment]::GetFolderPath('Desktop')) "Setup report $env:COMPUTERNAME $($now.ToString('yyyy-MM-dd HHmm')).txt"
try { Set-Content -LiteralPath $f -Value $lines -Encoding UTF8 -ErrorAction Stop; Write-Host ''; Write-Host "Report saved on the Desktop: $(Split-Path $f -Leaf)" -ForegroundColor Cyan } catch {}
Add-JobLog $env:AI_DIR 'Fresh Windows setup' ($log -join '; ') 'done'
Write-Host ''
Write-Host 'Fresh setup finished. Sign out and in again to see every change.' -ForegroundColor Green
if ($env:AI_SELF) { Read-Host 'Press Enter to close' | Out-Null }