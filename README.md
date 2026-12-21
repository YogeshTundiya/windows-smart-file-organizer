# SmartSort-PS (`windows-smart-file-organizer`)

![Version](https://img.shields.io/badge/version-2.1.0-0078D4)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B%20%7C%207%2B-5391FE)
![Platform](https://img.shields.io/badge/platform-Windows-0078D6)
![License](https://img.shields.io/badge/license-MIT-green)

A fast, safety-first **Windows PowerShell file and folder organizer** inspired by File Juggler. SmartSort-PS lets you choose **Downloads, Documents, Pictures, Music, Videos, a connected USB pendrive, or any non-`C:` drive**, scans before touching anything, protects paths that active apps and virtual machines rely on, and organizes safe items quickly with one-command undo. Run it directly via a single `irm ... | iex` command or download `SmartSort.ps1` locally.

## Table of Contents

- [Why SmartSort-PS?](#why-smartsort-ps)
- [What's New in v2.1.0](#whats-new-in-v210)
- [Key Features](#key-features)
- [Requirements](#requirements)
- [Quick Start](#quick-start)
- [Menu and Location Picker Preview](#menu-and-location-picker-preview)
- [How Active Path and App Protection Works](#how-active-path-and-app-protection-works)
- [Smart Folder Classification](#smart-folder-classification)
- [CLI Parameters](#cli-parameters)
- [Common Commands](#common-commands)
- [Custom Ignore List (`.smartsort-ignore.txt`)](#custom-ignore-list-smartsort-ignoretxt)
- [Categories Created Automatically](#categories-created-automatically)
- [Automation with Windows Task Scheduler](#automation-with-windows-task-scheduler)
- [Troubleshooting](#troubleshooting)
- [Safety Notes](#safety-notes)
- [Contributing](#contributing)
- [License](#license)

## Why SmartSort-PS?

Basic organizer scripts usually move files blindly by extension, which can break desktop shortcuts, registered virtual machines, Python virtual environments, saved browser webpages, extracted projects, and active downloads. SmartSort-PS checks first, displays the exact plan and protected items, and moves only what is safe—without extra software, background services, or administrator rights for typical use.

## What's New in v2.1.0

- **Location & Drive Selector (`[1]`):** Switch easily between **Downloads, Documents, Pictures, Music, Videos**, connected **USB pendrives**, and **any ready non-`C:` drive** (local, external, or network—excluding optical `CDRom` drives). Shows volume labels, drive types, and free/total GB, and lets you sort either the drive root or a specific subfolder.
- **New `-Target` Parameter:** Jump straight to `Downloads`, `Documents`, `Pictures`, `Music`, `Videos`, or `USB` from the command line (when passed alone, the interactive menu opens pre-selected to that target).
- **Direct GitHub Execution (`irm ... | iex`):** Detects remote runs cleanly, avoids calling `exit` (so your PowerShell window stays open), restores your caller `$ErrorActionPreference` in a `finally` block, and adjusts undo hints accordingly.
- **USB & Drive-Root Safety:** Normalizes bare drive inputs (`D:` / `E:` -> `D:\` / `E:\`) and skips `autorun.inf` plus Windows `chkdsk` recovery folders (`FOUND.000`, `FOUND.001`, etc.).

## Key Features

- **Step-by-Step Interactive Menu:** Guided workflow (`[1] Choose Location -> [2] Preview -> [3] Smart Sort -> [8] Undo`).
- **One-Line Remote Run or Local Use:** Works directly from GitHub with `irm ... | iex` or as a standalone `.ps1` script.
- **Multi-Location & Drive Support:** Resolves real Windows library paths (including redirected/OneDrive folders) and detects connected pendrives and non-`C:` drives automatically.
- **Active Path & App Safety Guard:** Checks Windows shortcuts, VMware and VirtualBox configs, Python virtual environments, running processes, file locks, and active browser downloads before moving anything.
- **Smart Folder Sorting:** Keeps extracted code projects, portable apps, saved webpages, VM/disk images, creative asset packs (brushes, LUTs, presets), macOS installers, and photo/video collections intact instead of pulling them apart.
- **Fast Same-Drive Moves:** Uses .NET `[System.IO.File]::Move` and `[System.IO.Directory]::Move` for fast metadata renames on the same drive, falling back to `Move-Item -LiteralPath` across different drives.
- **Collision-Safe Naming:** Duplicate filenames and folder names are automatically renamed to `name (1).ext` (or `folder (1)`) instead of overwriting.
- **One-Command Undo & Cleanup:** Logs every move to `_SortLogs\move_log_YYYYMMDD_HHMMSS.csv`. Running `-UndoLast` (or menu option `[8]`) restores items in reverse order and deletes empty category folders left behind.
- **Custom Ignore Rules:** Exclude specific files, folders, or wildcards via `.smartsort-ignore.txt` or the built-in Ignore List Manager (`[7]`).
- **Zero Dependencies:** Pure PowerShell and .NET with ASCII-safe console styling for Windows PowerShell 5.1 and PowerShell 7+.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell **5.1+** or PowerShell **7+**
- No external modules, packages, or API keys required

## Quick Start

### Option 1: One-Line Run (No Download Required)

Run the interactive menu directly in Windows PowerShell 5.1+ or PowerShell 7+:

```powershell
irm [https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1](https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1) | iex
```

Run directly with CLI parameters (for example, previewing a connected pendrive):

```powershell
& ([scriptblock]::Create((irm [https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1](https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1)))) -Target USB -Preview
```

> **Tip:** To review the code before executing it, open the raw URL in your browser or clone it locally using Option 2.

### Option 2: Download / Clone Locally

1. Clone this repository (or download `SmartSort.ps1` directly):
   ```powershell
   git clone [https://github.com/YogeshTundiya/windows-smart-file-organizer.git](https://github.com/YogeshTundiya/windows-smart-file-organizer.git)
   cd windows-smart-file-organizer
   ```
2. If Windows blocks local script execution in your current terminal, allow scripts for this session only:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ```
3. Launch the interactive menu:
   ```powershell
   .\SmartSort.ps1
   ```
4. Follow the on-screen workflow:
   - Press **`1`** to pick **Downloads, Documents, Pictures, Music, Videos**, a **USB pendrive**, a **non-`C:` drive**, or a custom path.
   - Press **`2`** to run a safe dry-run preview (nothing is created or moved).
   - Press **`6`** to inspect protected, locked, ignored, or kept-in-place items.
   - Press **`3`** to sort in place, or **`4`** to sort into another folder.
   - Press **`8`** anytime to undo the last run.

> **Tip:** You can also copy `SmartSort.ps1` into any folder you want to organize and run it there; the script automatically skips itself.

## Menu and Location Picker Preview

### Main Menu

```text
==================================================================
    SMARTSORT-PS  v2.1.0  |  Smart Windows File Organizer
==================================================================
  Active Target : C:\Users\<you>\Downloads
  Destination   : C:\Users\<you>\Downloads (Sort in place)
  Safety Guards : Shortcuts + VMware/VBox + Python venv + Locks
  Other Drives  : 1 detected   |   Undo Logs: 0   |   Ignore Rules: 0
------------------------------------------------------------------

  STEP-BY-STEP WORKFLOW:
    [1] Choose Location to Sort   (Downloads, Docs, Media, USB/Drives)
    [2] Preview Sort Plan         (Dry-run scan, moves nothing)
    [3] Smart Sort Now            (Sort files & safe folders in place)
    [4] Smart Sort to Folder      (Send sorted files to custom folder)

  MORE OPTIONS:
    [5] Sort Files Only           (Leave all folders untouched)
    [6] Inspect Protected Items   (See why apps/VMs/files stay put)
    [7] Manage Ignore List        (.smartsort-ignore.txt)
    [8] Undo Last Sort            (Restore items & clean empty dirs)
    [9] Undo from Log File        (Paste CSV path)
    [0] Exit

==================================================================
```

### Location & Drive Selector (`[1]`)

```text
==================================================================
  CHOOSE WHICH LOCATION OR DRIVE TO SORT
==================================================================
  Current : C:\Users\<you>\Downloads

  WINDOWS USER FOLDERS:
    [1] Downloads  -> C:\Users\<you>\Downloads
    [2] Documents  -> C:\Users\<you>\Documents
    [3] Pictures   -> C:\Users\<you>\Pictures
    [4] Music      -> C:\Users\<you>\Music
    [5] Videos     -> C:\Users\<you>\Videos

  PENDRIVES & OTHER DRIVES (NON-C:):
    [6] E:\        -> USB_DRIVE (Pendrive / Removable, 24.5/32 GB free)

  OTHER:
    [C] Enter Custom Folder Path
    [B] Back to Main Menu
------------------------------------------------------------------
```

When you select a drive, SmartSort-PS prompts you to choose between sorting the **entire drive root** (for example, `E:\`) or picking a **specific subfolder** inside it.

## How Active Path and App Protection Works

Before planning any move, SmartSort-PS checks the following references and keeps matching items in place unless you explicitly pass `-MoveProtected` (locked files and active downloads are still skipped):

| Protection Layer | What Is Checked | Why It Matters |
| :--- | :--- | :--- |
| **Windows Shortcuts (`.lnk`)** | Desktop, Public Desktop, Start Menu, Common Start Menu, Startup, and pinned Taskbar folders | Avoids breaking shortcuts that launch portable apps or tools inside the target folder. |
| **VMware Library & ISOs** | `%APPDATA%\VMware\inventory.vmls` and `fileName = "..."` entries inside registered `.vmx` files | Avoids breaking registered VMs or disconnecting mounted ISOs and virtual disks. |
| **VirtualBox VMs & ISOs** | `%USERPROFILE%\.VirtualBox\VirtualBox.xml` and media `location` attributes inside `.vbox` configs | Avoids missing-VM or missing-ISO errors in VirtualBox. |
| **VM Folders & Locks** | Folders containing `.vmx`, `.vbox`, `.vmem`, `.vmsn`, `.vmsd`, or `.lck` files/directories | Protects unregistered or suspended VMs from path breakage. |
| **Python Virtual Environments** | Folders containing `pyvenv.cfg` or `.venv` / `venv` / `env` with Python binaries | Windows virtual environments typically hardcode absolute paths that break if moved. |
| **Running Processes** | `Win32_Process` `ExecutablePath` and `CommandLine` references | Avoids pulling files or folders out from under active apps, servers, or scripts. |
| **Open / Locked Files** | Exclusive-share read probe (skipping cloud-only OneDrive placeholders) | Skips files currently open in editors, viewers, or extractors without triggering cloud downloads. |
| **Active Downloads** | `.crdownload`, `.part`, `.tmp`, `.opdownload`, `.download`, `.partial` | Leaves in-progress browser downloads undisturbed. |
| **System, USB & Output Folders** | Hidden/system/reparse items, `_SortLogs`, `.smartsort-ignore.txt`, `desktop.ini`, `thumbs.db`, `.ds_store`, `autorun.inf`, `FOUND.000`/`FOUND.###`, and existing category roots | Avoids recursive sorting, symlink traversal, and damage to OS or drive-recovery folders. |

## Smart Folder Classification

Rather than pulling files out of subfolders, SmartSort-PS runs a fast, bounded breadth-first scan (default: up to `200` files and `3` levels deep, skipping heavy folders like `.git`, `node_modules`, `vendor`, `dist`, `build`, `target`, and virtual environments):

- **Saved Webpages (`Documents\Saved Webpages`):** Pairs `Page.html` / `Page.htm` together with its sibling `Page_files\` folder so offline webpages stay usable.
- **Code Projects (`Code & Scripts\Projects`):** Detects project markers such as `.git`, `node_modules`, `__pycache__`, `package.json`, `composer.json`, `artisan`, `requirements.txt`, `pyproject.toml`, `Dockerfile`, `docker-compose.yml`, `Makefile`, `.sln`, `.ino`, `index.php`, and `index.html`.
- **Disk & VM Images (`Disk Images & ISOs`):** Detects unreferenced folders containing `.iso`, `.vmdk`, `.vdi`, `.qcow2`, `.ova`, `.ovf`, `.vhd`, `.vhdx`, `.e01`, or `.dd` files (when no VM config/lock protection applies).
- **Installers & Portable Apps (`Installers & Programs\Apps & Setups`):** Detects macOS installer folders (`.dmg`, `.pkg`), extracted Windows setups (`.exe` paired with `.dll`/`.pak`/`.cab`/`.msi` or setup/install naming), and portable utility folders (`ventoy`, `portable`).
- **Creative Asset Packs (`Design & Creative\Assets & Presets`):** Detects design asset folders containing formats such as `.abr`, `.cube`, `.look`, `.atn`, `.mogrt`, `.prfpset`, `.xmp`, or `.brushset` paired with pack naming (`brush`, `lut`, `preset`, `overlay`, `texture`, `mockup`, `template`, `mandala`, `smoke`, `bundle`, etc.)—even when preview images outnumber the asset files.
- **Smart Name + Content Match:** Matches folder names like `Invoices_2026` or `Screenshots` only when at least **65%** of inspected files match allowed types for that category.
- **Dominant Type & Media Collections:** Moves folders when **65%+** of inspected files belong to a single category (excluding `Other`), or **75%+** are combined images and videos (`Media Collections`).
- **Mixed or Empty Folders:** Kept in place safely by default. Pass `-IncludeMixedFolders` to group mixed-content folders into `Mixed Folders`.

## CLI Parameters

| Flag | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-Target` | `string` | `""` | Preset location: `Downloads`, `Documents`, `Pictures`, `Music`, `Videos`, or `USB` (auto-detects removable/non-`C:` drives; prompts if multiple exist). Passed alone, opens the menu pre-selected to that target. |
| `-SourcePath` | `string` | Windows `Downloads` | Folder or drive root to scan (bare drives like `D:` are normalized to `D:\`). Overrides `-Target`. |
| `-DestinationPath` | `string` | Same as `-SourcePath` | Target root folder where category folders are created. |
| `-Preview` | `switch` | `false` | Dry-run mode; displays summary, protected items, and up to 60 planned moves without making changes. |
| `-Force` | `switch` | `false` | Skips the `Y/N` confirmation prompt (for unattended runs). |
| `-SkipFolders` | `switch` | `false` | Organizes loose files only and leaves all subfolders untouched. |
| `-IncludeMixedFolders` | `switch` | `false` | Moves ambiguous mixed-content folders into `Mixed Folders`. |
| `-MoveProtected` | `switch` | `false` | Overrides shortcut, VM, and Python venv protections (locked files and active downloads are still skipped). |
| `-UndoLast` | `switch` | `false` | Restores the latest run found under `_SortLogs` and removes empty category folders. |
| `-UndoLog` | `string` | `""` | Restores items using a specific `move_log_*.csv` path (compatible with v1 and v2 CSV formats). |
| `-IgnoreList` | `string[]` | `@()` | Additional exact names or PowerShell wildcards to exclude for the current run. |
| `-Menu` | `switch` | `false` | Forces the interactive menu even when other flags are passed. |
| `-MaxFolderScanFiles` | `int` | `200` | Maximum files inspected per subfolder during classification. |
| `-MaxFolderScanDepth` | `int` | `3` | Maximum nesting depth inspected per subfolder during classification. |

## Common Commands

```powershell
# Launch the interactive menu (defaults to Downloads)
.\SmartSort.ps1

# Open the menu pre-selected to Documents, Pictures, Music, Videos, or USB
.\SmartSort.ps1 -Target Documents
.\SmartSort.ps1 -Target USB

# Preview sorting Pictures or a connected pendrive without moving anything
.\SmartSort.ps1 -Target Pictures -Preview
.\SmartSort.ps1 -Target USB -Preview

# Sort an entire non-C: drive (or a specific folder on it)
.\SmartSort.ps1 -SourcePath "D:\"
.\SmartSort.ps1 -SourcePath "D:\" -DestinationPath "D:\Sorted" -Force
.\SmartSort.ps1 -SourcePath "E:\PendriveFiles"

# Non-interactive sort of loose files only in Downloads
.\SmartSort.ps1 -SkipFolders -Force

# Exclude extra names or wildcards for a single run
.\SmartSort.ps1 -IgnoreList "client-backup-*", "important.pdf"

# Group ambiguous mixed-content folders into "Mixed Folders"
.\SmartSort.ps1 -IncludeMixedFolders

# Undo the most recent sort and clean up empty category folders
.\SmartSort.ps1 -UndoLast

# Undo using a specific log file
.\SmartSort.ps1 -UndoLog "C:\Users\<you>\Downloads\_SortLogs\move_log_YYYYMMDD_HHMMSS.csv"

# Run remotely from GitHub with -Target and -Preview
& ([scriptblock]::Create((irm [https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1](https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1)))) -Target USB -Preview
```

## Custom Ignore List (`.smartsort-ignore.txt`)

Create a `.smartsort-ignore.txt` file inside the source folder or drive root—or add/remove entries interactively using menu option **`[7]`** (`Manage Ignore List`). Patterns use standard PowerShell wildcard matching (`*` and `?`):

```text
# Lines starting with # are comments
my-active-project
client-backup-*
important-file.pdf
ventoy-*
```

## Categories Created Automatically

Category folders are created **only when at least one matching item exists** during that run:

- `Images` / `Images\Screenshots`
- `Videos`
- `Audio`
- `Media Collections` *(folders containing both images and videos)*
- `Documents`
  - `Documents\Finance & Invoices`
  - `Documents\Career & Resumes`
  - `Documents\IDs & Certificates`
  - `Documents\Contracts & Notes`
  - `Documents\Saved Webpages`
- `Spreadsheets & Data`
- `Presentations`
- `eBooks`
- `Archives`
- `Installers & Programs` / `Installers & Programs\Apps & Setups`
- `Disk Images & ISOs`
- `Code & Scripts` / `Code & Scripts\Projects`
- `Design & Creative` / `Design & Creative\Assets & Presets`
- `3D Models`
- `Fonts`
- `Security & Keys`
- `Torrents`
- `Mixed Folders` *(only when `-IncludeMixedFolders` is enabled)*
- `Other` *(unmapped or extensionless files)*
- `_SortLogs` *(undo CSV logs)*

## Automation with Windows Task Scheduler

To organize a folder automatically on a schedule (for example, daily or at logon):

1. Open **Task Scheduler** and click **Create Task**.
2. Set your trigger (for example, **Daily** at a convenient time).
3. Under **Actions -> New**, choose **Start a program**:
   - **Program/script:** `powershell.exe`
   - **Add arguments:** `-NoProfile -ExecutionPolicy Bypass -File "C:\Scripts\SmartSort.ps1" -Target Downloads -Force`
4. Run the command manually with `-Preview` first to verify your ignore list and safety rules before enabling unattended sorting.

## Troubleshooting

- **`running scripts is disabled on this system`**
  Run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` in your current PowerShell window, launch with `powershell.exe -ExecutionPolicy Bypass -File .\SmartSort.ps1`, or run via the one-line `irm ... | iex` command.
- **Remote `irm` fails with a TLS/SSL error on older Windows 10 PowerShell 5.1**
  Run `[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12;` before running the `irm ... | iex` command.
- **`Drive 'X:' was not found on this PC`**
  Check the drive letter of your source, destination, or undo log path. In File Explorer, you can copy a file's exact path via **Right-click -> Copy as path** (or **Ctrl + Shift + C** on Windows 11).
- **`No pendrive or non-C: drive detected`**
  Ensure the USB drive is mounted and visible in File Explorer, or pass its explicit path using `-SourcePath "E:\"`.
- **`Skipped '<name>' (in use or permission denied)`**
  A file or subfolder is likely held open by another program (such as VS Code, Docker, VMware, a terminal, or File Explorer preview) or restricted by permissions. Press **Win + R**, run `resmon`, open **CPU -> Associated Handles**, and search the folder name to see which process is holding it.
- **Re-pointing a VMware VM if you moved it manually**
  Close VMware completely before moving a VM folder. Remove the old broken entry via **Remove from Library** (not **Delete from Disk**), open the `.vmx` file from its new location via **File -> Open**, and choose **I Moved It** when prompted.
- **Files ended up in `Other`**
  Inspect what landed there with `Get-ChildItem "$env:USERPROFILE\Downloads\Other" -File | Select-Object Name`, then add any recurring extensions to `$Script:ExtensionMap` inside `SmartSort.ps1`.

## Safety Notes

- SmartSort-PS does not delete your files during sorting; name conflicts are renamed to `filename (1).ext`.
- `FilesMB` in the summary table totals loose file sizes only so scanning stays fast even when large multi-gigabyte project or VM folders are present.
- OneDrive cloud-only placeholder files are skipped during lock checks so sorting does not trigger unexpected downloads.
- Always run **Preview (`[2]` / `-Preview`)** before your first real sort on a new folder, pendrive, or non-`C:` drive.
- If a USB pendrive holds bootable media (such as Ventoy) or hardware-specific folder layouts (such as car audio or camera SD card folders), review the preview carefully or keep them untouched with `-IgnoreList` / `.smartsort-ignore.txt`.
- Keep active VMs, code repositories, and portable apps in dedicated directories (such as `C:\VMs\`, `C:\Projects\`, or `C:\Tools\`) whenever possible rather than inside `Downloads`.

## Contributing

Issues, feature ideas, and pull requests are welcome! Helpful contributions include:

- Additional file extensions for `$Script:ExtensionMap` (for example, CAD, GIS, audio production, or forensics formats) - Smarter filename/folder classification rules in `$Script:SmartRules`
- Support for additional hypervisors, IDE configs, or shortcut types in `Get-ProtectedItemsMap`

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.

Created by [@YogeshTundiya](https://github.com/YogeshTundiya).
