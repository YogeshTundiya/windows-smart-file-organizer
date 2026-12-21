<#
.SYNOPSIS
    SmartSort-PS: Fast, safety-first file and folder organizer for Windows PowerShell.

.DESCRIPTION
    A File Juggler-style CLI organizer that lets you pick Downloads, Documents, Pictures,
    Music, Videos, a connected USB pendrive, or any non-C: drive, scans before touching
    anything, protects active apps, shortcuts, VMware/VirtualBox VMs, mounted ISOs,
    Python virtual environments, and locked files, moves safe items quickly via .NET
    APIs, and supports one-command undo.

.EXAMPLE
    .\SmartSort.ps1
    Launches the interactive step-by-step menu.

.EXAMPLE
    irm https://raw.githubusercontent.com/YogeshTundiya/windows-smart-file-organizer/main/SmartSort.ps1 | iex
    Runs the interactive menu directly from GitHub without downloading first.

.EXAMPLE
    .\SmartSort.ps1 -Target Documents -Preview
    Previews sorting your Windows Documents folder.

.EXAMPLE
    .\SmartSort.ps1 -Target USB
    Auto-detects your connected pendrive/removable drive and sorts it safely.

.EXAMPLE
    .\SmartSort.ps1 -SourcePath "D:\" -DestinationPath "D:\Sorted" -Force
    Sorts a non-C: drive into D:\Sorted without prompting.

.EXAMPLE
    .\SmartSort.ps1 -UndoLast
    Reverses the most recent sort and removes empty category folders it created.

.NOTES
    Version : 2.1.0
    License : MIT
    Requires: Windows PowerShell 5.1+ or PowerShell 7+ on Windows
#>

[CmdletBinding()]
param(
    [ValidateSet("", "Downloads", "Documents", "Pictures", "Music", "Videos", "USB")]
    [string]$Target = "",
    [string]$SourcePath = "",
    [string]$DestinationPath = "",
    [switch]$Preview,
    [switch]$Force,
    [switch]$SkipFolders,
    [switch]$IncludeMixedFolders,
    [switch]$MoveProtected,
    [switch]$UndoLast,
    [string]$UndoLog = "",
    [string[]]$IgnoreList = @(),
    [switch]$Menu,
    [int]$MaxFolderScanFiles = 200,
    [int]$MaxFolderScanDepth = 3
)

$Script:PrevErrorAction = $ErrorActionPreference
$ErrorActionPreference = "Stop"
$Script:Version = "2.1.0"
$Script:SelfPath = $MyInvocation.MyCommand.Path
$Script:IsRemoteRun = [string]::IsNullOrEmpty($Script:SelfPath)

# ==============================================================================
#  PATH, DRIVE, UI & UTILITY HELPERS
# ==============================================================================

function Remove-OuterQuotes {
    param([string]$Text)
    if ($null -eq $Text) { return "" }
    $t = $Text.Trim()
    if ($t.Length -ge 2) {
        if (($t.StartsWith('"') -and $t.EndsWith('"')) -or
            ($t.StartsWith("'") -and $t.EndsWith("'"))) {
            return $t.Substring(1, $t.Length - 2).Trim()
        }
    }
    return $t
}

function Resolve-SafePath {
    param([string]$InputPath)
    $cleaned = Remove-OuterQuotes $InputPath
    if (-not $cleaned) {
        throw "Path cannot be empty."
    }

    # Normalize bare drive letters like "D:" or "E:" to root "D:\" / "E:\"
    if ($cleaned -match '^[a-zA-Z]:$') {
        $cleaned = "$cleaned\"
    }

    # Check drive letter existence early to prevent cryptic DriveNotFoundException errors
    if ($cleaned -match '^([a-zA-Z]):([\\/]|$)') {
        $driveLetter = $Matches[1].ToUpper()
        if (-not (Get-PSDrive -Name $driveLetter -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
            throw "Drive '${driveLetter}:' was not found on this PC. Check the drive letter and try again."
        }
    }

    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($cleaned)
        $full = [System.IO.Path]::GetFullPath($resolved)
        $root = [System.IO.Path]::GetPathRoot($full)
        if ($root -and $full.Length -gt $root.Length) {
            return $full.TrimEnd('\', '/')
        }
        return $full
    } catch {
        throw "Invalid or inaccessible path: '$cleaned'. $($_.Exception.Message)"
    }
}

function Get-KnownUserFolder {
    param(
        [ValidateSet("Downloads", "Documents", "Pictures", "Music", "Videos")]
        [string]$FolderKey
    )

    $shellMap = @{
        "Downloads" = "shell:Downloads"
        "Documents" = "shell:Personal"
        "Pictures"  = "shell:My Pictures"
        "Music"     = "shell:My Music"
        "Videos"    = "shell:My Video"
    }

    $envMap = @{
        "Documents" = [Environment+SpecialFolder]::MyDocuments
        "Pictures"  = [Environment+SpecialFolder]::MyPictures
        "Music"     = [Environment+SpecialFolder]::MyMusic
        "Videos"    = [Environment+SpecialFolder]::MyVideos
    }

    $path = $null
    try {
        $path = (New-Object -ComObject Shell.Application).NameSpace($shellMap[$FolderKey]).Self.Path
    } catch {
        $path = $null
    }

    if ((-not $path -or -not [System.IO.Directory]::Exists($path)) -and $envMap.ContainsKey($FolderKey)) {
        try {
            $path = [Environment]::GetFolderPath($envMap[$FolderKey])
        } catch {
            $path = $null
        }
    }

    if (-not $path -or -not [System.IO.Directory]::Exists($path)) {
        $path = Join-Path $env:USERPROFILE $FolderKey
    }

    return (Resolve-SafePath $path)
}

function Get-NonCDrives {
    $list = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
            if (-not $d.IsReady) { continue }
            if ($d.Name -ieq "C:\") { continue }
            if ($d.DriveType -eq [System.IO.DriveType]::CDRom) { continue }

            $typeLabel = switch ($d.DriveType) {
                ([System.IO.DriveType]::Removable) { "Pendrive / Removable" }
                ([System.IO.DriveType]::Fixed)     { "Local / External Drive" }
                ([System.IO.DriveType]::Network)   { "Network Drive" }
                default                            { $d.DriveType.ToString() }
            }

            $volLabel = if ($d.VolumeLabel) { $d.VolumeLabel } else { "No Label" }
            $totalGB  = [math]::Round($d.TotalSize / 1GB, 1)
            $freeGB   = [math]::Round($d.AvailableFreeSpace / 1GB, 1)

            $list.Add([pscustomobject]@{
                Root        = $d.Name
                DriveLetter = $d.Name.TrimEnd('\')
                Label       = $volLabel
                Type        = $typeLabel
                IsRemovable = ($d.DriveType -eq [System.IO.DriveType]::Removable)
                TotalGB     = $totalGB
                FreeGB      = $freeGB
            })
        }
    } catch {
        # Ignore drive enumeration error if restricted
    }
    return @($list)
}

function Resolve-TargetPreset {
    param([string]$PresetName)

    if (-not $PresetName) {
        return (Get-KnownUserFolder -FolderKey "Downloads")
    }

    if ($PresetName -in @("Downloads", "Documents", "Pictures", "Music", "Videos")) {
        return (Get-KnownUserFolder -FolderKey $PresetName)
    }

    if ($PresetName -eq "USB") {
        $drives = @(Get-NonCDrives)
        $usbDrives = @($drives | Where-Object { $_.IsRemovable })
        $candidates = if ($usbDrives.Count -gt 0) { $usbDrives } else { $drives }

        if ($candidates.Count -eq 0) {
            throw "No pendrive or non-C: drive detected. Plug in a USB drive or pass -SourcePath."
        }
        if ($candidates.Count -eq 1) {
            return (Resolve-SafePath $candidates[0].Root)
        }

        Write-Host ""
        Write-Host "  Multiple drives detected:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $candidates.Count; $i++) {
            $c = $candidates[$i]
            Write-Host "    [$($i + 1)] $($c.Root)  ($($c.Label) - $($c.Type), $($c.FreeGB)/$($c.TotalGB) GB free)"
        }
        $pick = (Read-Host "  Select drive number [1-$($candidates.Count)]").Trim()
        $idx = 0
        if ([int]::TryParse($pick, [ref]$idx) -and $idx -ge 1 -and $idx -le $candidates.Count) {
            return (Resolve-SafePath $candidates[$idx - 1].Root)
        }
        throw "Invalid drive selection."
    }

    return (Get-KnownUserFolder -FolderKey "Downloads")
}

function Write-Line {
    param(
        [string]$Char = "=",
        [int]$Width = 66,
        [string]$Color = "DarkCyan"
    )
    Write-Host ($Char * $Width) -ForegroundColor $Color
}

function Write-StepHeader {
    param(
        [int]$Step,
        [int]$Total,
        [string]$Title
    )
    Write-Host ""
    Write-Line -Char "=" -Color "Cyan"
    Write-Host "  STEP $Step/$Total : $Title" -ForegroundColor Cyan
    Write-Line -Char "=" -Color "Cyan"
}

function Write-Status {
    param(
        [string]$Tag,
        [string]$Message,
        [string]$TagColor = "Green"
    )
    Write-Host "  [$Tag] " -NoNewline -ForegroundColor $TagColor
    Write-Host $Message
}

function Wait-ForEnter {
    param([string]$Prompt = "Press Enter to return to the menu")
    Write-Host ""
    $null = Read-Host $Prompt
}

function Get-UniqueDestinationPath {
    param(
        [string]$Directory,
        [string]$ItemName,
        [bool]$IsFolder = $false
    )
    $target = [System.IO.Path]::Combine($Directory, $ItemName)
    if (-not ([System.IO.File]::Exists($target) -or [System.IO.Directory]::Exists($target))) {
        return $target
    }

    if ($IsFolder) {
        $base = $ItemName
        $ext  = ""
    } else {
        $base = [System.IO.Path]::GetFileNameWithoutExtension($ItemName)
        $ext  = [System.IO.Path]::GetExtension($ItemName)
    }

    $counter = 1
    do {
        $candidate = [System.IO.Path]::Combine($Directory, "$base ($counter)$ext")
        $counter++
    } while ([System.IO.File]::Exists($candidate) -or [System.IO.Directory]::Exists($candidate))

    return $candidate
}

function Move-EntryFast {
    param(
        [string]$From,
        [string]$To,
        [bool]$SameVolume,
        [bool]$IsFolder
    )
    if ($SameVolume) {
        if ($IsFolder) {
            [System.IO.Directory]::Move($From, $To)
        } else {
            [System.IO.File]::Move($From, $To)
        }
    } else {
        Move-Item -LiteralPath $From -Destination $To -ErrorAction Stop
    }
}

function Get-RelativeTopItemName {
    param(
        [string]$CandidatePath,
        [string]$RootWithSep
    )
    if (-not $CandidatePath -or -not $RootWithSep) { return $null }
    try {
        $full = [System.IO.Path]::GetFullPath((Remove-OuterQuotes $CandidatePath))
    } catch {
        return $null
    }
    if ($full.StartsWith($RootWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
        $relative = $full.Substring($RootWithSep.Length)
        if ($relative) {
            $first = ($relative -split '[\\/]')[0]
            if ($first) { return $first }
        }
    }
    return $null
}

function Resolve-RelativeConfigPath {
    param(
        [string]$RawPath,
        [string]$BaseDir
    )
    $cleaned = Remove-OuterQuotes $RawPath
    if (-not $cleaned) { return $null }
    try {
        if ([System.IO.Path]::IsPathRooted($cleaned)) {
            return [System.IO.Path]::GetFullPath($cleaned)
        }
        return [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($BaseDir, $cleaned))
    } catch {
        return $null
    }
}

function Get-UndoLogFiles {
    param([string[]]$CandidateRoots)
    $checked = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $logs = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    foreach ($root in $CandidateRoots) {
        if (-not $root) { continue }
        $logDir = [System.IO.Path]::Combine($root, "_SortLogs")
        if ($checked.Add($logDir) -and [System.IO.Directory]::Exists($logDir)) {
            $found = @(Get-ChildItem -LiteralPath $logDir -Filter "move_log_*.csv" -File -ErrorAction SilentlyContinue)
            foreach ($f in $found) { $logs.Add($f) }
        }
    }
    return @($logs | Sort-Object LastWriteTime -Descending)
}

function Get-IgnoreFilePath {
    param([string]$SourceDir)
    return [System.IO.Path]::Combine($SourceDir, ".smartsort-ignore.txt")
}

function Get-IgnorePatterns {
    param(
        [string]$SourceDir,
        [string[]]$ExtraList
    )
    $patterns = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    $ignoreFile = Get-IgnoreFilePath -SourceDir $SourceDir
    if ([System.IO.File]::Exists($ignoreFile)) {
        try {
            foreach ($line in [System.IO.File]::ReadAllLines($ignoreFile)) {
                $item = $line.Trim()
                if ($item -and -not $item.StartsWith('#') -and $seen.Add($item)) {
                    $patterns.Add($item)
                }
            }
        } catch {
            Write-Status "!" "Could not read .smartsort-ignore.txt: $($_.Exception.Message)" "Yellow"
        }
    }

    if ($ExtraList) {
        foreach ($entry in $ExtraList) {
            $item = (Remove-OuterQuotes $entry).Trim()
            if ($item -and $seen.Add($item)) {
                $patterns.Add($item)
            }
        }
    }

    return @($patterns)
}

function Test-MatchesIgnore {
    param(
        [string]$Name,
        [string[]]$Patterns
    )
    foreach ($pat in $Patterns) {
        if ($Name -like $pat) { return $pat }
    }
    return $null
}

function Test-FileLocked {
    param([System.IO.FileInfo]$File)
    # Skip OneDrive / cloud-only placeholder files so probing does not trigger downloads
    $cloudMask = [int]0x1000 -bor [int]0x40000 -bor [int]0x400000
    if (([int]$File.Attributes -band $cloudMask) -ne 0) {
        return $false
    }

    $stream = $null
    try {
        $stream = [System.IO.File]::Open(
            $File.FullName,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::None
        )
        return $false
    } catch [System.IO.IOException] {
        return $true
    } catch [System.UnauthorizedAccessException] {
        return $true
    } catch {
        return $false
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
    }
}

# ==============================================================================
#  SAFETY RULES, EXTENSIONS & CATEGORY TABLES
# ==============================================================================

$Script:SkipExtensions = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".crdownload", ".part", ".tmp", ".opdownload", ".download", ".partial"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:JunkFileNames = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@("desktop.ini", "thumbs.db", "ehthumbs.db", ".ds_store", "autorun.inf"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:SystemFolderNames = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@('$RECYCLE.BIN', "System Volume Information", "Recovery", "Config.Msi", "OneDrive", "Dropbox", "Google Drive", "iCloudDrive", "FOUND.000", "FOUND.001"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:CategoryRoots = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(
        "Images", "Videos", "Audio", "Documents", "Spreadsheets & Data", "Presentations",
        "eBooks", "Archives", "Installers & Programs", "Disk Images & ISOs", "Code & Scripts",
        "Design & Creative", "3D Models", "Fonts", "Security & Keys", "Torrents",
        "Media Collections", "Mixed Folders", "Other", "_SortLogs"
    ),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:DocExtensions = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".pdf", ".doc", ".docx", ".odt", ".rtf", ".txt", ".md", ".xls", ".xlsx", ".xlsm", ".csv", ".png", ".jpg", ".jpeg", ".webp"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:ImageExtensions = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:KnownCodeNames = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@("Dockerfile", "Makefile", "Vagrantfile", "Procfile", "LICENSE", "README"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:InstantProjectDirs = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".git", "node_modules", "__pycache__", ".next", ".nuxt", ".idea", ".vscode", ".gradle"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:SkipCrawlDirs = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".git", "node_modules", "vendor", "dist", "build", "target", "cache", ".cache", "obj", ".next", ".nuxt"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:VenvDirNames = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".venv", "venv", "env"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:InstantProjectFiles = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(
        "package.json", "composer.json", "artisan", "requirements.txt", "pyproject.toml",
        "setup.py", "manage.py", "Cargo.toml", "go.mod", "pom.xml", "build.gradle",
        "Dockerfile", "docker-compose.yml", "docker-compose.yaml", "Makefile", "CMakeLists.txt",
        "pubspec.yaml", "angular.json", "next.config.js", "next.config.mjs", "next.config.ts",
        "vite.config.js", "vite.config.ts", "tsconfig.json", "wp-config.php", "Gemfile",
        "Podfile", "platformio.ini", "index.php", "index.html"
    ),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:InstantProjectExts = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".sln", ".csproj", ".vbproj", ".vcxproj", ".xcodeproj", ".xcworkspace", ".ino", ".ipynb"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:VmProtectExts = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".vmx", ".vbox", ".vmem", ".vmsn", ".vmsd", ".lck"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:VmDiskExts = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]@(".vmdk", ".vdi", ".qcow2", ".ova", ".ovf", ".vhd", ".vhdx", ".e01", ".dd", ".iso"),
    [System.StringComparer]::OrdinalIgnoreCase
)

$Script:ExtensionMap = @{
    # Images
    ".jpg" = "Images"; ".jpeg" = "Images"; ".png" = "Images"; ".gif" = "Images"
    ".webp" = "Images"; ".bmp" = "Images"; ".tif" = "Images"; ".tiff" = "Images"
    ".svg" = "Images"; ".ico" = "Images"; ".heic" = "Images"; ".heif" = "Images"
    ".avif" = "Images"; ".raw" = "Images"; ".cr2" = "Images"; ".nef" = "Images"
    ".arw" = "Images"; ".dng" = "Images"; ".jfif" = "Images"

    # Videos
    ".mp4" = "Videos"; ".mkv" = "Videos"; ".avi" = "Videos"; ".mov" = "Videos"
    ".wmv" = "Videos"; ".flv" = "Videos"; ".webm" = "Videos"; ".m4v" = "Videos"
    ".mpg" = "Videos"; ".mpeg" = "Videos"; ".3gp" = "Videos"; ".mts" = "Videos"
    ".m2ts" = "Videos"; ".vob" = "Videos"

    # Audio
    ".mp3" = "Audio"; ".wav" = "Audio"; ".flac" = "Audio"; ".aac" = "Audio"
    ".ogg" = "Audio"; ".m4a" = "Audio"; ".wma" = "Audio"; ".opus" = "Audio"
    ".mid" = "Audio"; ".midi" = "Audio"; ".aiff" = "Audio"

    # Documents
    ".pdf" = "Documents"; ".doc" = "Documents"; ".docx" = "Documents"; ".odt" = "Documents"
    ".rtf" = "Documents"; ".txt" = "Documents"; ".md" = "Documents"; ".tex" = "Documents"
    ".pages" = "Documents"; ".log" = "Documents"; ".eml" = "Documents"; ".msg" = "Documents"

    # Spreadsheets & Data
    ".xls" = "Spreadsheets & Data"; ".xlsx" = "Spreadsheets & Data"; ".xlsm" = "Spreadsheets & Data"
    ".ods" = "Spreadsheets & Data"; ".csv" = "Spreadsheets & Data"; ".tsv" = "Spreadsheets & Data"
    ".parquet" = "Spreadsheets & Data"; ".sqlite" = "Spreadsheets & Data"; ".sqlite3" = "Spreadsheets & Data"
    ".db" = "Spreadsheets & Data"; ".accdb" = "Spreadsheets & Data"; ".mdb" = "Spreadsheets & Data"
    ".numbers" = "Spreadsheets & Data"

    # Presentations
    ".ppt" = "Presentations"; ".pptx" = "Presentations"; ".pptm" = "Presentations"; ".odp" = "Presentations"

    # eBooks
    ".epub" = "eBooks"; ".mobi" = "eBooks"; ".azw" = "eBooks"; ".azw3" = "eBooks"
    ".djvu" = "eBooks"; ".cbr" = "eBooks"; ".cbz" = "eBooks"; ".fb2" = "eBooks"

    # Archives
    ".zip" = "Archives"; ".rar" = "Archives"; ".7z" = "Archives"; ".tar" = "Archives"
    ".gz" = "Archives"; ".bz2" = "Archives"; ".xz" = "Archives"; ".tgz" = "Archives"
    ".zst" = "Archives"; ".cab" = "Archives"

    # Installers & Programs
    ".exe" = "Installers & Programs"; ".msi" = "Installers & Programs"; ".msix" = "Installers & Programs"
    ".appx" = "Installers & Programs"; ".appxbundle" = "Installers & Programs"; ".dmg" = "Installers & Programs"
    ".pkg" = "Installers & Programs"; ".deb" = "Installers & Programs"; ".rpm" = "Installers & Programs"
    ".appimage" = "Installers & Programs"; ".apk" = "Installers & Programs"; ".xapk" = "Installers & Programs"
    ".jar" = "Installers & Programs"

    # Disk Images & ISOs
    ".iso" = "Disk Images & ISOs"; ".img" = "Disk Images & ISOs"; ".vhd" = "Disk Images & ISOs"
    ".vhdx" = "Disk Images & ISOs"; ".vmdk" = "Disk Images & ISOs"; ".vdi" = "Disk Images & ISOs"
    ".ova" = "Disk Images & ISOs"; ".ovf" = "Disk Images & ISOs"; ".qcow2" = "Disk Images & ISOs"
    ".bin" = "Disk Images & ISOs"; ".cue" = "Disk Images & ISOs"; ".nrg" = "Disk Images & ISOs"
    ".e01" = "Disk Images & ISOs"; ".dd" = "Disk Images & ISOs"

    # Code & Scripts
    ".py" = "Code & Scripts"; ".js" = "Code & Scripts"; ".jsx" = "Code & Scripts"; ".ts" = "Code & Scripts"
    ".tsx" = "Code & Scripts"; ".mjs" = "Code & Scripts"; ".cjs" = "Code & Scripts"; ".html" = "Code & Scripts"
    ".htm" = "Code & Scripts"; ".css" = "Code & Scripts"; ".scss" = "Code & Scripts"; ".sass" = "Code & Scripts"
    ".less" = "Code & Scripts"; ".php" = "Code & Scripts"; ".java" = "Code & Scripts"; ".c" = "Code & Scripts"
    ".cpp" = "Code & Scripts"; ".cc" = "Code & Scripts"; ".h" = "Code & Scripts"; ".hpp" = "Code & Scripts"
    ".cs" = "Code & Scripts"; ".go" = "Code & Scripts"; ".rs" = "Code & Scripts"; ".rb" = "Code & Scripts"
    ".swift" = "Code & Scripts"; ".kt" = "Code & Scripts"; ".kts" = "Code & Scripts"; ".sql" = "Code & Scripts"
    ".sh" = "Code & Scripts"; ".bash" = "Code & Scripts"; ".ps1" = "Code & Scripts"; ".psm1" = "Code & Scripts"
    ".bat" = "Code & Scripts"; ".cmd" = "Code & Scripts"; ".vbs" = "Code & Scripts"; ".json" = "Code & Scripts"
    ".xml" = "Code & Scripts"; ".yaml" = "Code & Scripts"; ".yml" = "Code & Scripts"; ".toml" = "Code & Scripts"
    ".ini" = "Code & Scripts"; ".cfg" = "Code & Scripts"; ".conf" = "Code & Scripts"; ".env" = "Code & Scripts"
    ".ipynb" = "Code & Scripts"; ".r" = "Code & Scripts"; ".dart" = "Code & Scripts"; ".vue" = "Code & Scripts"
    ".svelte" = "Code & Scripts"; ".astro" = "Code & Scripts"; ".sol" = "Code & Scripts"; ".reg" = "Code & Scripts"

    # Design & Creative (includes brushes, LUTs, presets, templates)
    ".psd" = "Design & Creative"; ".psb" = "Design & Creative"; ".ai" = "Design & Creative"; ".eps" = "Design & Creative"
    ".indd" = "Design & Creative"; ".xd" = "Design & Creative"; ".fig" = "Design & Creative"; ".sketch" = "Design & Creative"
    ".cdr" = "Design & Creative"; ".xcf" = "Design & Creative"; ".prproj" = "Design & Creative"; ".aep" = "Design & Creative"
    ".drp" = "Design & Creative"; ".fcpxml" = "Design & Creative"; ".abr" = "Design & Creative"; ".atn" = "Design & Creative"
    ".asl" = "Design & Creative"; ".grd" = "Design & Creative"; ".pat" = "Design & Creative"; ".csh" = "Design & Creative"
    ".tpl" = "Design & Creative"; ".aco" = "Design & Creative"; ".ase" = "Design & Creative"; ".cube" = "Design & Creative"
    ".look" = "Design & Creative"; ".3dl" = "Design & Creative"; ".prfpset" = "Design & Creative"; ".mogrt" = "Design & Creative"
    ".ffx" = "Design & Creative"; ".xmp" = "Design & Creative"; ".lrtemplate" = "Design & Creative"; ".brushset" = "Design & Creative"
    ".brush" = "Design & Creative"; ".ccx" = "Design & Creative"; ".zxp" = "Design & Creative"

    # 3D Models
    ".blend" = "3D Models"; ".obj" = "3D Models"; ".fbx" = "3D Models"
    ".stl" = "3D Models"; ".3mf" = "3D Models"; ".step" = "3D Models"; ".stp" = "3D Models"

    # Fonts
    ".ttf" = "Fonts"; ".otf" = "Fonts"; ".woff" = "Fonts"; ".woff2" = "Fonts"

    # Security & Keys
    ".pem" = "Security & Keys"; ".crt" = "Security & Keys"; ".cer" = "Security & Keys"
    ".pfx" = "Security & Keys"; ".p12" = "Security & Keys"; ".pub" = "Security & Keys"
    ".ppk" = "Security & Keys"; ".csr" = "Security & Keys"; ".kdbx" = "Security & Keys"
    ".ovpn" = "Security & Keys"; ".key" = "Security & Keys"

    # Torrents
    ".torrent" = "Torrents"
}

$rxOpts = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor `
          [System.Text.RegularExpressions.RegexOptions]::Compiled

$Script:SmartRules = @(
    @{
        Category          = "Images\Screenshots"
        Extensions        = $Script:ImageExtensions
        AllowedCategories = @("Images")
        Regex             = [regex]::new('screen[\s_\-]?shot|snipping|snip[\s_\-]?tool|screen[\s_\-]?capture', $rxOpts)
    },
    @{
        Category          = "Documents\Finance & Invoices"
        Extensions        = $Script:DocExtensions
        AllowedCategories = @("Documents", "Spreadsheets & Data", "Images")
        Regex             = [regex]::new('(?<![a-zA-Z])(invoice|receipt|bill|gst|tax[\s_\-]?return|payslip|salary[\s_\-]?slip|bank[\s_\-]?statement|quotation|quote|challan|payment)(?![a-zA-Z])', $rxOpts)
    },
    @{
        Category          = "Documents\Career & Resumes"
        Extensions        = $Script:DocExtensions
        AllowedCategories = @("Documents", "Images")
        Regex             = [regex]::new('(?<![a-zA-Z])(resume|cv|cover[\s_\-]?letter|offer[\s_\-]?letter|biodata|experience[\s_\-]?letter|appointment[\s_\-]?letter)(?![a-zA-Z])', $rxOpts)
    },
    @{
        Category          = "Documents\IDs & Certificates"
        Extensions        = $Script:DocExtensions
        AllowedCategories = @("Documents", "Images")
        Regex             = [regex]::new('(?<![a-zA-Z])(certificate|marksheet|transcript|admit[\s_\-]?card|hall[\s_\-]?ticket|boarding[\s_\-]?pass|itinerary|e[\s_\-]?ticket|passport|id[\s_\-]?card|driver[\s_\-]?license|aadhaar|aadhar|pan[\s_\-]?card|license|warranty)(?![a-zA-Z])', $rxOpts)
    },
    @{
        Category          = "Documents\Contracts & Notes"
        Extensions        = $Script:DocExtensions
        AllowedCategories = @("Documents", "Spreadsheets & Data", "Presentations", "Images")
        Regex             = [regex]::new('(?<![a-zA-Z])(contract|agreement|nda|syllabus|assignment|lecture|handbook|manual|thesis|synopsis|proposal)(?![a-zA-Z])', $rxOpts)
    }
)

# ==============================================================================
#  ACTIVE PATH & APP PROTECTION ENGINE
# ==============================================================================

function Get-ProtectedItemsMap {
    param(
        [string]$SourceDir,
        [string[]]$TopEntryNames
    )

    $rootWithSep = $SourceDir.TrimEnd('\') + '\'
    $topSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $TopEntryNames) { $null = $topSet.Add($n) }

    $protected = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $counts = @{
        ShortcutsScanned = 0
        VmsChecked       = 0
        ProcessesChecked = 0
    }

    function Add-ProtectedEntry {
        param([string]$ItemName, [string]$Reason)
        if ($ItemName -and $topSet.Contains($ItemName) -and -not $protected.ContainsKey($ItemName)) {
            $protected[$ItemName] = $Reason
        }
    }

    # A. Windows Shortcuts (.lnk) on Desktop, Start Menu, Taskbar, Startup
    $lnkDirs = @(
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('CommonDesktopDirectory'),
        [Environment]::GetFolderPath('Programs'),
        [Environment]::GetFolderPath('CommonPrograms'),
        [Environment]::GetFolderPath('Startup'),
        (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar')
    )
    $shell = $null
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($d in $lnkDirs) {
            if (-not $d -or -not [System.IO.Directory]::Exists($d)) { continue }
            $lnkFiles = @(Get-ChildItem -LiteralPath $d -Filter "*.lnk" -File -Recurse -Depth 2 -ErrorAction SilentlyContinue)
            foreach ($lnk in $lnkFiles) {
                $counts.ShortcutsScanned++
                try {
                    $sc = $shell.CreateShortcut($lnk.FullName)
                    $topTarget = Get-RelativeTopItemName -CandidatePath $sc.TargetPath -RootWithSep $rootWithSep
                    if ($topTarget) {
                        Add-ProtectedEntry -ItemName $topTarget -Reason "Shortcut points here ($($lnk.BaseName))"
                    }
                    $topWork = Get-RelativeTopItemName -CandidatePath $sc.WorkingDirectory -RootWithSep $rootWithSep
                    if ($topWork) {
                        Add-ProtectedEntry -ItemName $topWork -Reason "Shortcut working dir ($($lnk.BaseName))"
                    }
                } catch {
                    continue
                }
            }
        }
    } catch {
        # Shortcut inspection unavailable; continue safely
    } finally {
        if ($null -ne $shell) {
            $null = [System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
    }

    # B. VMware registered VMs + attached ISOs / virtual disks
    $vmwareInv = Join-Path $env:APPDATA "VMware\inventory.vmls"
    if ([System.IO.File]::Exists($vmwareInv)) {
        try {
            foreach ($line in [System.IO.File]::ReadAllLines($vmwareInv)) {
                if ($line -match '=\s*"([^"]+\.vmx)"') {
                    $vmxPath = $Matches[1]
                    $counts.VmsChecked++
                    $topVmx = Get-RelativeTopItemName -CandidatePath $vmxPath -RootWithSep $rootWithSep
                    if ($topVmx) {
                        Add-ProtectedEntry -ItemName $topVmx -Reason "Registered in VMware Library"
                    }
                    if ([System.IO.File]::Exists($vmxPath)) {
                        $vmxDir = [System.IO.Path]::GetDirectoryName($vmxPath)
                        $vmxName = [System.IO.Path]::GetFileNameWithoutExtension($vmxPath)
                        foreach ($vLine in [System.IO.File]::ReadAllLines($vmxPath)) {
                            if ($vLine -match 'fileName\s*=\s*"([^"]+)"') {
                                $refFull = Resolve-RelativeConfigPath -RawPath $Matches[1] -BaseDir $vmxDir
                                $topRef = Get-RelativeTopItemName -CandidatePath $refFull -RootWithSep $rootWithSep
                                if ($topRef) {
                                    Add-ProtectedEntry -ItemName $topRef -Reason "Mounted/used by VMware VM ($vmxName)"
                                }
                            }
                        }
                    }
                }
            }
        } catch {
            # Ignore unreadable VMware inventory
        }
    }

    # C. VirtualBox registered VMs + attached ISOs / virtual disks
    $vboxXml = Join-Path $env:USERPROFILE ".VirtualBox\VirtualBox.xml"
    if ([System.IO.File]::Exists($vboxXml)) {
        try {
            [xml]$doc = Get-Content -LiteralPath $vboxXml -Raw -ErrorAction Stop
            $entries = @($doc.SelectNodes("//*[local-name()='MachineEntry']"))
            foreach ($entry in $entries) {
                $vboxPath = $entry.GetAttribute("src")
                if (-not $vboxPath) { continue }
                $counts.VmsChecked++
                $topVbox = Get-RelativeTopItemName -CandidatePath $vboxPath -RootWithSep $rootWithSep
                if ($topVbox) {
                    Add-ProtectedEntry -ItemName $topVbox -Reason "Registered in VirtualBox"
                }
                if ([System.IO.File]::Exists($vboxPath)) {
                    $vboxDir = [System.IO.Path]::GetDirectoryName($vboxPath)
                    $vboxName = [System.IO.Path]::GetFileNameWithoutExtension($vboxPath)
                    [xml]$mDoc = Get-Content -LiteralPath $vboxPath -Raw -ErrorAction Stop
                    $locNodes = @($mDoc.SelectNodes("//*[@location]"))
                    foreach ($node in $locNodes) {
                        $loc = $node.GetAttribute("location")
                        if ($loc -match '(?i)\.(iso|vdi|vmdk|vhd|vhdx|img)$') {
                            $refFull = Resolve-RelativeConfigPath -RawPath $loc -BaseDir $vboxDir
                            $topRef = Get-RelativeTopItemName -CandidatePath $refFull -RootWithSep $rootWithSep
                            if ($topRef) {
                                Add-ProtectedEntry -ItemName $topRef -Reason "Attached to VirtualBox VM ($vboxName)"
                            }
                        }
                    }
                }
            }
        } catch {
            # Ignore malformed or unreadable VirtualBox config
        }
    }

    # D. Running processes (ExecutablePath & CommandLine references)
    $delimiters = @('\', '/', '"', "'", ' ', "`t", ':', ';', ',', ')')
    try {
        $procs = @(Get-CimInstance -ClassName Win32_Process -Property Name, ExecutablePath, CommandLine -ErrorAction Stop)
        $counts.ProcessesChecked = $procs.Count
        foreach ($proc in $procs) {
            if ($proc.ExecutablePath) {
                $topExe = Get-RelativeTopItemName -CandidatePath $proc.ExecutablePath -RootWithSep $rootWithSep
                if ($topExe) {
                    Add-ProtectedEntry -ItemName $topExe -Reason "Running app ($($proc.Name))"
                }
            }
            if ($proc.CommandLine -and $proc.CommandLine.IndexOf($rootWithSep, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $cmd = $proc.CommandLine
                foreach ($name in $TopEntryNames) {
                    if ($protected.ContainsKey($name)) { continue }
                    $needle = $rootWithSep + $name
                    $idx = $cmd.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase)
                    if ($idx -ge 0) {
                        $endIdx = $idx + $needle.Length
                        if ($endIdx -ge $cmd.Length -or ($delimiters -contains $cmd[$endIdx])) {
                            Add-ProtectedEntry -ItemName $name -Reason "In use by process ($($proc.Name))"
                        }
                    }
                }
            }
        }
    } catch {
        # CIM query restricted or unavailable; lock-probe & move error handler remain active
    }

    return [pscustomobject]@{
        Items = $protected
        Stats = $counts
    }
}

# ==============================================================================
#  SMART FOLDER CLASSIFIER (BOUNDED BFS, PATH-SAFE)
# ==============================================================================

function Get-FolderClassification {
    param(
        [System.IO.DirectoryInfo]$FolderInfo,
        [System.Collections.Generic.HashSet[string]]$TopHtmlBases,
        [int]$MaxFiles,
        [int]$MaxDepth,
        [bool]$MoveMixed,
        [bool]$AllowMoveProtected
    )

    $folderName = $FolderInfo.Name

    # 1. Companion "_files" folder for a saved browser webpage
    if ($folderName.EndsWith("_files", [System.StringComparison]::OrdinalIgnoreCase) -and $folderName.Length -gt 6) {
        $htmlBase = $folderName.Substring(0, $folderName.Length - 6)
        if ($TopHtmlBases.Contains($htmlBase)) {
            return [pscustomobject]@{
                Category    = "Documents\Saved Webpages"
                Reason      = "Companion folder for saved webpage"
                IsSkipped   = $false
                IsProtected = $false
            }
        }
    }

    $catCounts = @{}
    $inspectedFiles = 0
    $sawSubdir = $false
    $hasExe = $false
    $hasDllOrCompanion = $false
    $hasSetupName = $false
    $hasMacInstaller = $false
    $hasActiveDownload = $false
    $hasVmMarker = $null
    $hasVenvMarker = $false
    $projectHitReason = $null
    $vmDiskExtHit = $null

    $queue = [System.Collections.Generic.Queue[object]]::new()
    $queue.Enqueue([pscustomobject]@{ Dir = $FolderInfo; Depth = 0 })

    while ($queue.Count -gt 0 -and $inspectedFiles -lt $MaxFiles) {
        $node = $queue.Dequeue()
        $currentDir = $node.Dir
        $depth = $node.Depth

        try {
            foreach ($entry in $currentDir.EnumerateFileSystemInfos()) {
                if ($entry -is [System.IO.DirectoryInfo]) {
                    $sawSubdir = $true
                    $dName = $entry.Name

                    # VMware / app lock folders (e.g., *.lck)
                    if ($dName.EndsWith(".lck", [System.StringComparison]::OrdinalIgnoreCase)) {
                        $hasVmMarker = "Lock directory ($dName)"
                    }

                    # Python virtual environment check (hardcoded paths break if moved)
                    if (-not $hasVenvMarker -and $depth -le 1 -and $Script:VenvDirNames.Contains($dName)) {
                        $cfg = [System.IO.Path]::Combine($entry.FullName, "pyvenv.cfg")
                        $winPy = [System.IO.Path]::Combine($entry.FullName, "Scripts\python.exe")
                        $nixPy = [System.IO.Path]::Combine($entry.FullName, "bin\python")
                        if ([System.IO.File]::Exists($cfg) -or [System.IO.File]::Exists($winPy) -or [System.IO.File]::Exists($nixPy)) {
                            $hasVenvMarker = $true
                        }
                    }

                    # Record project markers without returning early so VM/venv safety checks finish
                    if (-not $projectHitReason -and $depth -le 1 -and $Script:InstantProjectDirs.Contains($dName)) {
                        $projectHitReason = "Project folder ($dName)"
                    }

                    # Skip symlinks/junctions and heavy dependency/build trees
                    if (($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                        continue
                    }
                    if ($depth -lt $MaxDepth -and -not $Script:SkipCrawlDirs.Contains($dName) -and -not $Script:VenvDirNames.Contains($dName)) {
                        $queue.Enqueue([pscustomobject]@{ Dir = $entry; Depth = ($depth + 1) })
                    }
                } else {
                    $fName = $entry.Name
                    if ($Script:JunkFileNames.Contains($fName)) { continue }

                    $ext = $entry.Extension
                    if ($Script:SkipExtensions.Contains($ext)) {
                        $hasActiveDownload = $true
                        continue
                    }

                    # Python venv config at root/shallow level
                    if ($depth -le 2 -and $fName -ieq "pyvenv.cfg") {
                        $hasVenvMarker = $true
                    }

                    # VM configuration, snapshot, suspended memory, or lock files
                    if (-not $hasVmMarker -and $ext -and $Script:VmProtectExts.Contains($ext)) {
                        $hasVmMarker = "VM file ($ext)"
                    }

                    # Raw disk/VM image markers
                    if (-not $vmDiskExtHit -and $ext -and $Script:VmDiskExts.Contains($ext)) {
                        $vmDiskExtHit = $ext
                    }

                    # Project file markers (deferred return)
                    if (-not $projectHitReason -and $depth -le 1 -and
                        ($Script:InstantProjectFiles.Contains($fName) -or ($ext -and $Script:InstantProjectExts.Contains($ext)))) {
                        $projectHitReason = "Project marker ($fName)"
                    }

                    # Installer / portable app markers
                    if ($ext -ieq ".exe") {
                        $hasExe = $true
                        if ($fName -match '(?i)setup|install|unins') { $hasSetupName = $true }
                    } elseif ($ext -in @(".dll", ".pak", ".cab", ".msi")) {
                        $hasDllOrCompanion = $true
                    } elseif ($ext -in @(".dmg", ".pkg")) {
                        $hasMacInstaller = $true
                    }

                    $inspectedFiles++

                    $mappedCat = $null
                    if (-not $ext -and $Script:KnownCodeNames.Contains($fName)) {
                        $mappedCat = "Code & Scripts"
                    } elseif ($ext -and $Script:ExtensionMap.ContainsKey($ext)) {
                        $mappedCat = $Script:ExtensionMap[$ext]
                    } else {
                        $mappedCat = "Other"
                    }

                    if (-not $catCounts.ContainsKey($mappedCat)) {
                        $catCounts[$mappedCat] = 0
                    }
                    $catCounts[$mappedCat]++

                    if ($inspectedFiles -ge $MaxFiles) { break }
                }
            }
        } catch {
            continue
        }
    }

    # --- Safety-first protections ---
    if ($hasActiveDownload) {
        return [pscustomobject]@{
            Category    = $null
            Reason      = "Contains active download"
            IsSkipped   = $true
            IsProtected = $true
        }
    }

    if ($hasVmMarker -and -not $AllowMoveProtected) {
        return [pscustomobject]@{
            Category    = $null
            Reason      = "$hasVmMarker - kept to preserve VM paths"
            IsSkipped   = $true
            IsProtected = $true
        }
    }

    if ($hasVenvMarker -and -not $AllowMoveProtected) {
        return [pscustomobject]@{
            Category    = $null
            Reason      = "Python venv (hardcoded paths) - kept intact"
            IsSkipped   = $true
            IsProtected = $true
        }
    }

    if ($inspectedFiles -eq 0 -and -not $projectHitReason -and -not $hasVmMarker) {
        $reason = if ($sawSubdir) { "Nested folders only / unreadable" } else { "Empty folder" }
        return [pscustomobject]@{ Category = $null; Reason = $reason; IsSkipped = $true; IsProtected = $false }
    }

    # --- Smart folder classification ---
    if ($hasVmMarker) {
        return [pscustomobject]@{
            Category    = "Disk Images & ISOs"
            Reason      = "$hasVmMarker (-MoveProtected)"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($projectHitReason) {
        return [pscustomobject]@{
            Category    = "Code & Scripts\Projects"
            Reason      = $projectHitReason
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($vmDiskExtHit) {
        return [pscustomobject]@{
            Category    = "Disk Images & ISOs"
            Reason      = "Disk/VM image ($vmDiskExtHit)"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($hasMacInstaller) {
        return [pscustomobject]@{
            Category    = "Installers & Programs\Apps & Setups"
            Reason      = "macOS installer (.dmg/.pkg)"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($hasExe -and ($hasDllOrCompanion -or $hasSetupName -or ($folderName -match '(?i)ventoy|portable'))) {
        return [pscustomobject]@{
            Category    = "Installers & Programs\Apps & Setups"
            Reason      = "Portable app or extracted setup"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($catCounts.ContainsKey("Design & Creative") -and
        $folderName -match '(?i)brush|lut|preset|overlay|texture|mockup|template|graphic|mandala|smoke|spark|flare|pack|bundle') {
        return [pscustomobject]@{
            Category    = "Design & Creative\Assets & Presets"
            Reason      = "Creative asset pack"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    if ($inspectedFiles -gt 0) {
        foreach ($rule in $Script:SmartRules) {
            if ($rule.Regex.IsMatch($folderName)) {
                $allowedHits = 0
                foreach ($allowedCat in $rule.AllowedCategories) {
                    if ($catCounts.ContainsKey($allowedCat)) {
                        $allowedHits += $catCounts[$allowedCat]
                    }
                }
                if (($allowedHits / $inspectedFiles) -ge 0.65) {
                    return [pscustomobject]@{
                        Category    = $rule.Category
                        Reason      = "Smart folder name + matching contents"
                        IsSkipped   = $false
                        IsProtected = $false
                    }
                }
            }
        }

        $topEntry = $catCounts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
        $topRatio = $topEntry.Value / $inspectedFiles
        if ($topEntry.Key -ne "Other" -and $topRatio -ge 0.65) {
            $pct = [math]::Round($topRatio * 100)
            return [pscustomobject]@{
                Category    = $topEntry.Key
                Reason      = "Dominant content ($pct% $($topEntry.Key))"
                IsSkipped   = $false
                IsProtected = $false
            }
        }

        $imgCount = if ($catCounts.ContainsKey("Images")) { $catCounts["Images"] } else { 0 }
        $vidCount = if ($catCounts.ContainsKey("Videos")) { $catCounts["Videos"] } else { 0 }
        if ($imgCount -gt 0 -and $vidCount -gt 0 -and (($imgCount + $vidCount) / $inspectedFiles) -ge 0.75) {
            $pct = [math]::Round((($imgCount + $vidCount) / $inspectedFiles) * 100)
            return [pscustomobject]@{
                Category    = "Media Collections"
                Reason      = "Mixed media ($pct% images & videos)"
                IsSkipped   = $false
                IsProtected = $false
            }
        }
    }

    if ($MoveMixed) {
        return [pscustomobject]@{
            Category    = "Mixed Folders"
            Reason      = "Mixed contents (-IncludeMixedFolders)"
            IsSkipped   = $false
            IsProtected = $false
        }
    }

    return [pscustomobject]@{
        Category    = $null
        Reason      = "Mixed contents (kept in place)"
        IsSkipped   = $true
        IsProtected = $false
    }
}

# ==============================================================================
#  CORE SORT & UNDO OPERATIONS
# ==============================================================================

function Invoke-SmartSort {
    param(
        [string]$SrcPath,
        [string]$DestPath,
        [switch]$DryRun,
        [switch]$NoPrompt,
        [switch]$NoFolders,
        [switch]$MixedFolders,
        [switch]$AllowProtected,
        [string[]]$ExtraIgnore,
        [int]$ScanMaxFiles,
        [int]$ScanMaxDepth,
        [switch]$InspectProtectedOnly
    )

    if (-not [System.IO.Directory]::Exists($SrcPath)) {
        throw "Source folder does not exist: $SrcPath"
    }

    $isInPlace   = ($SrcPath -ieq $DestPath)
    $sameVolume  = ([System.IO.Path]::GetPathRoot($SrcPath) -ieq [System.IO.Path]::GetPathRoot($DestPath))
    $destWithSep = $DestPath.TrimEnd('\') + '\'
    $totalSteps  = if ($DryRun -or $InspectProtectedOnly) { 2 } else { 3 }

    Write-StepHeader -Step 1 -Total $totalSteps -Title "Scanning & Safety Checks"

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $skipAttrs = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::System
    $dirSkipAttrs = $skipAttrs -bor [System.IO.FileAttributes]::ReparsePoint

    $topFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    $topFolders = [System.Collections.Generic.List[System.IO.DirectoryInfo]]::new()
    $topFolderNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $topHtmlBases = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $allTopNames = [System.Collections.Generic.List[string]]::new()

    $dirInfo = [System.IO.DirectoryInfo]::new($SrcPath)
    foreach ($entry in $dirInfo.EnumerateFileSystemInfos()) {
        $allTopNames.Add($entry.Name)
        if ($entry -is [System.IO.DirectoryInfo]) {
            $topFolders.Add($entry)
            $null = $topFolderNames.Add($entry.Name)
        } else {
            $topFiles.Add($entry)
            if ($entry.Extension -ieq ".html" -or $entry.Extension -ieq ".htm") {
                $null = $topHtmlBases.Add([System.IO.Path]::GetFileNameWithoutExtension($entry.Name))
            }
        }
    }

    $ignorePatterns = @(Get-IgnorePatterns -SourceDir $SrcPath -ExtraList $ExtraIgnore)
    $guard = Get-ProtectedItemsMap -SourceDir $SrcPath -TopEntryNames @($allTopNames)

    $plan = [System.Collections.Generic.List[object]]::new()
    $keptItems = [System.Collections.Generic.List[object]]::new()
    $stats = @{}
    $silentSkipped = 0

    # --- Classify top-level files ---
    foreach ($file in $topFiles) {
        if (($file.Attributes -band $skipAttrs) -ne 0 -or
            $Script:JunkFileNames.Contains($file.Name) -or
            $file.Name -ieq ".smartsort-ignore.txt" -or
            ($Script:SelfPath -and $file.FullName -ieq $Script:SelfPath)) {
            $silentSkipped++
            continue
        }

        if ($Script:SkipExtensions.Contains($file.Extension)) {
            $keptItems.Add([pscustomobject]@{ Type = "File"; Name = $file.Name; Status = "Protected"; Reason = "Active/partial download" })
            continue
        }

        $ign = Test-MatchesIgnore -Name $file.Name -Patterns $ignorePatterns
        if ($ign) {
            $keptItems.Add([pscustomobject]@{ Type = "File"; Name = $file.Name; Status = "Ignored"; Reason = "Matches ignore rule ($ign)" })
            continue
        }

        if (-not $AllowProtected -and $guard.Items.ContainsKey($file.Name)) {
            $keptItems.Add([pscustomobject]@{ Type = "File"; Name = $file.Name; Status = "Protected"; Reason = $guard.Items[$file.Name] })
            continue
        }

        if (Test-FileLocked -File $file) {
            $keptItems.Add([pscustomobject]@{ Type = "File"; Name = $file.Name; Status = "Locked"; Reason = "File is currently open or locked" })
            continue
        }

        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
        $ext = $file.Extension
        $category = $null
        $reason = ""

        if (($ext -ieq ".html" -or $ext -ieq ".htm") -and $topFolderNames.Contains("${baseName}_files")) {
            $category = "Documents\Saved Webpages"
            $reason = "Saved webpage (+ _files folder)"
        }

        if (-not $category) {
            foreach ($rule in $Script:SmartRules) {
                if ($rule.Extensions.Contains($ext) -and $rule.Regex.IsMatch($baseName)) {
                    $category = $rule.Category
                    $reason = "Smart filename match"
                    break
                }
            }
        }

        if (-not $category) {
            if (-not $ext -and $Script:KnownCodeNames.Contains($file.Name)) {
                $category = "Code & Scripts"
                $reason = "Known code filename"
            } elseif ($ext -and $Script:ExtensionMap.ContainsKey($ext)) {
                $category = $Script:ExtensionMap[$ext]
                $reason = "Extension ($ext)"
            } else {
                $category = "Other"
                $reason = if ($ext) { "Unmapped extension ($ext)" } else { "No extension" }
            }
        }

        $targetDir = [System.IO.Path]::Combine($DestPath, $category)
        $plan.Add([pscustomobject]@{
            Type      = "File"
            IsFolder  = $false
            Source    = $file.FullName
            Name      = $file.Name
            Category  = $category
            TargetDir = $targetDir
            Reason    = $reason
            SizeBytes = $file.Length
        })

        if (-not $stats.ContainsKey($category)) {
            $stats[$category] = @{ Files = 0; Folders = 0; Bytes = [int64]0 }
        }
        $stats[$category].Files++
        $stats[$category].Bytes += $file.Length
    }

    # --- Classify top-level folders ---
    if (-not $NoFolders) {
        foreach ($folder in $topFolders) {
            $folderWithSep = $folder.FullName.TrimEnd('\') + '\'

            if (($folder.Attributes -band $dirSkipAttrs) -ne 0) {
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = "Skipped"; Reason = "Hidden/System/Link" })
                continue
            }
            if ($Script:SystemFolderNames.Contains($folder.Name) -or $folder.Name -ieq "_SortLogs" -or $folder.Name -match '^FOUND\.\d{3}$') {
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = "Protected"; Reason = "System or log folder" })
                continue
            }
            if ($folder.FullName -ieq $DestPath -or $destWithSep.StartsWith($folderWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = "Protected"; Reason = "Destination folder" })
                continue
            }
            if ($isInPlace -and $Script:CategoryRoots.Contains($folder.Name)) {
                $silentSkipped++
                continue
            }

            $ign = Test-MatchesIgnore -Name $folder.Name -Patterns $ignorePatterns
            if ($ign) {
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = "Ignored"; Reason = "Matches ignore rule ($ign)" })
                continue
            }

            if (-not $AllowProtected -and $guard.Items.ContainsKey($folder.Name)) {
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = "Protected"; Reason = $guard.Items[$folder.Name] })
                continue
            }

            $result = Get-FolderClassification `
                -FolderInfo $folder `
                -TopHtmlBases $topHtmlBases `
                -MaxFiles $ScanMaxFiles `
                -MaxDepth $ScanMaxDepth `
                -MoveMixed ([bool]$MixedFolders) `
                -AllowMoveProtected ([bool]$AllowProtected)

            if ($result.IsSkipped -or -not $result.Category) {
                $statusLabel = if ($result.IsProtected) { "Protected" } else { "Kept" }
                $keptItems.Add([pscustomobject]@{ Type = "Folder"; Name = $folder.Name; Status = $statusLabel; Reason = $result.Reason })
                continue
            }

            $targetDir = [System.IO.Path]::Combine($DestPath, $result.Category)
            $plan.Add([pscustomobject]@{
                Type      = "Folder"
                IsFolder  = $true
                Source    = $folder.FullName
                Name      = $folder.Name
                Category  = $result.Category
                TargetDir = $targetDir
                Reason    = $result.Reason
                SizeBytes = [int64]0
            })

            if (-not $stats.ContainsKey($result.Category)) {
                $stats[$result.Category] = @{ Files = 0; Folders = 0; Bytes = [int64]0 }
            }
            $stats[$result.Category].Folders++
        }
    }

    $sw.Stop()

    Write-Status "OK" "Shortcuts checked     : $($guard.Stats.ShortcutsScanned) (.lnk files)"
    Write-Status "OK" "VM configs checked    : $($guard.Stats.VmsChecked) (VMware / VirtualBox)"
    Write-Status "OK" "Running apps checked  : $($guard.Stats.ProcessesChecked) process(es)"
    Write-Status "OK" "Ignore rules loaded   : $($ignorePatterns.Count)"
    Write-Status "OK" "Scan completed in     : $($sw.ElapsedMilliseconds) ms"

    Write-StepHeader -Step 2 -Total $totalSteps -Title $(if ($InspectProtectedOnly) { "Protected & Kept-In-Place Items" } else { "Review Sort Plan" })

    if ($InspectProtectedOnly) {
        if ($keptItems.Count -eq 0) {
            Write-Status "OK" "No protected, locked, or skipped items detected." "Green"
        } else {
            $keptItems | Sort-Object Status, Type, Name | Format-Table -AutoSize
        }
        return
    }

    $totalFilesPlanned = @($plan | Where-Object { -not $_.IsFolder }).Count
    $totalFoldersPlanned = @($plan | Where-Object { $_.IsFolder }).Count

    Write-Host "  Source      : $SrcPath"
    Write-Host "  Destination : $DestPath"
    Write-Host "  To organize : $($plan.Count) item(s) ($totalFilesPlanned file(s), $totalFoldersPlanned folder(s)) into $($stats.Count) folder(s)"
    Write-Host "  Kept safely : $($keptItems.Count) item(s) | Ignored system entries: $silentSkipped"
    Write-Host ""

    if ($plan.Count -eq 0) {
        Write-Status "OK" "Nothing new to sort." "Yellow"
        if ($keptItems.Count -gt 0) {
            Write-Host ""
            Write-Host "  Items kept in place:" -ForegroundColor DarkYellow
            $keptItems | Format-Table -AutoSize
        }
        return
    }

    $summary = foreach ($key in $stats.Keys) {
        [pscustomobject]@{
            TargetFolder = $key
            Files        = $stats[$key].Files
            Folders      = $stats[$key].Folders
            Total        = $stats[$key].Files + $stats[$key].Folders
            FilesMB      = [math]::Round($stats[$key].Bytes / 1MB, 2)
        }
    }
    $summary | Sort-Object -Property @{Expression = "Total"; Descending = $true}, TargetFolder | Format-Table -AutoSize

    if ($keptItems.Count -gt 0) {
        Write-Host "  Items safely kept in place:" -ForegroundColor DarkYellow
        $limit = if ($DryRun) { $keptItems.Count } else { 15 }
        $keptItems | Select-Object -First $limit | Format-Table -AutoSize
        if (-not $DryRun -and $keptItems.Count -gt 15) {
            Write-Host "  ... and $($keptItems.Count - 15) more. Run with -Preview to see all." -ForegroundColor DarkGray
        }
    }

    if ($DryRun) {
        Write-Host ""
        Write-Host "  Preview sample (up to 60 planned moves):" -ForegroundColor Yellow
        $plan | Select-Object -First 60 Type, Name, Category, Reason | Format-Table -AutoSize
        Write-Status "OK" "Preview complete. No folders were created and nothing was moved." "Yellow"
        return
    }

    if (-not $NoPrompt) {
        Write-Host ""
        $confirm = Read-Host "  Proceed to create folders and move $totalFilesPlanned file(s) and $totalFoldersPlanned folder(s)? (Y/N)"
        if ($confirm -notmatch '^(y|yes)$') {
            Write-Status "SKIP" "Cancelled. Nothing was changed." "Yellow"
            return
        }
    }

    Write-StepHeader -Step 3 -Total $totalSteps -Title "Creating Folders & Moving Items"

    $moveSw = [System.Diagnostics.Stopwatch]::StartNew()
    $createdDirs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $movedLog = [System.Collections.Generic.List[object]]::new()
    $movedCount = 0
    $failedCount = 0

    foreach ($item in $plan) {
        if ($createdDirs.Add($item.TargetDir)) {
            if (-not [System.IO.Directory]::Exists($item.TargetDir)) {
                $null = [System.IO.Directory]::CreateDirectory($item.TargetDir)
            }
        }

        $destItem = Get-UniqueDestinationPath -Directory $item.TargetDir -ItemName $item.Name -IsFolder $item.IsFolder
        try {
            Move-EntryFast -From $item.Source -To $destItem -SameVolume $sameVolume -IsFolder $item.IsFolder
            $movedLog.Add([pscustomobject]@{
                Type        = $item.Type
                Source      = $item.Source
                Destination = $destItem
                Category    = $item.Category
            })
            $movedCount++
        } catch [System.UnauthorizedAccessException] {
            Write-Status "!" "Skipped '$($item.Name)' (in use or permission denied; check resmon -> Associated Handles)." "Yellow"
            $failedCount++
        } catch [System.IO.IOException] {
            Write-Status "!" "Skipped '$($item.Name)' (locked by another app or disk error: $($_.Exception.Message))." "Yellow"
            $failedCount++
        } catch {
            Write-Status "!" "Skipped '$($item.Name)': $($_.Exception.Message)" "Yellow"
            $failedCount++
        }
    }
    $moveSw.Stop()

    $logPath = ""
    if ($movedLog.Count -gt 0) {
        $logDir = [System.IO.Path]::Combine($DestPath, "_SortLogs")
        if (-not [System.IO.Directory]::Exists($logDir)) {
            $null = [System.IO.Directory]::CreateDirectory($logDir)
        }
        $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
        $logPath = [System.IO.Path]::Combine($logDir, "move_log_$stamp.csv")
        $movedLog | Export-Csv -LiteralPath $logPath -NoTypeInformation -Encoding UTF8
    }

    Write-Host ""
    Write-Status "OK" "Finished in $($moveSw.ElapsedMilliseconds) ms | Moved: $movedCount | Skipped/Failed: $failedCount | Protected/Kept: $($keptItems.Count)" "Green"
    if ($logPath) {
        Write-Host "       Undo log : $logPath" -ForegroundColor DarkGray
        if ($Script:IsRemoteRun) {
            Write-Host "       Undo cmd : Option [8] in menu, or run the remote URL with -UndoLast" -ForegroundColor DarkGray
        } else {
            Write-Host "       Undo cmd : .\SmartSort.ps1 -UndoLast" -ForegroundColor DarkGray
        }
    }
}

function Invoke-UndoSort {
    param(
        [string]$SrcPath,
        [string]$DestPath,
        [string]$SpecificLog = ""
    )

    Write-StepHeader -Step 1 -Total 2 -Title "Locating Undo Log"

    $resolvedLog = ""
    if ($SpecificLog) {
        $resolvedLog = Resolve-SafePath $SpecificLog
        if (-not [System.IO.File]::Exists($resolvedLog)) {
            throw "Undo log not found: $resolvedLog"
        }
    } else {
        $logs = @(Get-UndoLogFiles -CandidateRoots @($DestPath, $SrcPath))
        if ($logs.Count -eq 0) {
            throw "No undo logs found under '_SortLogs' in '$DestPath' or '$SrcPath'."
        }
        $resolvedLog = $logs[0].FullName
    }

    Write-Status "OK" "Using log: $resolvedLog"

    $entries = @(Import-Csv -LiteralPath $resolvedLog)
    if ($entries.Count -eq 0) {
        Write-Status "OK" "Undo log is empty. Nothing to restore." "Yellow"
        return
    }
    [array]::Reverse($entries)

    Write-StepHeader -Step 2 -Total 2 -Title "Restoring Items & Cleaning Empty Folders"

    $logDir = [System.IO.Path]::GetDirectoryName($resolvedLog)
    $sortRoot = [System.IO.Path]::GetDirectoryName($logDir)
    $sortRootWithSep = if ($sortRoot) { $sortRoot.TrimEnd('\') + '\' } else { "" }
    $dirsToCleanup = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    $restored = 0
    $skipped = 0

    foreach ($row in $entries) {
        $isFolder = $false
        if ($row.PSObject.Properties["Type"] -and $row.Type -eq "Folder") {
            $isFolder = $true
        } elseif ([System.IO.Directory]::Exists($row.Destination)) {
            $isFolder = $true
        }

        $exists = if ($isFolder) {
            [System.IO.Directory]::Exists($row.Destination)
        } else {
            [System.IO.File]::Exists($row.Destination)
        }

        if (-not $exists) {
            $skipped++
            continue
        }

        $origDir = [System.IO.Path]::GetDirectoryName($row.Source)
        if (-not [System.IO.Directory]::Exists($origDir)) {
            $null = [System.IO.Directory]::CreateDirectory($origDir)
        }
        $origName = [System.IO.Path]::GetFileName($row.Source)
        $restoreTo = Get-UniqueDestinationPath -Directory $origDir -ItemName $origName -IsFolder $isFolder
        $sameVol = ([System.IO.Path]::GetPathRoot($row.Destination) -ieq [System.IO.Path]::GetPathRoot($restoreTo))
        $destParent = [System.IO.Path]::GetDirectoryName($row.Destination)

        try {
            Move-EntryFast -From $row.Destination -To $restoreTo -SameVolume $sameVol -IsFolder $isFolder
            $restored++

            $curr = $destParent
            for ($lvl = 0; $lvl -lt 3; $lvl++) {
                if (-not $curr -or -not $sortRootWithSep) { break }
                if ($curr.StartsWith($sortRootWithSep, [System.StringComparison]::OrdinalIgnoreCase) -and $curr -ine $logDir) {
                    $null = $dirsToCleanup.Add($curr)
                    $curr = [System.IO.Path]::GetDirectoryName($curr)
                } else {
                    break
                }
            }
        } catch {
            Write-Status "!" "Could not restore '$($row.Destination)': $($_.Exception.Message)" "Yellow"
            $skipped++
        }
    }

    $removedDirs = 0
    foreach ($dir in ($dirsToCleanup | Sort-Object Length -Descending)) {
        try {
            if ([System.IO.Directory]::Exists($dir) -and
                [System.IO.Directory]::GetFileSystemEntries($dir).Length -eq 0) {
                [System.IO.Directory]::Delete($dir, $false)
                $removedDirs++
            }
        } catch {
            # Leave folder if locked or non-empty
        }
    }

    Write-Status "OK" "Undo complete | Restored: $restored | Skipped: $skipped | Empty folders removed: $removedDirs" "Green"
}

function Invoke-IgnoreManager {
    param([string]$SrcPath)
    $ignoreFile = Get-IgnoreFilePath -SourceDir $SrcPath

    while ($true) {
        Write-Host ""
        Write-Line -Char "-" -Color "DarkCyan"
        Write-Host "  Ignore List Manager ($ignoreFile)" -ForegroundColor Cyan
        Write-Line -Char "-" -Color "DarkCyan"

        $rules = @(Get-IgnorePatterns -SourceDir $SrcPath -ExtraList @())
        if ($rules.Count -eq 0) {
            Write-Host "  (No custom ignore rules yet)" -ForegroundColor DarkGray
        } else {
            for ($i = 0; $i -lt $rules.Count; $i++) {
                Write-Host "    $($i + 1). $($rules[$i])"
            }
        }

        Write-Host ""
        Write-Host "  [A] Add file/folder name or wildcard (e.g. my-vm* or notes.pdf)"
        Write-Host "  [R] Remove a rule by number"
        Write-Host "  [O] Open .smartsort-ignore.txt in Notepad"
        Write-Host "  [B] Back to main menu"
        $choice = (Read-Host "  Select option").Trim().ToUpper()

        switch ($choice) {
            "A" {
                $newItem = (Remove-OuterQuotes (Read-Host "  Enter name or wildcard to ignore")).Trim()
                if ($newItem) {
                    if (-not [System.IO.File]::Exists($ignoreFile)) {
                        "# SmartSort-PS Ignore List (one name or wildcard per line)" | Out-File -LiteralPath $ignoreFile -Encoding UTF8
                    }
                    Add-Content -LiteralPath $ignoreFile -Value $newItem -Encoding UTF8
                    Write-Status "OK" "Added '$newItem' to ignore list." "Green"
                }
            }
            "R" {
                if ($rules.Count -eq 0) { continue }
                $idxText = (Read-Host "  Enter rule number to remove").Trim()
                $idx = 0
                if ([int]::TryParse($idxText, [ref]$idx) -and $idx -ge 1 -and $idx -le $rules.Count) {
                    $updated = @("# SmartSort-PS Ignore List (one name or wildcard per line)")
                    for ($i = 0; $i -lt $rules.Count; $i++) {
                        if ($i -ne ($idx - 1)) { $updated += $rules[$i] }
                    }
                    $updated | Out-File -LiteralPath $ignoreFile -Encoding UTF8
                    Write-Status "OK" "Removed rule #$idx." "Green"
                } else {
                    Write-Status "!" "Invalid number." "Yellow"
                }
            }
            "O" {
                if (-not [System.IO.File]::Exists($ignoreFile)) {
                    "# SmartSort-PS Ignore List (one name or wildcard per line)" | Out-File -LiteralPath $ignoreFile -Encoding UTF8
                }
                Start-Process notepad.exe -ArgumentList "`"$ignoreFile`""
            }
            "B" { return }
        }
    }
}

# ==============================================================================
#  LOCATION & DRIVE SELECTOR (USER LIBRARIES + USB PENDRIVES + NON-C: DRIVES)
# ==============================================================================

function Select-SortLocation {
    param([string]$CurrentSource)

    $libraryKeys = @("Downloads", "Documents", "Pictures", "Music", "Videos")
    $libraries = foreach ($key in $libraryKeys) {
        $resolved = Get-KnownUserFolder -FolderKey $key
        [pscustomobject]@{
            Name   = $key
            Path   = $resolved
            Exists = [System.IO.Directory]::Exists($resolved)
        }
    }

    $drives = @(Get-NonCDrives)

    Write-Host ""
    Write-Line -Char "=" -Color "Cyan"
    Write-Host "  CHOOSE WHICH LOCATION OR DRIVE TO SORT" -ForegroundColor Cyan
    Write-Line -Char "=" -Color "Cyan"
    Write-Host "  Current : $CurrentSource" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  WINDOWS USER FOLDERS:" -ForegroundColor Yellow

    for ($i = 0; $i -lt $libraries.Count; $i++) {
        $lib = $libraries[$i]
        $num = $i + 1
        $tag = if ($lib.Exists) { "" } else { " [Not Found]" }
        Write-Host ("    [{0}] {1,-10} -> {2}{3}" -f $num, $lib.Name, $lib.Path, $tag)
    }

    Write-Host ""
    Write-Host "  PENDRIVES & OTHER DRIVES (NON-C:):" -ForegroundColor Yellow
    if ($drives.Count -eq 0) {
        Write-Host "    (No pendrive or non-C: drive detected right now)" -ForegroundColor DarkGray
    } else {
        for ($j = 0; $j -lt $drives.Count; $j++) {
            $drv = $drives[$j]
            $num = $libraries.Count + $j + 1
            Write-Host ("    [{0}] {1,-10} -> {2} ({3}, {4}/{5} GB free)" -f $num, $drv.Root, $drv.Label, $drv.Type, $drv.FreeGB, $drv.TotalGB)
        }
    }

    Write-Host ""
    Write-Host "  OTHER:" -ForegroundColor DarkCyan
    Write-Host "    [C] Enter Custom Folder Path"
    Write-Host "    [B] Back to Main Menu"
    Write-Line -Char "-" -Color "DarkCyan"

    $maxOption = $libraries.Count + $drives.Count
    $choice = (Read-Host "  Select location [1-$maxOption, C, B]").Trim().ToUpper()

    if ($choice -eq "B" -or -not $choice) {
        return $null
    }

    if ($choice -eq "C") {
        $custom = Read-Host "  Enter full folder or drive path (quotes OK)"
        if (-not $custom) { return $null }
        $candidate = Resolve-SafePath $custom
        if (-not [System.IO.Directory]::Exists($candidate)) {
            throw "Folder does not exist: $candidate"
        }
        return $candidate
    }

    $pickedNum = 0
    if (-not [int]::TryParse($choice, [ref]$pickedNum) -or $pickedNum -lt 1 -or $pickedNum -gt $maxOption) {
        throw "Invalid choice '$choice'."
    }

    # Picked a Windows library (1..5)
    if ($pickedNum -le $libraries.Count) {
        $chosenLib = $libraries[$pickedNum - 1]
        if (-not $chosenLib.Exists) {
            throw "$($chosenLib.Name) folder was not found at: $($chosenLib.Path)"
        }
        return $chosenLib.Path
    }

    # Picked a Pendrive / non-C: drive -> ask Root vs Subfolder
    $chosenDrive = $drives[$pickedNum - $libraries.Count - 1]
    $driveRoot = Resolve-SafePath $chosenDrive.Root

    Write-Host ""
    Write-Host "  Selected Drive: $driveRoot ($($chosenDrive.Label) - $($chosenDrive.Type))" -ForegroundColor Cyan
    Write-Host "    [1] Sort entire drive root ($driveRoot)"
    Write-Host "    [2] Pick a specific folder inside $driveRoot"
    $scope = (Read-Host "  Choose scope [1-2, default=1]").Trim()

    if ($scope -eq "2") {
        $subDirs = @(Get-ChildItem -LiteralPath $driveRoot -Directory -ErrorAction SilentlyContinue |
                     Where-Object {
                         -not $Script:SystemFolderNames.Contains($_.Name) -and
                         $_.Name -ne "_SortLogs" -and
                         $_.Name -notmatch '^FOUND\.\d{3}$'
                     })

        if ($subDirs.Count -gt 0) {
            Write-Host ""
            Write-Host "  Folders on ${driveRoot}:" -ForegroundColor Yellow
            for ($k = 0; $k -lt $subDirs.Count; $k++) {
                Write-Host "    [$($k + 1)] $($subDirs[$k].Name)"
            }
            Write-Host "    [M] Type a manual subfolder path"
            $subPick = (Read-Host "  Choose folder [1-$($subDirs.Count), M]").Trim().ToUpper()

            $subIdx = 0
            if ([int]::TryParse($subPick, [ref]$subIdx) -and $subIdx -ge 1 -and $subIdx -le $subDirs.Count) {
                return (Resolve-SafePath $subDirs[$subIdx - 1].FullName)
            }
        }

        $rel = (Remove-OuterQuotes (Read-Host "  Enter folder path inside $driveRoot (e.g. Photos\2026)")).Trim()
        if (-not $rel) { return $driveRoot }
        $combined = if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { [System.IO.Path]::Combine($driveRoot, $rel) }
        $resolvedSub = Resolve-SafePath $combined
        if (-not [System.IO.Directory]::Exists($resolvedSub)) {
            throw "Folder does not exist: $resolvedSub"
        }
        return $resolvedSub
    }

    return $driveRoot
}

# ==============================================================================
#  INTERACTIVE STEP-BY-STEP MENU
# ==============================================================================

function Start-InteractiveMenu {
    param(
        [string]$InitialSource,
        [string]$InitialDest
    )
    $currentSource = $InitialSource
    $currentDest   = $InitialDest

    while ($true) {
        $undoCount = @(Get-UndoLogFiles -CandidateRoots @($currentDest, $currentSource)).Count
        $ignoreCount = @(Get-IgnorePatterns -SourceDir $currentSource -ExtraList $IgnoreList).Count
        $otherDrivesCount = @(Get-NonCDrives).Count

        Clear-Host
        Write-Line -Char "=" -Color "Cyan"
        Write-Host "    SMARTSORT-PS  v$Script:Version  |  Smart Windows File Organizer" -ForegroundColor Cyan
        Write-Line -Char "=" -Color "Cyan"
        Write-Host "  Active Target : $currentSource" -ForegroundColor White
        Write-Host "  Destination   : $(if ($currentDest -ieq $currentSource) { "$currentDest (Sort in place)" } else { $currentDest })" -ForegroundColor White
        Write-Host "  Safety Guards : Shortcuts + VMware/VBox + Python venv + Locks" -ForegroundColor DarkGray
        Write-Host "  Other Drives  : $otherDrivesCount detected   |   Undo Logs: $undoCount   |   Ignore Rules: $ignoreCount" -ForegroundColor DarkGray
        Write-Line -Char "-" -Color "DarkCyan"
        Write-Host ""
        Write-Host "  STEP-BY-STEP WORKFLOW:" -ForegroundColor Yellow
        Write-Host "    [1] Choose Location to Sort   (Downloads, Docs, Media, USB/Drives)"
        Write-Host "    [2] Preview Sort Plan         (Dry-run scan, moves nothing)"
        Write-Host "    [3] Smart Sort Now            (Sort files & safe folders in place)"
        Write-Host "    [4] Smart Sort to Folder      (Send sorted files to custom folder)"
        Write-Host ""
        Write-Host "  MORE OPTIONS:" -ForegroundColor DarkCyan
        Write-Host "    [5] Sort Files Only           (Leave all folders untouched)"
        Write-Host "    [6] Inspect Protected Items   (See why apps/VMs/files stay put)"
        Write-Host "    [7] Manage Ignore List        (.smartsort-ignore.txt)"
        Write-Host "    [8] Undo Last Sort            (Restore items & clean empty dirs)"
        Write-Host "    [9] Undo from Log File        (Paste CSV path)"
        Write-Host "    [0] Exit"
        Write-Host ""
        Write-Line -Char "=" -Color "Cyan"

        $pick = (Read-Host "  Choose an option [1-9, 0]").Trim()

        try {
            switch ($pick) {
                "1" {
                    $newSource = Select-SortLocation -CurrentSource $currentSource
                    if ($newSource) {
                        $currentSource = $newSource
                        $currentDest   = $newSource
                        Write-Status "OK" "Active target set to: $currentSource" "Green"
                        Start-Sleep -Milliseconds 750
                    }
                }
                "2" {
                    Invoke-SmartSort -SrcPath $currentSource -DestPath $currentDest -DryRun -NoFolders:$SkipFolders -MixedFolders:$IncludeMixedFolders -AllowProtected:$MoveProtected -ExtraIgnore $IgnoreList -ScanMaxFiles $MaxFolderScanFiles -ScanMaxDepth $MaxFolderScanDepth
                    Wait-ForEnter
                }
                "3" {
                    Invoke-SmartSort -SrcPath $currentSource -DestPath $currentDest -NoFolders:$SkipFolders -MixedFolders:$IncludeMixedFolders -AllowProtected:$MoveProtected -ExtraIgnore $IgnoreList -ScanMaxFiles $MaxFolderScanFiles -ScanMaxDepth $MaxFolderScanDepth
                    Wait-ForEnter
                }
                "4" {
                    $custom = Read-Host "  Enter destination folder path (quotes OK)"
                    if ($custom) {
                        $resolvedDest = Resolve-SafePath $custom
                        Invoke-SmartSort -SrcPath $currentSource -DestPath $resolvedDest -NoFolders:$SkipFolders -MixedFolders:$IncludeMixedFolders -AllowProtected:$MoveProtected -ExtraIgnore $IgnoreList -ScanMaxFiles $MaxFolderScanFiles -ScanMaxDepth $MaxFolderScanDepth
                        $currentDest = $resolvedDest
                    }
                    Wait-ForEnter
                }
                "5" {
                    Invoke-SmartSort -SrcPath $currentSource -DestPath $currentDest -NoFolders -ExtraIgnore $IgnoreList -ScanMaxFiles $MaxFolderScanFiles -ScanMaxDepth $MaxFolderScanDepth
                    Wait-ForEnter
                }
                "6" {
                    Invoke-SmartSort -SrcPath $currentSource -DestPath $currentDest -InspectProtectedOnly -AllowProtected:$false -ExtraIgnore $IgnoreList -ScanMaxFiles $MaxFolderScanFiles -ScanMaxDepth $MaxFolderScanDepth
                    Wait-ForEnter
                }
                "7" {
                    Invoke-IgnoreManager -SrcPath $currentSource
                }
                "8" {
                    Invoke-UndoSort -SrcPath $currentSource -DestPath $currentDest
                    Wait-ForEnter
                }
                "9" {
                    $logInput = Read-Host "  Paste full path to move_log_*.csv (quotes OK)"
                    if ($logInput) {
                        Invoke-UndoSort -SrcPath $currentSource -DestPath $currentDest -SpecificLog $logInput
                    }
                    Wait-ForEnter
                }
                "0" {
                    Write-Host "  Bye!" -ForegroundColor Cyan
                    return
                }
                default {
                    Write-Status "!" "Please enter a number from 0 to 9." "Yellow"
                    Start-Sleep -Milliseconds 900
                }
            }
        } catch {
            Write-Host ""
            Write-Status "!" "$($_.Exception.Message)" "Red"
            Wait-ForEnter
        }
    }
}

# ==============================================================================
#  ENTRY POINT
# ==============================================================================

try {
    $resolvedSource = if ($SourcePath) {
        Resolve-SafePath $SourcePath
    } elseif ($Target) {
        Resolve-TargetPreset -PresetName $Target
    } else {
        Get-KnownUserFolder -FolderKey "Downloads"
    }

    $resolvedDest = if ($DestinationPath) {
        Resolve-SafePath $DestinationPath
    } else {
        $resolvedSource
    }

    if ($UndoLast -or $UndoLog) {
        Invoke-UndoSort -SrcPath $resolvedSource -DestPath $resolvedDest -SpecificLog $UndoLog
        if (-not $Script:IsRemoteRun) { exit 0 }
        return
    }

    $onlyTargetPassed = ($PSBoundParameters.Count -eq 1 -and $PSBoundParameters.ContainsKey("Target"))
    if ($Menu -or $PSBoundParameters.Count -eq 0 -or $onlyTargetPassed) {
        Start-InteractiveMenu -InitialSource $resolvedSource -InitialDest $resolvedDest
        if (-not $Script:IsRemoteRun) { exit 0 }
        return
    }

    Invoke-SmartSort `
        -SrcPath $resolvedSource `
        -DestPath $resolvedDest `
        -DryRun:$Preview `
        -NoPrompt:$Force `
        -NoFolders:$SkipFolders `
        -MixedFolders:$IncludeMixedFolders `
        -AllowProtected:$MoveProtected `
        -ExtraIgnore $IgnoreList `
        -ScanMaxFiles $MaxFolderScanFiles `
        -ScanMaxDepth $MaxFolderScanDepth
} catch {
    Write-Host ""
    Write-Status "!" "$($_.Exception.Message)" "Red"
    if (-not $Script:IsRemoteRun) { exit 1 }
} finally {
    $ErrorActionPreference = $Script:PrevErrorAction
}
