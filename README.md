# App Installer

A free page for setting up Windows and Mac computers. Choose Windows or Mac, pick the apps you want, copy one command, and paste it into PowerShell (Windows) or Terminal (Mac). It installs them all, one after the other.

**Open it:** https://sanlong-15.github.io/app-installer/

**Download the USB Kit (ZIP):** https://github.com/Sanlong-15/app-installer/releases/latest/download/App-Installer-USB-Kit.zip

- 973 apps (856 for Windows, 590 for Mac), each with its logo, all inside one HTML file.
- **Every app shown installs by itself**: through winget, the Microsoft Store or Chocolatey on Windows, and Homebrew, the Mac App Store or the maker's Apple-approved installer on Mac.
- Your picks are saved in your browser.
- **App packs**: one click picks a ready set (Basic PC, Office, Student, Gamer, Repair shop, Developer).
- **One command**: Windows uses winget (and Chocolatey for a few apps). Mac uses Homebrew, and the command sets Homebrew up first if the Mac has none.
- **Monthly app name check**: a GitHub Action checks every winget ID and Homebrew name on the 1st of each month and writes `app-check.json`; the page warns if any app was renamed.

## USB Kit (Windows)

Repair jobs are in the USB Kit, not on the page. Double-click `Start.cmd` on the stick for a menu:

- **Install apps** from a ready pack, with or without internet. `Make-Offline-USB.cmd` saves the installers onto the stick at your shop.
- **Update & tune-up**: restore point, app updates, junk apps, the PC brand's driver tool, and a report with the PC's health.
- **Backup & restore**: every user's files, OneDrive files saved on the PC, browser bookmarks, Wi-Fi passwords and product keys, before and after a reinstall.
- **Remove unwanted programs**: lists installed programs, marks trials and "PC cleaners", and removes the ones you pick.
- **PC health + speed test**: shows before and after.
- **Fresh Windows setup**: turns off ads and suggestions, tidies search and the taskbar, and adds the Khmer keyboard.

See [`usb-kit/How to use.txt`](usb-kit/How%20to%20use.txt).

Nothing is installed by the page itself; it only builds a command for you to run.
