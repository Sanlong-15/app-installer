# App Installer

A free page for setting up Windows and Mac computers. Tick the apps you want, choose Windows or Mac, and install them all at once with one winget or Homebrew command, a Ninite installer, or a downloadable script.

**Open it:** https://sanlong-15.github.io/app-installer/

**Download the USB Kit (ZIP):** https://github.com/Sanlong-15/app-installer/releases/latest/download/App-Installer-USB-Kit.zip

- 973 apps (856 for Windows, 590 for Mac), each with its logo, all inside one HTML file.
- **Every app shown installs by itself**: through winget, the Microsoft Store or Chocolatey on Windows, and Homebrew, the Mac App Store or the maker's Apple-approved installer on Mac.
- Ticks are saved in your browser.
- **App packs**: one click ticks a ready set (Basic PC, Office, Student, Gamer, Repair shop, Developer). Save your own packs, or copy a share link that opens with the same apps ticked.
- **Double-click installer** (Windows): download `Install-Apps.cmd`, double-click it on the customer's PC and click Yes.
- **Customer report**: after installing, the script saves a report (shop details, PC name, date, PC health, apps, versions, results) on the Desktop.
- **Update & tune-up** (Windows): `Tune-Up.cmd` creates a restore point, updates all apps, removes junk apps, lists trial software, tweaks settings and saves a tune-up report with the PC's health.
- **Driver helper**: the tune-up installs the PC brand's official driver tool (Dell, Lenovo, HP, MSI, or Intel's) and lists devices with driver problems.
- **Job log**: every job run from the USB stick adds a line to `jobs.csv` (date, PC, model, serial, what was done); open it in Excel or in the page's Job log.
- **Speed & disk test**: start-up time, disk and CPU speed and start-up programs, saved on the stick so the next test shows before and after.
- **Fresh Windows setup**: turns off ads and suggestions, tidies search and the taskbar, sets power, time zone and privacy, and adds the Khmer keyboard after a reinstall.
- **Customer receipt**: load the job's report files (or a job log line) and print a numbered receipt with your shop details.
- **Monthly app name check**: a GitHub Action checks every winget ID and Homebrew name on the 1st of each month and writes `app-check.json`; the page warns if any app was renamed.
- **USB toolkit** (Windows): one `Start.cmd` on your stick with a menu for every job: install a pack, offline install, tune-up, backup, restore, remove unwanted programs and a PC health report.
- **Remove unwanted programs**: lists installed programs, marks trials, toolbars and "PC cleaners", and removes the ones you pick.
- **Backup & restore** (Windows): `Backup.cmd` copies every user's files, browser bookmarks, Wi-Fi passwords and product keys onto your USB or external drive before a reinstall; `Restore.cmd` puts them back afterwards.
- **Shop details and QR card**: your shop name, phone and address on the page and on every report, plus a printable QR code card for the counter.
- **Offline USB** (Windows): save official installers onto a USB stick at your shop, then install them on a customer's PC with no internet. See [`usb-kit/How to use.txt`](usb-kit/How%20to%20use.txt).

Nothing is installed by the page itself; it only builds commands and scripts for you to run.
