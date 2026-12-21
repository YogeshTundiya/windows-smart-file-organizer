# SmartSort-PS

A fast, safety-first **Windows PowerShell file and folder organizer** inspired by File Juggler. It scans your `Downloads` (or any chosen folder), classifies files and subfolders using smart filename rules and bounded content inspection, protects paths that active apps rely on, and moves everything cleanly with one-command undo.

## Why SmartSort-PS?

Most basic organizer scripts move files blindly by extension and break shortcuts, virtual machines, Python virtual environments, or open projects. SmartSort-PS checks first:

- **Interactive Step-by-Step Menu:** Run `.\SmartSort.ps1` with no arguments for a clean workflow (`[1] Preview -> [2] Sort -> [7] Undo`).
- **Path & App Safety Guard:** Automatically skips files and folders referenced by:
  - Desktop, Start Menu, Taskbar, and Startup `.lnk` shortcuts
  - Registered **VMware** (`inventory.vmls`) and **VirtualBox** (`VirtualBox.xml`) VMs and their attached ISOs/virtual disks
  - Folders containing VM configs/locks (`.vmx`, `.vbox`, `.vmem`, `.vmsn`, `.lck`)
  - Python virtual environments (`pyvenv.cfg`, `.venv`, `venv`) where hardcoded paths break if moved
  - Running processes (`ExecutablePath` and `CommandLine` references) and locked/open files
  - Active browser downloads (`.crdownload`, `.part`, `.tmp`, `.opdownload`)
- **Smart Folder Classification:** Keeps extracted code projects, portable apps, saved webpages (`Page.html` + `Page_files`), creative asset packs (brushes, LUTs, presets), macOS installers, and photo/video collections intact instead of pulling them apart.
- **Fast Same-Drive Moves:** Uses .NET `[System.IO.File]::Move` and `[System.IO.Directory]::Move` for near-instant metadata renames on the same drive, falling back to `Move-Item -LiteralPath` across drives.
- **Safe Duplicates & Clean Undo:** Auto-renames collisions to `name (1).ext` without overwriting, logs every move to `_SortLogs/move_log_*.csv`, and restores everything with `-UndoLast` (removing empty category folders created during sorting).
- **Custom Ignore List:** Add exact names or wildcards in `.smartsort-ignore.txt` (or via menu option `[6]`).
- **Zero Dependencies:** Pure PowerShell + .NET. Works on **Windows PowerShell 5.1** and **PowerShell 7+**.

## Quick Start

1. Download or clone this repository:
   ```powershell
   git clone [https://github.com/YOUR_USERNAME/SmartSort-PS.git](https://github.com/YOUR_USERNAME/SmartSort-PS.git)
   cd SmartSort-PS
