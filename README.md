# SmartSort-PS (`windows-smart-file-organizer`)

![Version](https://img.shields.io/badge/version-2.0.0-0078D4)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B%20%7C%207%2B-5391FE)
![Platform](https://img.shields.io/badge/platform-Windows-0078D6)
![License](https://img.shields.io/badge/license-MIT-green)

A fast, safety-first **Windows PowerShell file and folder organizer** inspired by File Juggler. SmartSort-PS scans your `Downloads` (or any specified folder) before touching anything, classifies files and subfolders using smart filename rules and bounded content inspection, protects paths that active apps and virtual machines rely on, and moves safe items quickly with one-command undo.

## Table of Contents

- [Why SmartSort-PS?](#why-smartsort-ps)
- [Key Features](#key-features)
- [Requirements](#requirements)
- [Quick Start](#quick-start)
- [Interactive Menu Preview](#interactive-menu-preview)
- [How Active Path & App Protection Works](#how-active-path--app-protection-works)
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

Most simple organizer scripts blindly move files by extension, which frequently breaks desktop shortcuts, registered virtual machines, Python virtual environments, saved browser webpages, extracted projects, and open downloads. SmartSort-PS inspects first, shows you the exact plan and protected items, and moves only what is safe—without requiring external software, background services, or elevated privileges for normal use.

## Key Features

- **Step-by-Step Interactive Menu:** Run `.\SmartSort.ps1` with no arguments to follow a guided workflow (`[1] Preview -> [2] Smart Sort -> [7] Undo`).
- **Active Path & App Safety Guard:** Checks Windows shortcuts, VMware and VirtualBox configs, Python virtual environments, running processes, file locks, and active browser downloads before moving anything.
- **Smart Folder Sorting:** Classifies extracted code projects, portable apps, saved webpages, VM/disk images, creative asset packs (brushes, LUTs, presets), macOS installers, and photo/video collections—moving folders intact instead of breaking them apart.
- **Fast Same-Drive Moves:** Uses .NET `[System.IO.File]::Move` and `[System.IO.Directory]::Move` for near-instant metadata renames on the same drive, automatically falling back to `Move-Item -LiteralPath` across different drives.
- **Zero-Overwrite Collision Handling:** Duplicate filenames and folder names are automatically renamed to `name (1).ext` (or `folder (1)`).
- **One-Command Undo & Cleanup:** Logs every move to `_SortLogs\move_log_YYYYMMDD_HHMMSS.csv`. Running `-UndoLast` (or menu option `[7]`) restores items in reverse order and removes empty category folders left behind.
- **Custom Ignore Rules:** Exclude specific files, folders, or wildcards via `.smartsort-ignore.txt` or the built-in Ignore List Manager (`[6]`).
- **Automation-Ready CLI:** Supports `-Preview`, `-Force`, `-DestinationPath`, `-SkipFolders`, `-IgnoreList`, and `-UndoLast` for scripting and Task Scheduler.
- **Zero Dependencies:** Pure PowerShell and .NET with ASCII-safe console styling for Windows PowerShell 5.1 and PowerShell 7+.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell **5.1+** or PowerShell **7+**
- No external modules, packages, or API keys required

## Quick Start

1. Clone this repository (or download `SmartSort.ps1` directly):
   ```powershell
   git clone [https://github.com/YogeshTundiya/windows-smart-file-organizer.git](https://github.com/YogeshTundiya/windows-smart-file-organizer.git)
   cd windows-smart-file-organizer
   ```
2. If Windows blocks local script execution in your current terminal, allow scripts for the current session only:
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ```
3. Launch the interactive menu:
   ```powershell
   .\SmartSort.ps1
   ```
4. Follow the on-screen workflow:
   - Press **`1`** to run a safe dry-run preview (nothing is created or moved).
   - Press **`5`** to inspect protected, locked, ignored, or kept-in-place items.
   - Press **`2`** to sort in place, or **`3`** to sort into another folder.
   - Press **`7`** anytime to undo the last run.

> **Tip:** You can also copy `SmartSort.ps1` into any folder you want to organize and run it there; the script automatically skips itself.

## Interactive Menu Preview

```text
================================================================
    SMARTSORT-PS  v2.0.0  |  Smart Windows File Organizer
================================================================
  Source Folder : C:\Users\<you>\Downloads
  Destination   : C:\Users\<you>\Downloads (Sort in place)
  Safety Guards : Shortcuts + VMware/VBox + Python venv + Locks
  Undo Logs     : 0   |   Custom Ignore Rules: 0
----------------------------------------------------------------

  RECOMMENDED WORKFLOW:
    [1] Preview Sort Plan       (Step 1: safe dry-run, moves nothing)
    [2] Smart Sort Now          (Step 2: sort files & safe folders)
    [3] Smart Sort to Folder    (Step 2 alt: send to custom folder)

  MORE OPTIONS:
    [4] Sort Files Only         (leave all folders untouched)
    [5] Inspect Protected Items (see why apps/VMs/files stay put)
    [6] Manage Ignore List      (.smartsort-ignore.txt)
    [7] Undo Last Sort          (restore items & clean empty dirs)
    [8] Undo from Log File      (paste CSV path)
    [9] Change Source Folder
    [0] Exit

================================================================
```

## How Active Path & App Protection Works

Before planning any move, SmartSort-PS checks the following references and keeps matching items in place unless you explicitly pass `-MoveProtected` (locked files and active downloads are always skipped):

| Protection Layer | What Is Checked | Why It Matters |
| :--- | :--- | :--- |
| **Windows Shortcuts (`.lnk`)** | Desktop, Public Desktop, Start Menu, Common Start Menu, Startup, and pinned Taskbar folders | Prevents breaking shortcuts that launch portable apps or tools inside `Downloads`. |
| **VMware Library & ISOs** | `%APPDATA%\VMware\inventory.vmls` and `fileName = "..."` entries inside registered `.vmx` files | Prevents breaking registered VMs or disconnecting mounted ISOs/virtual disks. |
| **VirtualBox VMs & ISOs** | `%USERPROFILE%\.VirtualBox\VirtualBox.xml` and media `location` attributes inside `.vbox` configs | Prevents missing-VM or missing-ISO errors in VirtualBox. |
| **VM Folders & Locks** | Folders containing `.vmx`, `.vbox`, `.vmem`, `.vmsn`, `.vmsd`, or `.lck` files/directories | Protects unregistered or suspended VMs from path breakage. |
| **Python Virtual Environments** | Folders containing `pyvenv.cfg` or `.venv` / `venv` / `env` with Python binaries | Windows virtual environments typically hardcode absolute paths that break if moved. |
| **Running Processes** | `Win32_Process` `ExecutablePath` and `CommandLine` references | Avoids pulling files or folders out from under active apps, servers, or scripts. |
| **Open / Locked Files** | Read/exclusive-share lock probe (skipping cloud-only OneDrive placeholders) | Skips files currently open in editors, viewers, or extractors without forcing cloud downloads. |
| **Active Downloads** | `.crdownload`, `.part`, `.tmp`, `.opdownload`, `.download`, `.partial` | Leaves in-progress browser downloads undisturbed. |
| **System & Output Folders** | Hidden/system/reparse items, `_SortLogs`, `.smartsort-ignore.txt`, `desktop.ini`, `thumbs.db`, `.ds_store`, and already-created category folders | Avoids recursive sorting, symlink traversal, and system folder damage. |

## Smart Folder Classification

Rather than extracting files out of folders, SmartSort-PS runs a fast, bounded breadth-first scan (default: up to `200` files and `3` levels deep, skipping heavy folders like `.git`, `node_modules`, `vendor`, `dist`, `build`, `target`, and virtual environments):

- **Saved Webpages (`Documents\Saved Webpages`):** Pairs `Page.html` / `Page.htm` together with its sibling `Page_files\` folder so offline webpages keep working.
- **Code Projects (`Code & Scripts\Projects`):** Detects project markers such as `.git`, `node_modules`, `__pycache__`, `package.json`, `composer.json`, `artisan`, `requirements.txt`, `pyproject.toml`, `Dockerfile`, `docker-compose.yml`, `Makefile`, `.sln`, `.ino`, `index.php`, and `index.html`.
- **Disk & VM Images (`Disk Images & ISOs`):** Detects unreferenced folders containing `.iso`, `.vmdk`, `.vdi`, `.qcow2`, `.ova`, `.ovf`, `.vhd`, `.vhdx`, `.e01`, or `.dd` files (when no VM config/lock protection applies).
- **Installers & Portable Apps (`Installers & Programs\Apps & Setups`):** Detects macOS installer folders (`.dmg`, `.pkg`), extracted Windows setups (`.exe` paired with `.dll`/`.pak`/`.cab`/`.msi` or setup/install naming), and portable utility folders (`ventoy`, `portable`).
- **Creative Asset Packs (`Design & Creative\Assets & Presets`):** Detects design asset folders containing formats like `.abr`, `.cube`, `.look`, `.atn`, `.mogrt`, `.prfpset`, `.xmp`, or `.brushset` paired with pack naming (`brush`, `lut`, `preset`, `overlay`, `texture`, `mockup`, `template`, `mandala`, `smoke`, `bundle`, etc.)—even when preview images outnumber the asset files.
- **Smart Name + Content Match:** Matches folder names like `Invoices_2026` or `Screenshots` only when at least **65%** of inspected files match allowed types for that category.
- **Dominant Type & Media Collections:** Moves folders when **65%+** of inspected files belong to a single category (excluding `Other`), or **75%+** are combined images and videos (`Media Collections`).
- **Mixed or Empty Folders:** Kept in place safely by default. Pass `-IncludeMixedFolders` to group mixed-content folders into `Mixed Folders`.

## CLI Parameters

| Flag | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-SourcePath` | `string` | Windows `Downloads` | Folder to scan and organize. |
| `-DestinationPath` | `string` | Same as `-SourcePath` | Target root folder where category folders are created. |
| `-Preview` | `switch` | `false` | Dry-run mode; displays summary, protected items, and up to 60 planned moves without making changes. |
| `-Force` | `switch` | `false` | Skips the `Y/N` confirmation prompt (for unattended runs). |
| `-SkipFolders` | `switch` | `false` | Organizes loose files only and leaves all subfolders untouched. |
| `-IncludeMixedFolders` | `switch` | `false` | Moves ambiguous mixed-content folders into `Mixed Folders`. |
| `-MoveProtected` | `switch` | `false` | Overrides shortcut, VM, and Python venv protections (locked files and active downloads are still skipped). |
| `-UndoLast` | `switch` | `false` | Restores the latest run found under `_SortLogs` and removes empty category folders. |
| `-UndoLog` | `string` | `""` | Restores items using a specific `move_log_*.csv` path (supports both v1 and v2 CSV formats). |
| `-IgnoreList` | `string[]` | `@()` | Additional exact names or PowerShell wildcards to exclude for the current run. |
| `-Menu` | `switch` | `false` | Forces the interactive menu even when other flags are passed. |
| `-MaxFolderScanFiles` | `int` | `200` | Maximum files inspected per subfolder during classification. |
| `-MaxFolderScanDepth` | `int` | `3` | Maximum nesting depth inspected per subfolder during classification. |

## Common Commands

```powershell
# Launch the interactive step-by-step menu
.\SmartSort.ps1

# Preview what will move and what stays protected (dry run)
.\SmartSort.ps1 -Preview

# Sort Downloads into a custom folder on another drive
.\SmartSort.ps1 -DestinationPath "D:\SortedDownloads"

# Non-interactive sort of loose files only
.\SmartSort.ps1 -SkipFolders -Force

# Sort Downloads while excluding extra names or wildcards for this run
.\SmartSort.ps1 -IgnoreList "client-backup-*", "important.pdf"

# Sort Downloads and group ambiguous folders into "Mixed Folders"
.\SmartSort.ps1 -IncludeMixedFolders

# Undo the most recent sort and clean up empty category folders
.\SmartSort.ps1 -UndoLast

# Undo using a specific log file
.\SmartSort.ps1 -UndoLog "C:\Users\<you>\Downloads\_SortLogs\move_log_YYYYMMDD_HHMMSS.csv"
```

## Custom Ignore List (`.smartsort-ignore.txt`)

Create a `.smartsort-ignore.txt` file inside your source folder—or add/remove entries interactively using menu option **`[6]`** (`Manage Ignore List`). Patterns use standard PowerShell wildcard matching (`*` and `?`):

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

To organize `Downloads` automatically on a schedule (for example, daily or at logon):

1. Open **Task Scheduler** and click **Create Task**.
2. Set your trigger (for example, **Daily** at a convenient time).
3. Under **Actions -> New**, choose **Start a program**:
   - **Program/script:** `powershell.exe`
   - **Add arguments:** `-NoProfile -ExecutionPolicy Bypass -File "C:\Scripts\SmartSort.ps1" -Force`
4. Run the command manually with `-Preview` first to verify your ignore list and safety rules before enabling unattended sorting.

## Troubleshooting

- **`running scripts is disabled on this system`**
  Run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` in the current PowerShell window, or launch with `powershell.exe -ExecutionPolicy Bypass -File .\SmartSort.ps1`.
- **`Drive 'X:' was not found on this PC`**
  Check the exact drive letter of your source, destination, or undo log path. In File Explorer, you can copy a file's exact path via **Right-click -> Copy as path** (or **Ctrl + Shift + C** on Windows 11).
- **`Skipped '<name>' (in use or permission denied)`**
  A file or subfolder is held open by another program (such as VS Code, Docker, VMware, a terminal, or File Explorer preview) or has restricted permissions. Press **Win + R**, run `resmon`, open **CPU -> Associated Handles**, and search the folder name to see which process is holding it.
- **Re-pointing a VMware VM if you moved it manually**
  Close VMware completely before moving a VM folder. Remove the old broken entry via **Remove from Library** (not **Delete from Disk**), open the `.vmx` file from its new location via **File -> Open**, and select **I Moved It** when prompted.
- **Files ended up in `Other`**
  Inspect what landed there with `Get-ChildItem "$env:USERPROFILE\Downloads\Other" -File | Select-Object Name`, then add any recurring extensions to `$Script:ExtensionMap` inside `SmartSort.ps1`.

## Safety Notes

- SmartSort-PS does not delete your files during sorting; name conflicts are renamed to `filename (1).ext`.
- `FilesMB` in the summary table reflects loose file sizes only so scanning stays fast even when large multi-gigabyte project or VM folders are present.
- OneDrive cloud-only placeholder files are skipped during lock probing so sorting does not trigger unexpected downloads.
- Always run **Preview (`[1]` / `-Preview`)** before your first real sort on a new folder.
- Keep active VMs, code repositories, and portable apps in dedicated folders (such as `C:\VMs\`, `C:\Projects\`, or `C:\Tools\`) whenever possible rather than inside `Downloads`.

## Contributing

Issues, feature ideas, and pull requests are welcome! Helpful contributions include:

- Additional file extensions for `$Script:ExtensionMap` (for example, CAD, GIS, audio production, or forensics formats) - Smarter filename/folder classification rules in `$Script:SmartRules`
- Support for additional hypervisors, IDE configs, or shortcut types in `Get-ProtectedItemsMap`

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.

Created by [@YogeshTundiya](https://github.com/YogeshTundiya).
