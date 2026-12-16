# ==============================================================================
# PowerShell Profile - Catppuccin Mocha Aesthetic & Modern Productivity
# Target: Microsoft.PowerShell_profile.ps1 (Compatible with PS 5.1 and PS 7+)
# ==============================================================================

# ------------------------------------------------------------------------------
# 0. Bootstrap: Centralized State, Section Timing & Fast Command Lookup
# ------------------------------------------------------------------------------
# Single global state container avoids polluting global '$' tab-completion with
# dozens of internal variables and keeps 'reload' 100% consistent across scopes.
if (-not ($global:__Profile -is [hashtable])) {
    $global:__Profile = @{}
}

$global:__Profile.Version        = '2026.12.14'
$global:__Profile.Times          = [ordered]@{}
$global:__Profile.CmdCache       = @{}
$global:__Profile.SectionWatch   = [System.Diagnostics.Stopwatch]::StartNew()
$global:__Profile.FastfetchConf  = Join-Path $env:USERPROFILE '.config\fastfetch\config.jsonc'
$global:__Profile.CacheDir       = Join-Path $env:LOCALAPPDATA 'pwsh-profile-cache'

function Mark-ProfileSection {
    param([Parameter(Mandatory = $true)][string]$Name)
    $global:__Profile.Times[$Name] = [math]::Round($global:__Profile.SectionWatch.Elapsed.TotalMilliseconds, 1)
    $global:__Profile.SectionWatch.Restart()
}

# Fast cached command lookup:
# Defaults to '-CommandType Application' for CLI binaries so missing optional tools
# never trigger slow PSModulePath auto-discovery scans across disk during startup.
function Test-HasCommand {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$AnyType
    )
    $cache = $global:__Profile.CmdCache
    if (-not $cache.ContainsKey($Name)) {
        if ($AnyType) {
            $cache[$Name] = [bool](Get-Command $Name -TotalCount 1 -ErrorAction SilentlyContinue)
        } else {
            $cache[$Name] = [bool](Get-Command $Name -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue)
        }
    }
    return $cache[$Name]
}

# Disk-backed init script cache for stateless CLI tools (e.g., zoxide).
# Automatically invalidates whenever the binary timestamp or profile version changes.
function Get-CachedInitScript {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][scriptblock]$Generator
    )
    $cmd = Get-Command $Executable -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue
    if (-not $cmd) { return $null }

    $cacheDir  = $global:__Profile.CacheDir
    $psMajor   = $PSVersionTable.PSVersion.Major
    $cacheFile = Join-Path $cacheDir "$Name-ps$psMajor.ps1"
    $stampFile = Join-Path $cacheDir "$Name-ps$psMajor.stamp"

    $exeTicks = try { [System.IO.File]::GetLastWriteTimeUtc($cmd.Source).Ticks.ToString() } catch { '0' }
    $expectedStamp = "$($cmd.Source)|$exeTicks|$($global:__Profile.Version)"

    $needsRegen = $true
    if ([System.IO.File]::Exists($cacheFile) -and [System.IO.File]::Exists($stampFile)) {
        $savedStamp = try { [System.IO.File]::ReadAllText($stampFile).Trim() } catch { '' }
        if ($savedStamp -eq $expectedStamp) { $needsRegen = $false }
    }

    if ($needsRegen) {
        try {
            if (-not [System.IO.Directory]::Exists($cacheDir)) {
                [void][System.IO.Directory]::CreateDirectory($cacheDir)
            }
            $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
            $initCode  = (& $Generator | Out-String)
            if ([string]::IsNullOrWhiteSpace($initCode)) { return $null }
            [System.IO.File]::WriteAllText($cacheFile, $initCode, $utf8NoBom)
            [System.IO.File]::WriteAllText($stampFile, $expectedStamp, $utf8NoBom)
        } catch {
            return $null
        }
    }

    return $cacheFile
}

# Shared ANSI Escape + Catppuccin Mocha Palette (Pure 7-bit ASCII source for PS 5.1 safety)
$esc = [char]27
$global:__Profile.Esc = $esc
$global:__Profile.Catppuccin = @{
    Rosewater = "$esc[38;2;245;224;220m" # #F5E0DC
    Pink      = "$esc[38;2;245;194;231m" # #F5C2E7
    Mauve     = "$esc[38;2;203;166;247m" # #CBA6F7
    Red       = "$esc[38;2;243;139;168m" # #F38BA8
    Peach     = "$esc[38;2;250;179;135m" # #FAB387
    Yellow    = "$esc[38;2;249;226;175m" # #F9E2AF
    Green     = "$esc[38;2;166;227;161m" # #A6E3A1
    Teal      = "$esc[38;2;148;226;213m" # #94E2D5
    Sky       = "$esc[38;2;137;220;235m" # #89DCEB
    Lavender  = "$esc[38;2;180;190;254m" # #B4BEFE
    Overlay0  = "$esc[38;2;108;112;134m" # #6C7086
    Reset     = "$esc[0m"
}

# Cache Administrator elevation status once per session
if ($null -eq $global:__Profile.IsAdmin) {
    $global:__Profile.IsAdmin = try {
        $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]$identity
        $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { $false }
}

Mark-ProfileSection "0. Bootstrap & Caching"

# ------------------------------------------------------------------------------
# 1. UTF-8 Console Encoding (No-Spawn Pure .NET)
# ------------------------------------------------------------------------------
try {
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [Console]::InputEncoding  = $utf8NoBom
    [Console]::OutputEncoding = $utf8NoBom
    $OutputEncoding           = $utf8NoBom
} catch {}

Mark-ProfileSection "1. UTF-8 Console Encoding"

# ------------------------------------------------------------------------------
# 2. Interactive Banner & Fastfetch (Skips IDEs, Reloads & -Command Invocations)
# ------------------------------------------------------------------------------
$cliArgs = [Environment]::GetCommandLineArgs()
$hasStartupCmd = $false
foreach ($arg in $cliArgs) {
    if ($arg -match '^-(c|command|f|file|encodedcommand|ec)$') {
        $hasStartupCmd = $true
        break
    }
}

$isInteractiveBanner = (
    -not $global:__Profile.LoadedOnce -and
    -not $hasStartupCmd -and
    [Environment]::UserInteractive -and
    -not [Console]::IsOutputRedirected -and
    -not [Console]::IsInputRedirected -and
    $env:TERM_PROGRAM -notin @('vscode', 'cursor', 'windsurf') -and
    $env:PWSH_NO_BANNER -ne '1'
)

if ($isInteractiveBanner) {
    try { [Console]::Clear() } catch {}

    if (Test-HasCommand 'fastfetch') {
        if ([System.IO.File]::Exists($global:__Profile.FastfetchConf)) {
            fastfetch -c $global:__Profile.FastfetchConf
        } else {
            fastfetch
        }
    }

    # Pure .NET version-stamp check (avoids slow file-provider cmdlets on startup)
    try {
        $stampDir  = Join-Path $env:USERPROFILE '.config\pwsh'
        $stampFile = Join-Path $stampDir '.profile-version'
        if (-not [System.IO.Directory]::Exists($stampDir)) {
            [void][System.IO.Directory]::CreateDirectory($stampDir)
        }
        $lastVersion = if ([System.IO.File]::Exists($stampFile)) {
            [System.IO.File]::ReadAllText($stampFile).Trim()
        } else { $null }

        $curVer = $global:__Profile.Version
        if ($lastVersion -and $lastVersion -ne $curVer) {
            $c = $global:__Profile.Catppuccin
            Write-Host "$($c.Peach)[Profile]$($c.Reset) Updated: $lastVersion -> $curVer"
        }
        if ($lastVersion -ne $curVer) {
            [System.IO.File]::WriteAllText($stampFile, $curVer, [System.Text.UTF8Encoding]::new($false))
        }
    } catch {}
}

$global:__Profile.LoadedOnce = $true

Mark-ProfileSection "2. Interactive Banner & Fastfetch"

# ------------------------------------------------------------------------------
# 3. PSReadLine: Keybindings, Predictions, FZF & Catppuccin Highlighting
# ------------------------------------------------------------------------------
if (Test-HasCommand 'Set-PSReadLineOption' -AnyType) {
    try {
        $c = $global:__Profile.Catppuccin

        Set-PSReadLineOption `
            -EditMode Windows `
            -HistoryNoDuplicates:$true `
            -HistorySearchCursorMovesToEnd:$true `
            -MaximumHistoryCount 10000 `
            -BellStyle None

        # Up/Down arrows: Prefix-filtered history search
        Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
        Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

        # Tab & Completion Ergonomics
        Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
        Set-PSReadLineKeyHandler -Key "Alt+Backspace" -Function BackwardKillWord

        # Base Catppuccin Mocha Syntax Colors (Compatible with PSReadLine 2.0 on PS 5.1)
        $syntaxColors = @{
            Command   = $c.Sky
            Parameter = $c.Mauve
            Operator  = $c.Teal
            Variable  = $c.Rosewater
            String    = $c.Green
            Number    = $c.Peach
            Type      = $c.Yellow
            Comment   = $c.Overlay0
            Error     = $c.Red
        }

        # Predictive IntelliSense (Guarded for PSReadLine 2.2+ so PS 5.1 colors never fail)
        $psr = Get-Module PSReadLine
        if ($psr -and $psr.Version -ge [Version]'2.2.0') {
            $syntaxColors['InlinePrediction'] = $c.Overlay0
            try {
                Set-PSReadLineOption -PredictionSource HistoryAndPlugin -ErrorAction Stop
            } catch {
                try { Set-PSReadLineOption -PredictionSource History } catch {}
            }
            try { Set-PSReadLineOption -PredictionViewStyle InlineView } catch {}

            # Auto-type & prediction navigation
            Set-PSReadLineKeyHandler -Key RightArrow -Function ForwardChar
            Set-PSReadLineKeyHandler -Key "Ctrl+f" -Function ForwardWord
            Set-PSReadLineKeyHandler -Key "Ctrl+RightArrow" -Function ForwardWord
            Set-PSReadLineKeyHandler -Key "Ctrl+Space" -Function MenuComplete
            Set-PSReadLineKeyHandler -Key F2 -Function SwitchPredictionView
        }

        Set-PSReadLineOption -Colors $syntaxColors

        # Quick Auto-Type Snippet Chords
        Set-PSReadLineKeyHandler -Chord "Alt+g" -BriefDescription "GitStatus" -ScriptBlock {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert("git status")
        }
        Set-PSReadLineKeyHandler -Chord "Alt+c" -BriefDescription "OpenVSCode" -ScriptBlock {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert("code .")
        }
        Set-PSReadLineKeyHandler -Chord "Alt+u" -BriefDescription "UvRun" -ScriptBlock {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert("uv run ")
        }
        Set-PSReadLineKeyHandler -Chord "Alt+r" -BriefDescription "ReloadProfile" -ScriptBlock {
            [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert('. (Get-ActiveProfilePath)')
            [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
        }

        # Optional FZF Keybindings: Ctrl+r (fuzzy history) & Alt+t (fuzzy file insert)
        if (Test-HasCommand 'fzf') {
            Set-PSReadLineKeyHandler -Chord "Ctrl+r" -BriefDescription "FzfHistory" -ScriptBlock {
                $line = $null; $cursor = $null
                [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
                $histPath = (Get-PSReadLineOption).HistorySavePath
                if ([System.IO.File]::Exists($histPath)) {
                    $lines = [System.IO.File]::ReadAllLines($histPath)
                    [array]::Reverse($lines)
                    $selected = $lines | Select-Object -Unique |
                        fzf --height=40% --layout=reverse --border --query="$line" --prompt="History > "
                    if ($selected) {
                        [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
                        [Microsoft.PowerShell.PSConsoleReadLine]::Insert($selected)
                    }
                }
            }
            Set-PSReadLineKeyHandler -Chord "Alt+t" -BriefDescription "FzfFileInsert" -ScriptBlock {
                $pick = if (Test-HasCommand 'fd') {
                    fd --type f --hidden --exclude .git | fzf --height=40% --layout=reverse --border --prompt="File > "
                } else {
                    Get-ChildItem -Recurse -File -ErrorAction SilentlyContinue |
                        ForEach-Object { $_.FullName } |
                        fzf --height=40% --layout=reverse --border --prompt="File > "
                }
                if ($pick) {
                    $formatted = if ($pick -match '\s') { "`"$pick`"" } else { $pick }
                    [Microsoft.PowerShell.PSConsoleReadLine]::Insert($formatted)
                }
            }
        }

        # Optional one-time starter command seed ($env:PWSH_SEED_HISTORY = '1')
        if ($env:PWSH_SEED_HISTORY -eq '1') {
            try {
                $histFile   = (Get-PSReadLineOption).HistorySavePath
                $markerFile = Join-Path (Split-Path $histFile -Parent) '.seeded'
                if ($histFile -and -not [System.IO.File]::Exists($markerFile)) {
                    $histDir = Split-Path $histFile -Parent
                    if (-not [System.IO.Directory]::Exists($histDir)) {
                        [void][System.IO.Directory]::CreateDirectory($histDir)
                    }
                    $starterSeeds = @(
                        'git status',
                        'git add -A',
                        'git commit -m "update"',
                        'git push origin main',
                        'git pull --rebase',
                        'git log --oneline -n 10',
                        'winget upgrade --all',
                        'winget search',
                        'uv pip install -r requirements.txt',
                        'python -m venv .venv',
                        'npm run dev',
                        'npm install',
                        'code .'
                    )
                    $existing = if ([System.IO.File]::Exists($histFile)) { [System.IO.File]::ReadAllLines($histFile) } else { @() }
                    $toAdd = $starterSeeds | Where-Object { $_ -notin $existing }
                    if ($toAdd) { $toAdd | Out-File -FilePath $histFile -Append -Encoding utf8 }
                    New-Item -ItemType File -Path $markerFile -Force | Out-Null
                }
            } catch {}
        }
    } catch {}
}

# ------------------------------------------------------------------------------
# 3.1 Smart Argument Completers (Auto-Type CLI Commands & Dynamic Arguments)
# ------------------------------------------------------------------------------

if (Test-HasCommand 'git') {
    $global:__Profile.GitSubcommands = @(
        'add', 'bisect', 'branch', 'checkout', 'cherry-pick', 'clean', 'clone',
        'commit', 'diff', 'fetch', 'grep', 'init', 'log', 'merge', 'mv', 'pull',
        'push', 'rebase', 'remote', 'reset', 'restore', 'revert', 'rm', 'show',
        'stash', 'status', 'switch', 'tag', 'worktree'
    )
    Register-ArgumentCompleter -Native -CommandName git -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $elements = $commandAst.CommandElements
        if ($elements.Count -le 2 -and ($wordToComplete -ne '' -or $elements.Count -eq 1)) {
            $global:__Profile.GitSubcommands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
                [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "git $_")
            }
        } elseif ($elements.Count -ge 2 -and $elements[1].Value -in @('checkout', 'switch', 'branch', 'merge', 'rebase', 'pull', 'push', 'diff', 'log', 'cherry-pick')) {
            git branch --all --format='%(refname:short)' 2>$null |
                Select-Object -Unique |
                Where-Object { $_ -like "$wordToComplete*" } |
                ForEach-Object {
                    [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "Branch: $_")
                }
        }
    }
}

if (Test-HasCommand 'winget') {
    $global:__Profile.WingetFallback = @('install', 'search', 'upgrade', 'uninstall', 'list', 'show', 'source', 'export', 'import', 'pin', 'settings')
    Register-ArgumentCompleter -Native -CommandName winget -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $word = $wordToComplete.Replace('"', '""')
        $ast  = $commandAst.ToString().Replace('"', '""')
        $results = @(winget complete --word="$word" --commandline "$ast" --position $cursorPosition 2>$null)
        if ($results.Count -gt 0) {
            foreach ($r in $results) {
                [System.Management.Automation.CompletionResult]::new($r, $r, 'ParameterValue', $r)
            }
        } else {
            $global:__Profile.WingetFallback | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
                [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "winget $_")
            }
        }
    }
}

if (Test-HasCommand 'uv') {
    $global:__Profile.UvCommands = @('run', 'init', 'add', 'remove', 'lock', 'sync', 'tree', 'pip', 'venv', 'python', 'tool', 'cache', 'self', 'build', 'publish', 'help')
    Register-ArgumentCompleter -Native -CommandName uv -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $global:__Profile.UvCommands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "uv: $_")
        }
    }
}

if (Test-HasCommand 'npm') {
    $global:__Profile.NpmCommands = @('run', 'install', 'i', 'test', 'build', 'start', 'dev', 'publish', 'update', 'audit', 'init', 'ci', 'outdated', 'uninstall')
    Register-ArgumentCompleter -Native -CommandName npm -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $elements = $commandAst.CommandElements
        if ($elements.Count -ge 2 -and $elements[1].Value -eq 'run' -and [System.IO.File]::Exists((Join-Path $PWD.Path 'package.json'))) {
            try {
                $pkg = [System.IO.File]::ReadAllText((Join-Path $PWD.Path 'package.json')) | ConvertFrom-Json
                if ($pkg.scripts) {
                    $pkg.scripts.PSObject.Properties.Name | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
                        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "npm script: $_")
                    }
                    return
                }
            } catch {}
        }
        $global:__Profile.NpmCommands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "npm: $_")
        }
    }
}

if (Test-HasCommand 'docker') {
    $global:__Profile.DockerCommands = @('ps', 'run', 'exec', 'build', 'compose', 'logs', 'stop', 'start', 'restart', 'pull', 'push', 'images', 'rm', 'rmi', 'volume', 'network', 'system', 'inspect', 'stats')
    Register-ArgumentCompleter -Native -CommandName docker -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        $global:__Profile.DockerCommands | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "docker: $_")
        }
    }
}

Mark-ProfileSection "3. PSReadLine + 3.1 Argument Completers"

# ------------------------------------------------------------------------------
# 4. Prompt: Oh My Posh / Starship / Native Catppuccin Prompt (with WT OSC 9;9)
# ------------------------------------------------------------------------------
if (Test-HasCommand 'oh-my-posh') {
    oh-my-posh init pwsh | Invoke-Expression
} elseif (Test-HasCommand 'starship') {
    Invoke-Expression (&starship init powershell)
} else {
    function prompt {
        # Preserve $? and $LASTEXITCODE so prompt git calls never clobber user exit codes
        $lastSuccess  = $?
        $origExitCode = $global:LASTEXITCODE
        $c            = $global:__Profile.Catppuccin
        $esc          = $global:__Profile.Esc

        $fullPath = $ExecutionContext.SessionState.Path.CurrentLocation.Path

        # Emit OSC 9;9 for Windows Terminal so Duplicate Tab / Split Pane opens in current folder
        $oscCwd = if ($env:WT_SESSION -and $ExecutionContext.SessionState.Path.CurrentLocation.Provider.Name -eq 'FileSystem') {
            "$esc]9;9;`"$fullPath`"$esc\"
        } else { "" }

        # Fast single-process Git branch, ahead/behind & dirty status check
        $gitInfo = ""
        if ($global:__Profile.CmdCache['git']) {
            try {
                $statusLines = @(git status --porcelain=v1 --branch 2>$null)
                if ($statusLines.Count -gt 0) {
                    $header = $statusLines[0]
                    $branch = $null
                    $sync   = ""

                    if ($header -match '^## HEAD \(no branch\)') {
                        $sha = git rev-parse --short HEAD 2>$null
                        $branch = if ($sha) { "@$sha" } else { "HEAD" }
                    } elseif ($header -match '^## No commits yet on (.+)$') {
                        $branch = $Matches[1]
                    } elseif ($header -match '^## (.+?)(?:\.\.\.[^\s]+)?(?:\s+\[(.+)\])?$') {
                        # Accurately handles branch names containing dots (e.g. release/v1.2.0)
                        $branch = $Matches[1]
                        if ($Matches[2]) {
                            $ab = $Matches[2]
                            if ($ab -match 'ahead (\d+)')  { $sync += " $([char]0x2191)$($Matches[1])" }
                            if ($ab -match 'behind (\d+)') { $sync += " $([char]0x2193)$($Matches[1])" }
                        }
                    }

                    if ($branch) {
                        $dirty = if ($statusLines.Count -gt 1) { " *" } else { "" }
                        $branchIcon = [char]0xE0A0
                        $gitInfo = " $($c.Pink)($branchIcon $branch$sync$dirty)$($c.Reset)"
                    }
                }
            } catch {}
        }

        # Active Python virtual environment badge
        $venvBadge = ""
        if ($env:VIRTUAL_ENV) {
            $venvName  = Split-Path $env:VIRTUAL_ENV -Leaf
            $venvBadge = "$($c.Teal)($venvName)$($c.Reset) "
        }

        # Command duration & accurate status tracking
        $durationBadge = ""
        $lastCmd = Get-History -Count 1 -ErrorAction SilentlyContinue
        if ($lastCmd) {
            if ($lastCmd.Id -ne $global:__Profile.LastHistoryId) {
                $global:__Profile.LastHistoryId = $lastCmd.Id
                $elapsed = ($lastCmd.EndExecutionTime - $lastCmd.StartExecutionTime).TotalMilliseconds
                if ($elapsed -ge 1000) {
                    $durationBadge = " $($c.Peach)[$([math]::Round($elapsed / 1000, 1))s]$($c.Reset)"
                } elseif ($elapsed -ge 500) {
                    $durationBadge = " $($c.Overlay0)[$([int]$elapsed)ms]$($c.Reset)"
                }
            } else {
                # User pressed Enter on an empty line: clear stale error state
                $lastSuccess = $true
            }
        }

        # Shorten home directory to ~
        $displayPath = $fullPath
        if ($displayPath.StartsWith($HOME, [System.StringComparison]::OrdinalIgnoreCase)) {
            $rest = $displayPath.Substring($HOME.Length)
            if ($rest.Length -eq 0 -or $rest[0] -in @('\', '/')) {
                $displayPath = "~" + $rest
            }
        }

        $arrow      = [char]0x276F
        $symColor   = if ($lastSuccess) { $c.Green } else { $c.Red }
        $adminBadge = if ($global:__Profile.IsAdmin) { "$($c.Yellow)[ADMIN]$($c.Reset) " } else { "" }

        # Restore original $LASTEXITCODE untouched
        $global:LASTEXITCODE = $origExitCode

        "$oscCwd$adminBadge$venvBadge$($c.Sky)$displayPath$($c.Reset)$gitInfo$durationBadge $symColor$arrow$($c.Reset) "
    }
}

Mark-ProfileSection "4. Prompt"

# ------------------------------------------------------------------------------
# 5. Directory Listing & File Inspection
# ------------------------------------------------------------------------------
if (Test-HasCommand 'eza') {
    function ll { eza -la --icons --group-directories-first --git @args }
    function l  { eza --icons --group-directories-first @args }
    function lt { eza --tree --level=2 --icons @args }
} elseif (Test-HasCommand 'lsd') {
    function ll { lsd -la --group-dirs=first @args }
    function l  { lsd --group-dirs=first @args }
    function lt { lsd --tree --depth=2 @args }
} else {
    function ll { Get-ChildItem -Path (if ($args) { $args } else { "." }) -Force | Format-Table Mode, Length, LastWriteTime, Name -AutoSize }
    function l  { Get-ChildItem -Path (if ($args) { $args } else { "." }) | Format-Table Mode, Length, LastWriteTime, Name -AutoSize }
    function lt {
        param([string]$Path = ".", [int]$Depth = 2)
        $root = (Resolve-Path $Path -ErrorAction Stop).Path
        Write-Host (Split-Path $root -Leaf) -ForegroundColor Cyan
        function Show-Branch([string]$Dir, [string]$Prefix, [int]$Level) {
            if ($Level -gt $Depth) { return }
            $items = @(Get-ChildItem -LiteralPath $Dir -ErrorAction SilentlyContinue | Sort-Object { -not $_.PSIsContainer }, Name)
            for ($i = 0; $i -lt $items.Count; $i++) {
                $isLast = ($i -eq $items.Count - 1)
                $branch = if ($isLast) { "$([char]0x2514)$([char]0x2500)$([char]0x2500) " } else { "$([char]0x251C)$([char]0x2500)$([char]0x2500) " }
                $color  = if ($items[$i].PSIsContainer) { "Cyan" } else { "Gray" }
                Write-Host "$Prefix$branch" -NoNewline -ForegroundColor DarkGray
                Write-Host $items[$i].Name -ForegroundColor $color
                if ($items[$i].PSIsContainer -and $Level -lt $Depth) {
                    $nextPrefix = $Prefix + $(if ($isLast) { "    " } else { "$([char]0x2502)   " })
                    Show-Branch -Dir $items[$i].FullName -Prefix $nextPrefix -Level ($Level + 1)
                }
            }
        }
        Show-Branch -Dir $root -Prefix "" -Level 1
    }
}

# Syntax-highlighted file preview via bat (non-breaking: leaves built-in 'cat' intact for scripts)
if (Test-HasCommand 'bat') {
    function preview { bat --paging=never @args }
    Set-Alias -Name catp -Value preview -ErrorAction SilentlyContinue
}

Mark-ProfileSection "5. Directory Listing & File Inspection"

# ------------------------------------------------------------------------------
# 6. Navigation Shortcuts & Ancestor-Aware Auto-Venv Hook
# ------------------------------------------------------------------------------
function Invoke-AutoVenv {
    $loc = $ExecutionContext.SessionState.Path.CurrentLocation
    if ($loc.Provider.Name -ne 'FileSystem') { return }
    $here = $loc.Path

    # Walk up ancestor directories so jumping directly into a nested subfolder (e.g. via zoxide)
    # still discovers and activates the project's virtual environment.
    $activateScript = $null
    $probe = $here
    while (-not [string]::IsNullOrEmpty($probe)) {
        foreach ($dirName in @('.venv', 'venv', 'env')) {
            $candidate = Join-Path $probe "$dirName\Scripts\Activate.ps1"
            if ([System.IO.File]::Exists($candidate)) {
                $activateScript = $candidate
                break
            }
        }
        if ($activateScript) { break }
        $parent = Split-Path $probe -Parent
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $probe) { break }
        $probe = $parent
    }

    if ($activateScript) {
        $venvRoot = Split-Path (Split-Path $activateScript -Parent) -Parent
        if (-not [string]::Equals($env:VIRTUAL_ENV, $venvRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            & $activateScript
            $projName = Split-Path (Split-Path $venvRoot -Parent) -Leaf
            Write-Host "[venv] Activated $projName ($(Split-Path $venvRoot -Leaf))" -ForegroundColor DarkGreen
        }
    } elseif ($env:VIRTUAL_ENV -and (Get-Command deactivate -CommandType Function -ErrorAction SilentlyContinue)) {
        # Trailing separator check prevents sibling prefix bugs (e.g., C:\dev\app vs C:\dev\app-web)
        $projectRoot = (Split-Path $env:VIRTUAL_ENV -Parent).TrimEnd('\', '/')
        $prefixWithSep = $projectRoot + [System.IO.Path]::DirectorySeparatorChar
        $stillInside = [string]::Equals($here.TrimEnd('\', '/'), $projectRoot, [System.StringComparison]::OrdinalIgnoreCase) -or
                       $here.StartsWith($prefixWithSep, [System.StringComparison]::OrdinalIgnoreCase)
        if (-not $stillInside) {
            deactivate
            Write-Host "[venv] Deactivated" -ForegroundColor DarkGray
        }
    }
}

if ($PSVersionTable.PSVersion.Major -ge 7) {
    # PS 7+ Native Engine Hook: automatically fires on cd, cd -, Push-Location, Pop-Location, z & zi
    $ExecutionContext.InvokeCommand.LocationChangedAction = {
        Invoke-AutoVenv
    }
    function Set-LocationWithVenv {
        if ($args.Count -eq 0) {
            Microsoft.PowerShell.Management\Set-Location -LiteralPath $HOME
        } else {
            Microsoft.PowerShell.Management\Set-Location @args
        }
    }
} else {
    # PS 5.1 Fallback Wrapper
    function Set-LocationWithVenv {
        if ($args.Count -eq 0) {
            Microsoft.PowerShell.Management\Set-Location -LiteralPath $HOME
        } else {
            Microsoft.PowerShell.Management\Set-Location @args
        }
        Invoke-AutoVenv
    }
    Set-Alias -Name cd -Value Set-LocationWithVenv -Option AllScope -Force -ErrorAction SilentlyContinue
}

function ..    { Set-LocationWithVenv .. }
function ...   { Set-LocationWithVenv ../.. }
function ....  { Set-LocationWithVenv ../../.. }
function ..... { Set-LocationWithVenv ../../../.. }

function mkcd {
    param([Parameter(Mandatory = $true)][string]$Path)
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Set-LocationWithVenv -LiteralPath $Path
}

# Activate immediately if terminal opened straight into a Python project directory
if ([Environment]::UserInteractive) { Invoke-AutoVenv }

Mark-ProfileSection "6. Navigation Shortcuts & Auto-Venv"

# ------------------------------------------------------------------------------
# 7. Developer Utilities & System Helpers
# ------------------------------------------------------------------------------

function which {
    param([Parameter(Mandatory = $true)][string]$Name)
    Get-Command $Name -All -ErrorAction SilentlyContinue |
        Select-Object Name, CommandType, Version, @{
            Name       = 'Source'
            Expression = { if ($_.Path) { $_.Path } elseif ($_.Source) { $_.Source } else { $_.Definition } }
        }
}

function touch {
    param([Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)][string[]]$Paths)
    foreach ($p in $Paths) {
        if (Test-Path -LiteralPath $p) {
            (Get-Item -LiteralPath $p).LastWriteTime = Get-Date
        } else {
            $parent = Split-Path $p -Parent
            if ($parent -and -not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            New-Item -ItemType File -Path $p -Force | Out-Null
        }
    }
}

function open {
    param([string]$Path = ".")
    Invoke-Item -Path $Path
}

function ff {
    param([Parameter(Mandatory = $true)][string]$Name, [string]$Path = ".")
    if (Test-HasCommand 'fd') {
        fd $Name $Path
    } else {
        Get-ChildItem -Path $Path -Filter "*$Name*" -Recurse -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty FullName
    }
}

function copypath {
    param([string]$Path = ".")
    $resolved = (Resolve-Path -Path $Path -ErrorAction Stop).Path
    Set-Clipboard -Value $resolved
    Write-Host "Copied to clipboard: $resolved" -ForegroundColor Green
}

# Show active listening TCP ports grouped cleanly per Port + PID (merges IPv4 & IPv6 bindings)
function listening-ports {
    $procs = @{}
    Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $procs[$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
        Group-Object LocalPort, OwningProcess |
        ForEach-Object {
            $first = $_.Group[0]
            $procId = [int]$first.OwningProcess
            [PSCustomObject]@{
                LocalPort   = $first.LocalPort
                Addresses   = ($_.Group.LocalAddress | Select-Object -Unique) -join ', '
                PID         = $procId
                ProcessName = if ($procs.ContainsKey($procId)) { $procs[$procId] } else { '<unknown>' }
            }
        } |
        Sort-Object LocalPort, PID
}
Set-Alias -Name ports -Value listening-ports -ErrorAction SilentlyContinue

function livefetch {
    param([int]$Interval = 1)
    if (-not (Test-HasCommand 'fastfetch')) {
        Write-Warning "Fastfetch is not installed."
        return
    }
    try {
        [Console]::CursorVisible = $false
        [Console]::Clear()
        while ($true) {
            [Console]::SetCursorPosition(0, 0)
            if ([System.IO.File]::Exists($global:__Profile.FastfetchConf)) {
                fastfetch -c $global:__Profile.FastfetchConf
            } else {
                fastfetch
            }
            Start-Sleep -Seconds $Interval
        }
    } finally {
        [Console]::CursorVisible = $true
    }
}
Set-Alias -Name watchfetch -Value livefetch -ErrorAction SilentlyContinue

# Smart Clear: clears screen & displays Fastfetch; use 'cl' when you want a blank screen
function clear-and-fetch {
    try { [Console]::Clear() } catch { Clear-Host }
    if (Test-HasCommand 'fastfetch') {
        if ([System.IO.File]::Exists($global:__Profile.FastfetchConf)) {
            fastfetch -c $global:__Profile.FastfetchConf
        } else {
            fastfetch
        }
    }
}
Set-Alias -Name cls -Value clear-and-fetch -Option AllScope -Force -ErrorAction SilentlyContinue
Set-Alias -Name clear -Value clear-and-fetch -Option AllScope -Force -ErrorAction SilentlyContinue
function cl { try { [Console]::Clear() } catch { Clear-Host } }

function pskill {
    param([Parameter(Mandatory = $true)][string]$Name)
    Get-Process -Name "*$Name*" -ErrorAction SilentlyContinue | Stop-Process -Force -PassThru
}

# Grep: uses ripgrep if installed; fallback supports both piped input and recursive directory search
if (Test-HasCommand 'rg') {
    Set-Alias -Name grep -Value rg -ErrorAction SilentlyContinue
} else {
    function grep {
        param(
            [Parameter(Mandatory = $true, Position = 0)][string]$Pattern,
            [Parameter(Position = 1)][string]$Path,
            [Parameter(ValueFromPipeline = $true)]$InputObject
        )
        begin { $hadPipeline = $false }
        process {
            if ($null -ne $InputObject) {
                $hadPipeline = $true
                $InputObject | Select-String -Pattern $Pattern
            }
        }
        end {
            if (-not $hadPipeline) {
                $target = if ($Path) { $Path } else { "." }
                if (Test-Path -LiteralPath $target -PathType Container) {
                    Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
                        Select-String -Pattern $Pattern
                } else {
                    Select-String -Pattern $Pattern -Path $target
                }
            }
        }
    }
}

function venv-activate {
    $candidates = @(
        ".venv\Scripts\Activate.ps1",
        "venv\Scripts\Activate.ps1",
        "env\Scripts\Activate.ps1",
        "..\.venv\Scripts\Activate.ps1",
        "..\venv\Scripts\Activate.ps1"
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            & $c
            Write-Host "Activated virtual environment: $c" -ForegroundColor Green
            return
        }
    }
    Write-Warning "No virtual environment (.venv, venv, env) found in current or parent directory."
}
Set-Alias -Name activate -Value venv-activate -ErrorAction SilentlyContinue

# Profile management shortcuts (AST-aware reload promotes top-level functions into global scope)
function Get-ActiveProfilePath {
    if (Test-Path -LiteralPath $PROFILE) { return $PROFILE }
    $master = Join-Path $HOME "OneDrive\Documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1"
    if (Test-Path -LiteralPath $master) { return $master }
    if ($PROFILE.CurrentUserAllHosts -and (Test-Path -LiteralPath $PROFILE.CurrentUserAllHosts)) {
        return $PROFILE.CurrentUserAllHosts
    }
    return $PROFILE
}

function reload-profile {
    $target = Get-ActiveProfilePath
    if (-not (Test-Path -LiteralPath $target)) {
        Write-Warning "Profile not found at: $target"
        return
    }

    $global:__Profile.CmdCache.Clear()
    . $target

    # Promote top-level functions & aliases defined in $target into global: scope
    # (normally dot-sourcing inside a function traps newly edited functions in local scope)
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($target, [ref]$tokens, [ref]$errors)
    $fnNodes = $ast.FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $n.Parent.Parent -eq $ast
    }, $true)

    foreach ($fn in $fnNodes) {
        $cleanName = $fn.Name -replace '^(global:|script:|local:)', ''
        if (Test-Path "Function:\$cleanName") {
            Set-Item -Path "Function:\global:$cleanName" -Value (Get-Item "Function:\$cleanName").ScriptBlock -Force
        }
    }

    $c = $global:__Profile.Catppuccin
    Write-Host "$($c.Green)[Profile]$($c.Reset) Reloaded successfully ($target)"
}
Set-Alias -Name reload -Value reload-profile -ErrorAction SilentlyContinue

function edit-profile {
    $target = Get-ActiveProfilePath
    $dir = Split-Path $target -Parent
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $target)) {
        New-Item -ItemType File -Path $target -Force | Out-Null
    }
    if (Test-HasCommand 'code') {
        code $target
    } elseif (Test-HasCommand 'notepad') {
        notepad $target
    } else {
        Invoke-Item -LiteralPath $target
    }
}
Set-Alias -Name ep -Value edit-profile -ErrorAction SilentlyContinue

# Safe elevated shell launcher (handles trailing backslashes like C:\ and apostrophes in paths)
function admin {
    $shellExe = if ($PSVersionTable.PSVersion.Major -ge 7 -and (Test-HasCommand 'pwsh')) { 'pwsh' } else { 'powershell' }
    $curDir   = $PWD.Path
    if (Test-HasCommand 'wt') {
        # Escape trailing backslash so '\"' never swallows the closing quote in CommandLineToArgvW
        $wtDir = if ($curDir.EndsWith('\')) { "$curDir\" } else { $curDir }
        Start-Process wt -ArgumentList "-d `"$wtDir`" $shellExe" -Verb RunAs
    } else {
        $escapedDir = $curDir.Replace("'", "''")
        Start-Process $shellExe -ArgumentList "-NoExit -Command `"Set-Location -LiteralPath '$escapedDir'`"" -Verb RunAs
    }
}

Mark-ProfileSection "7. Developer Utilities & System Helpers"

# ------------------------------------------------------------------------------
# 8. Git Convenience Shortcuts
# ------------------------------------------------------------------------------
if (Test-HasCommand 'git') {
    function gs   { git status --short --branch @args }
    function ga   { git add @args }
    function gaa  { git add --all }
    function gc   { git commit @args }
    function gcm  { git commit -m "$($args -join ' ')" }
    function gcma { git add --all; git commit -m "$($args -join ' ')" }
    function gp   { git push @args }
    function gpl  { git pull @args }
    function gl   { git log --oneline --graph --decorate -n 15 @args }
    function gd   { git diff @args }
    function gds  { git diff --staged @args }
    function gco  { git checkout @args }
    function gsw  { git switch @args }
    function gb   { git branch @args }
    function gst  { git stash @args }
    function gstp { git stash pop @args }
}

Mark-ProfileSection "8. Git Convenience Shortcuts"

# ------------------------------------------------------------------------------
# 9. Auto-Correction Engine (Common Typos & CommandNotFoundAction)
# ------------------------------------------------------------------------------
function cd..   { Set-LocationWithVenv .. }
function cd/    { Set-LocationWithVenv \ }
function cd\    { Set-LocationWithVenv \ }
function dc     { Set-LocationWithVenv @args }
function sl     { Get-ChildItem @args }
function claer  { clear-and-fetch }
function clr    { clear-and-fetch }
function pyhton { python @args }
function pythno { python @args }
function npn    { npm @args }
function coce   { code @args }

$global:__Profile.TypoMap = @{
    'gti'       = 'git'
    'gut'       = 'git'
    'got'       = 'git'
    'gi'        = 'git'
    'clea'      = 'clear-and-fetch'
    'cdoe'      = 'code'
    'fastfech'  = 'fastfetch'
    'fatsfetch' = 'fastfetch'
    'pwsh7'     = 'pwsh'
    'wingte'    = 'winget'
    'dockre'    = 'docker'
}

$ExecutionContext.InvokeCommand.CommandNotFoundAction = {
    param($commandName, $eventArgs)

    if ($commandName.StartsWith('get-', [System.StringComparison]::OrdinalIgnoreCase) -or $commandName.StartsWith('_')) {
        return
    }

    $map = $global:__Profile.TypoMap
    $cmdLower = $commandName.ToLowerInvariant()
    if ($map -and $map.ContainsKey($cmdLower)) {
        $target = $map[$cmdLower]
        $cmd = Get-Command $target -ErrorAction SilentlyContinue
        if ($cmd) {
            $c = $global:__Profile.Catppuccin
            Write-Host "$($c.Peach)[Auto-Correct]$($c.Reset) Running '$target' instead of '$commandName'..."
            $eventArgs.Command    = $cmd
            $eventArgs.StopSearch = $true
        }
    }
}

Mark-ProfileSection "9. Auto-Correction Engine"

# ------------------------------------------------------------------------------
# 10. High-Utility Everyday Tools (killport, bak/unbak, extract, cb, trash, sizeof, path, bench)
# ------------------------------------------------------------------------------

function killport {
    param([Parameter(Mandatory = $true)][int]$Port)
    $connections = Get-NetTCPConnection -LocalPort $Port -ErrorAction SilentlyContinue
    if (-not $connections) {
        Write-Host "No process found listening on port $Port." -ForegroundColor Cyan
        return
    }

    $procIds = $connections | Select-Object -ExpandProperty OwningProcess -Unique | Where-Object { $_ -gt 4 }
    foreach ($id in $procIds) {
        try {
            $proc = Get-Process -Id $id -ErrorAction Stop
            $procName = $proc.ProcessName
            Stop-Process -Id $id -Force -ErrorAction Stop
            Write-Host "[killport] Terminated '$procName' (PID: $id) on port $Port." -ForegroundColor Green
        } catch {
            Write-Warning "[killport] Failed to stop PID ${id}: $_"
        }
    }
}

function bak {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Error "File or directory not found: $Path"
        return
    }
    $timestamp = (Get-Date).ToString("yyyyMMdd_HHmmss")
    $item      = Get-Item -LiteralPath $Path
    $bakName   = "$($item.FullName).$timestamp.bak"
    Copy-Item -LiteralPath $item.FullName -Destination $bakName -Recurse
    Write-Host "[bak] Created backup: $bakName" -ForegroundColor Green
}

# Strict timestamp-regex match prevents accidentally restoring unrelated files like 'app.json.sample.bak'
function unbak {
    param([Parameter(Mandatory = $true)][string]$Path)
    $resolvedPath = if (Test-Path -LiteralPath $Path) {
        (Get-Item -LiteralPath $Path).FullName
    } else {
        $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    }
    $dir      = Split-Path $resolvedPath -Parent
    $fileName = Split-Path $resolvedPath -Leaf
    $pattern  = "^$([regex]::Escape($fileName))\.\d{8}_\d{6}\.bak$"

    $latestBak = Get-ChildItem -LiteralPath $dir -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $pattern } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    if (-not $latestBak) {
        if (Test-Path -LiteralPath "$resolvedPath.bak") {
            $latestBak = Get-Item -LiteralPath "$resolvedPath.bak"
        } else {
            Write-Error "No backup found for: $Path"
            return
        }
    }

    Copy-Item -LiteralPath $latestBak.FullName -Destination $resolvedPath -Force -Recurse
    Write-Host "[unbak] Restored '$resolvedPath' from '$($latestBak.Name)'." -ForegroundColor Green
}

function extract {
    param(
        [Parameter(Mandatory = $true)][string]$Archive,
        [string]$Destination = "."
    )
    if (-not (Test-Path -LiteralPath $Archive)) {
        Write-Error "Archive not found: $Archive"
        return
    }
    if (-not (Test-Path -LiteralPath $Destination)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }

    $fullPath  = (Get-Item -LiteralPath $Archive).FullName
    $destPath  = (Resolve-Path -LiteralPath $Destination).Path
    $nameLower = (Split-Path $fullPath -Leaf).ToLowerInvariant()

    switch -Regex ($nameLower) {
        '\.(zip|whl|nupkg)$' {
            Expand-Archive -LiteralPath $fullPath -DestinationPath $destPath -Force
            Write-Host "[extract] Extracted '$Archive' -> '$destPath'." -ForegroundColor Green
        }
        '\.(tar\.gz|tgz|tar\.bz2|tbz2|tar\.xz|txz|tar\.zst|tzst|tar)$' {
            & tar -xf $fullPath -C $destPath
            Write-Host "[extract] Extracted '$Archive' -> '$destPath' (tar)." -ForegroundColor Green
        }
        '\.(7z|rar|iso|cab)$' {
            if (Test-HasCommand '7z') {
                & 7z x $fullPath "-o$destPath" -y
            } else {
                & tar -xf $fullPath -C $destPath
            }
            Write-Host "[extract] Extracted '$Archive' -> '$destPath'." -ForegroundColor Green
        }
        default {
            & tar -xf $fullPath -C $destPath
        }
    }
}

function cb {
    param(
        [Parameter(ValueFromPipeline = $true)]$InputObject,
        [Parameter(Position = 0)][string]$Path
    )
    begin {
        $pipeBuffer = [System.Collections.Generic.List[object]]::new()
    }
    process {
        if ($null -ne $InputObject) {
            $pipeBuffer.Add($InputObject)
        }
    }
    end {
        if ($pipeBuffer.Count -gt 0) {
            ($pipeBuffer | Out-String).TrimEnd("`r", "`n") | Set-Clipboard
            Write-Host "[cb] Copied $($pipeBuffer.Count) piped item(s) to clipboard." -ForegroundColor Green
        } elseif ($Path -and (Test-Path -LiteralPath $Path)) {
            Get-Content -LiteralPath $Path -Raw | Set-Clipboard
            Write-Host "[cb] Copied contents of '$Path' to clipboard." -ForegroundColor Green
        } elseif ($Path) {
            Set-Clipboard -Value $Path
            Write-Host "[cb] Copied text to clipboard." -ForegroundColor Green
        }
    }
}

function paste { Get-Clipboard }
Set-Alias -Name pbcopy -Value cb -ErrorAction SilentlyContinue
Set-Alias -Name pbpaste -Value paste -ErrorAction SilentlyContinue

# Safe Recycle Bin delete (avoids permanent data loss from 'rm -rf')
function trash {
    param([Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)][string[]]$Paths)
    Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) {
            Write-Warning "[trash] Not found: $p"
            continue
        }
        $item = Get-Item -LiteralPath $p -Force
        if ($item.PSIsContainer) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin'
            )
        } else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin'
            )
        }
        Write-Host "[trash] Moved to Recycle Bin: $($item.FullName)" -ForegroundColor Green
    }
}

# Human-readable directory / file size analyzer (like 'du -sh *')
function sizeof {
    param([string]$Path = ".")
    $items = if (Test-Path -LiteralPath $Path -PathType Container) {
        Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    } else {
        Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    }

    $results = foreach ($item in $items) {
        $bytes = if ($item.PSIsContainer) {
            $sum = (Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
            if ($null -eq $sum) { 0L } else { [int64]$sum }
        } else {
            [int64]$item.Length
        }

        $human = if ($bytes -ge 1GB) { "{0:N2} GB" -f ($bytes / 1GB) }
                 elseif ($bytes -ge 1MB) { "{0:N2} MB" -f ($bytes / 1MB) }
                 elseif ($bytes -ge 1KB) { "{0:N1} KB" -f ($bytes / 1KB) }
                 else { "$bytes B" }

        [PSCustomObject]@{
            Bytes = $bytes
            Size  = $human
            Type  = if ($item.PSIsContainer) { 'Dir' } else { 'File' }
            Name  = $item.Name
        }
    }

    $results | Sort-Object Bytes -Descending | Select-Object Size, Type, Name | Format-Table -AutoSize
}
Set-Alias -Name du -Value sizeof -ErrorAction SilentlyContinue

# Inspect $env:PATH entries cleanly, flagging broken or duplicate directories
function show-path {
    $c = $global:__Profile.Catppuccin
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    Write-Host "`n$($c.Sky)=== Environment PATH Entries ===$($c.Reset)"
    foreach ($entry in ($env:PATH -split ';' | Where-Object { $_ -ne '' })) {
        $clean = $entry.TrimEnd('\')
        if (-not $seen.Add($clean)) {
            Write-Host " $($c.Yellow)[DUP]$($c.Reset)     $entry"
        } elseif (-not (Test-Path -LiteralPath $entry)) {
            Write-Host " $($c.Red)[MISSING]$($c.Reset) $entry"
        } else {
            Write-Host " $($c.Green)[OK]$($c.Reset)      $entry"
        }
    }
    Write-Host ""
}
Set-Alias -Name paths -Value show-path -ErrorAction SilentlyContinue

# Quick network IP summary (LAN interfaces + optional -Public IP lookup)
function ipinfo {
    param([switch]$Public)
    Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -ne '127.0.0.1' -and $_.PrefixOrigin -ne 'WellKnown' } |
        Select-Object InterfaceAlias, IPAddress, PrefixLength |
        Format-Table -AutoSize
    if ($Public) {
        try {
            $pub = Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 4
            Write-Host "Public IP: $pub`n" -ForegroundColor Cyan
        } catch {
            Write-Warning "Could not query public IP."
        }
    }
}

# Micro-benchmark helper for timing commands across N runs
function bench {
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Command,
        [int]$Runs = 5
    )
    $samples = [System.Collections.Generic.List[double]]::new()
    $sw = [System.Diagnostics.Stopwatch]::new()
    for ($i = 1; $i -le $Runs; $i++) {
        $sw.Restart()
        & $Command | Out-Null
        $sw.Stop()
        $samples.Add($sw.Elapsed.TotalMilliseconds)
    }
    $stats = $samples | Measure-Object -Minimum -Maximum -Average
    [PSCustomObject]@{
        Runs  = $Runs
        MinMs = [math]::Round($stats.Minimum, 2)
        AvgMs = [math]::Round($stats.Average, 2)
        MaxMs = [math]::Round($stats.Maximum, 2)
    }
}

Mark-ProfileSection "10. High-Utility Everyday Tools"

# ------------------------------------------------------------------------------
# 11. Smart Directory Navigation (Disk-Cached Zoxide Init + Auto-Venv)
# ------------------------------------------------------------------------------
if (Test-HasCommand 'zoxide') {
    $zoxideCache = Get-CachedInitScript -Name 'zoxide' -Executable 'zoxide' -Generator { zoxide init powershell }
    if ($zoxideCache) {
        . $zoxideCache
    } else {
        Invoke-Expression (& { (zoxide init powershell | Out-String) })
    }

    # On PS 5.1 (where LocationChangedAction is unavailable), hook __zoxide_cd directly
    if ($PSVersionTable.PSVersion.Major -lt 7 -and (Test-Path Function:\__zoxide_cd)) {
        $origZoxideCd = (Get-Item Function:\__zoxide_cd).ScriptBlock
        Set-Item Function:\global:__zoxide_cd -Value {
            & $origZoxideCd @args
            Invoke-AutoVenv
        }.GetNewClosure()
    }
} else {
    function z {
        Write-Host "[zoxide] 'z' requires zoxide for smart directory jumping." -ForegroundColor Yellow
        Write-Host "Install with: winget install --id ajeetdsouza.zoxide (or run 'install-tools')" -ForegroundColor Cyan
        if ($args -and (Test-Path $args[0])) {
            Set-LocationWithVenv $args[0]
        }
    }
    function zi {
        Write-Host "[zoxide] 'zi' requires zoxide. Install with: winget install --id ajeetdsouza.zoxide" -ForegroundColor Yellow
    }
}

Mark-ProfileSection "11. Smart Directory Navigation"

# ------------------------------------------------------------------------------
# 12. Environment Tool Check & Automated Setup
# ------------------------------------------------------------------------------
$global:__Profile.ToolWingetIds = [ordered]@{
    'Fastfetch' = @{ Cmd = 'fastfetch'; WingetId = 'Fastfetch-cli.Fastfetch' }
    'Zoxide'    = @{ Cmd = 'zoxide';    WingetId = 'ajeetdsouza.zoxide' }
    'eza'       = @{ Cmd = 'eza';       WingetId = 'eza-community.eza' }
    'fzf'       = @{ Cmd = 'fzf';       WingetId = 'junegunn.fzf' }
    'bat'       = @{ Cmd = 'bat';       WingetId = 'sharkdp.bat' }
    'Git'       = @{ Cmd = 'git';       WingetId = 'Git.Git' }
    'Ripgrep'   = @{ Cmd = 'rg';        WingetId = 'BurntSushi.ripgrep.MSVC' }
    'fd'        = @{ Cmd = 'fd';        WingetId = 'sharkdp.fd' }
    'uv'        = @{ Cmd = 'uv';        WingetId = 'astral-sh.uv' }
    'btop'      = @{ Cmd = 'btop';      WingetId = 'aristocratos.btop4win' }
}

function check-tools {
    $c     = $global:__Profile.Catppuccin
    $tools = $global:__Profile.ToolWingetIds
    Write-Host "`n$($c.Sky)=== Terminal Tools Checklist ===$($c.Reset)"
    foreach ($name in $tools.Keys) {
        $info = $tools[$name]
        if (Get-Command $info.Cmd -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue) {
            Write-Host " $($c.Green)[OK]$($c.Reset)      $name"
        } else {
            Write-Host " $($c.Red)[MISSING]$($c.Reset) $name (winget install --id $($info.WingetId))"
        }
    }
    Write-Host ""
}

function install-tools {
    $tools = $global:__Profile.ToolWingetIds
    Write-Host "Installing recommended terminal utilities via WinGet..." -ForegroundColor Cyan
    foreach ($name in $tools.Keys) {
        $info = $tools[$name]
        if (Get-Command $info.Cmd -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue) {
            Write-Host "  $name already installed, skipping." -ForegroundColor DarkGray
            continue
        }
        Write-Host "  Installing $name ($($info.WingetId))..." -ForegroundColor Cyan
        winget install --id $info.WingetId --source winget --accept-package-agreements --accept-source-agreements
    }
    $global:__Profile.CmdCache.Clear()
    Write-Host "Installation complete! Restart your terminal or run 'reload' to refresh." -ForegroundColor Green
}

Mark-ProfileSection "12. Environment Tool Check & Automated Setup"

# ------------------------------------------------------------------------------
# 13. Profile Timing & Help Summary Diagnostics
# ------------------------------------------------------------------------------
function profile-timing {
    $c     = $global:__Profile.Catppuccin
    $times = $global:__Profile.Times
    Write-Host "`n$($c.Sky)=== Profile Load Timing ===$($c.Reset)"
    $total = 0.0
    foreach ($name in $times.Keys) {
        $ms = $times[$name]
        $total += $ms
        $color = if ($ms -gt 100) { $c.Peach } elseif ($ms -gt 40) { $c.Yellow } else { $c.Green }
        Write-Host ("{0}{1,8:N1} ms{2}  {3}" -f $color, $ms, $c.Reset, $name)
    }
    Write-Host "$($c.Overlay0)----------------------------------------$($c.Reset)"
    Write-Host ("{0,8:N1} ms  Total" -f $total)
    Write-Host ""
}

function profile-help {
    $c = $global:__Profile.Catppuccin
    Write-Host "`n$($c.Mauve)=== PowerShell Profile Quick Reference ===$($c.Reset)"
    Write-Host "  $($c.Sky)Navigation:$($c.Reset)   .., ..., ...., mkcd <dir>, z <query>, zi"
    Write-Host "  $($c.Sky)Listing:$($c.Reset)      l, ll, lt, preview/catp <file>, ff <name>, sizeof (du), which <cmd>, open [path]"
    Write-Host "  $($c.Sky)Git:$($c.Reset)          gs, ga, gaa, gc, gcm <msg>, gcma <msg>, gp, gpl, gl, gd, gds, gco, gsw, gb, gst, gstp"
    Write-Host "  $($c.Sky)Files/Arch:$($c.Reset)   touch <files>, trash <paths>, bak <path>, unbak <path>, extract <archive> [dest]"
    Write-Host "  $($c.Sky)Clipboard:$($c.Reset)    cb (pbcopy), paste (pbpaste), copypath [path]"
    Write-Host "  $($c.Sky)System/Net:$($c.Reset)   ports, killport <port>, ipinfo [-Public], paths, pskill <name>, bench {cmd}, admin"
    Write-Host "  $($c.Sky)Display:$($c.Reset)      cls/clear (with fastfetch), cl (blank clear), livefetch"
    Write-Host "  $($c.Sky)Chords:$($c.Reset)       Alt+g (git status), Alt+c (code .), Alt+u (uv run), Alt+r (reload), Ctrl+r / Alt+t (fzf)"
    Write-Host "  $($c.Sky)Python:$($c.Reset)       activate (venv-activate), ancestor-aware auto-venv on cd / pushd / popd / z"
    Write-Host "  $($c.Sky)Profile:$($c.Reset)      ep (edit-profile), reload, profile-timing, check-tools, install-tools`n"
}
