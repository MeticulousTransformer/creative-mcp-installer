[CmdletBinding()]
param(
    # One or more of: all, godot, blender, after-effects, premiere-pro, unreal-engine (comma separated).
    [string]$Selection = '',
    # One or more of: auto, codex, claude-code, claude-desktop, gemini (comma separated). auto = every app found.
    [string]$Apps = '',
    [switch]$DryRun,
    [switch]$NoConfig,
    [switch]$ReplaceConfig
)

$ErrorActionPreference = 'Stop'
$UserHome = [Environment]::GetFolderPath('UserProfile')
$InstallRoot = Join-Path $UserHome '.creative-mcps'
$InstallerIsWindows = $env:OS -eq 'Windows_NT'
$NpmRoot = Join-Path $InstallRoot 'npm'
$ScriptDir = $PSScriptRoot
$ClaudeDesktopConfig = if ($env:CLAUDE_DESKTOP_CONFIG) { $env:CLAUDE_DESKTOP_CONFIG } else { Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'Claude\claude_desktop_config.json' }
$GeminiConfig = if ($env:GEMINI_CONFIG) { $env:GEMINI_CONFIG } else { Join-Path $UserHome '.gemini\settings.json' }
$AllMcps = @('godot', 'blender', 'after-effects', 'premiere-pro', 'unreal-engine')
$AllApps = @('codex', 'claude-code', 'claude-desktop', 'gemini')
function Get-NodePath { if ($DryRun) { return 'C:\path\to\node.exe' }; return (Get-Command node -ErrorAction Stop).Source }

function Write-Title { param([string]$Text) Write-Host "`n=== $Text ===" -ForegroundColor Cyan }
function Write-Note { param([string]$Text) Write-Host "  $Text" }
function Write-WarningNote { param([string]$Text) Write-Host "  $Text" -ForegroundColor Yellow }
function Invoke-Step { param([string]$Label, [scriptblock]$Action); if ($DryRun) { Write-Note "Dry run: would $Label"; return }; Write-Note $Label; $global:LASTEXITCODE = 0; & $Action; if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "Failed to $Label (exit code $LASTEXITCODE)." } }
function Require-Command { param([string]$Name, [string]$Why); if ($DryRun) { return }; if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "'$Name' is required to $Why. Install it, reopen this installer, and try again." } }
function Test-Command { param([string]$Name) return [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

# Is this AI app on this computer?
function Test-AppFound {
    param([string]$App)
    switch ($App) {
        'codex' { return Test-Command 'codex' }
        'claude-code' { return Test-Command 'claude' }
        'claude-desktop' { return Test-Path (Split-Path $ClaudeDesktopConfig) }
        'gemini' { return Test-Command 'gemini' }
    }
    return $false
}
function Get-FoundApps { return @($AllApps | Where-Object { Test-AppFound $_ }) }

# Double-clicked with no options: one window with checkboxes. Returns $null when cancelled.
function Show-Picker {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $found = Get-FoundApps
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Creative MCP Installer'; $form.StartPosition = 'CenterScreen'; $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false; $form.MinimizeBox = $false; $form.AutoScaleMode = 'Dpi'; $form.ClientSize = New-Object System.Drawing.Size(480, 300)
    $intro = New-Object System.Windows.Forms.Label
    $intro.Text = 'Tick what to set up, then click Install. Preview shows the steps without changing anything.'
    $intro.SetBounds(16, 12, 450, 34); $form.Controls.Add($intro)
    function Add-Column([int]$x, [string]$heading, $items, $ticked, $found) {
        $label = New-Object System.Windows.Forms.Label
        $label.Text = $heading; $label.Font = New-Object System.Drawing.Font($form.Font, [System.Drawing.FontStyle]::Bold)
        $label.SetBounds($x, 52, 220, 20); $form.Controls.Add($label)
        $boxes = @{}; $y = 78
        foreach ($item in $items) {
            $box = New-Object System.Windows.Forms.CheckBox
            $box.Text = $item[1]; if ($null -ne $found -and $found -notcontains $item[0]) { $box.Text += '  (not found)' }
            $box.Checked = $ticked -contains $item[0]; $box.SetBounds($x, $y, 220, 24)
            $form.Controls.Add($box); $boxes[$item[0]] = $box; $y += 28
        }
        return $boxes
    }
    $creative = Add-Column 16 'Creative apps' @(@('after-effects', 'After Effects'), @('premiere-pro', 'Premiere Pro'), @('blender', 'Blender'), @('godot', 'Godot'), @('unreal-engine', 'Unreal Engine')) @('after-effects', 'premiere-pro') $null
    $ai = Add-Column 250 'AI apps to connect them to' @(@('codex', 'Codex'), @('claude-code', 'Claude Code'), @('claude-desktop', 'Claude desktop'), @('gemini', 'Gemini CLI')) $found $found
    $script:PickerAction = 'cancel'
    foreach ($b in @(@('Install', 'install', 210), @('Preview', 'preview', 300), @('Cancel', 'cancel', 390))) {
        $button = New-Object System.Windows.Forms.Button
        $button.Text = $b[0]; $button.Tag = $b[1]; $button.SetBounds($b[2], 255, 80, 30)
        $button.Add_Click({
            param($sender)
            if ($sender.Tag -ne 'cancel') {
                $pickedMcps = @($creative.Keys | Where-Object { $creative[$_].Checked }); $pickedApps = @($ai.Keys | Where-Object { $ai[$_].Checked })
                if ($pickedMcps.Count -eq 0 -or $pickedApps.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('Tick at least one creative app and at least one AI app.', 'Creative MCP Installer') | Out-Null; return }
            }
            $script:PickerAction = $sender.Tag; $form.Close()
        })
        $form.Controls.Add($button)
        if ($b[1] -eq 'install') { $form.AcceptButton = $button } elseif ($b[1] -eq 'cancel') { $form.CancelButton = $button }
    }
    [void]$form.ShowDialog()
    if ($script:PickerAction -eq 'cancel') { return $null }
    return @{
        Action = $script:PickerAction
        Mcps = ($AllMcps | Where-Object { $creative[$_].Checked }) -join ','
        Apps = ($AllApps | Where-Object { $ai[$_].Checked }) -join ','
    }
}

# Did the user pick this app? "auto" means every app that is found.
function Test-AppWanted {
    param([string]$App)
    if ($script:WantedApps -contains 'auto') { return Test-AppFound $App }
    if ($script:WantedApps -notcontains $App) { return $false }
    return $DryRun -or (Test-AppFound $App)
}

# Register one MCP server in every picked AI app. -Arguments is the command line, or the URL with -Http.
function Register-Mcp {
    param([string]$Name, [string[]]$Arguments, [switch]$Http)
    if ($NoConfig) { Write-Note "Skipping app configuration for $Name."; return }
    if (Test-AppWanted 'codex') { Register-Codex $Name $Arguments -Http:$Http }
    if (Test-AppWanted 'claude-code') { Register-ClaudeCode $Name $Arguments -Http:$Http }
    if (Test-AppWanted 'claude-desktop') {
        if ($Http) { Write-Note "Skipping $Name in Claude desktop: its config file only takes local command servers." }
        else { Add-JsonConfig 'Claude desktop' $ClaudeDesktopConfig $Name $Arguments }
    }
    if (Test-AppWanted 'gemini') {
        if ($Http) { Add-JsonConfig 'Gemini CLI' $GeminiConfig $Name (@('--url') + $Arguments) } else { Add-JsonConfig 'Gemini CLI' $GeminiConfig $Name $Arguments }
    }
}
function Register-Codex {
    param([string]$Name, [string[]]$Arguments, [switch]$Http)
    if ($DryRun) { Write-Note "Dry run: would configure $Name in Codex."; return }
    & codex mcp get $Name *> $null
    if ($LASTEXITCODE -eq 0 -and -not $ReplaceConfig) { Write-Note "$Name is already configured in Codex; left unchanged. To repair it, rerun with -Selection $Name -ReplaceConfig."; return }
    if ($Http) { & codex mcp add $Name --url $Arguments[0] } else { & codex mcp add $Name -- @Arguments }
    if ($LASTEXITCODE -ne 0) { throw "Codex could not add $Name." }
    Write-Note "Added $Name to Codex."
}
function Register-ClaudeCode {
    param([string]$Name, [string[]]$Arguments, [switch]$Http)
    if ($DryRun) { Write-Note "Dry run: would configure $Name in Claude Code."; return }
    & claude mcp get $Name *> $null
    if ($LASTEXITCODE -eq 0) {
        if (-not $ReplaceConfig) { Write-Note "$Name is already configured in Claude Code; its entry was left unchanged."; return }
        & claude mcp remove --scope user $Name
        if ($LASTEXITCODE -ne 0) { throw "Claude Code could not remove the old $Name entry." }
    }
    if ($Http) { & claude mcp add --scope user --transport http $Name $Arguments[0] } else { & claude mcp add --scope user $Name -- @Arguments }
    if ($LASTEXITCODE -ne 0) { throw "Claude Code could not add $Name." }
    Write-Note "Added $Name to Claude Code."
}
# Claude desktop and Gemini CLI both keep servers in a JSON "mcpServers" section.
function Add-JsonConfig {
    param([string]$Label, [string]$File, [string]$Name, [string[]]$Arguments)
    if ($DryRun) { Write-Note "Dry run: would configure $Name in $Label."; return }
    if (-not (Test-Command 'node')) { Write-WarningNote "Skipped $Name in ${Label}: Node.js is needed to edit its config file."; return }
    $replace = if ($ReplaceConfig) { '1' } else { '0' }
    & node (Join-Path $ScriptDir 'scripts\add-to-json-config.mjs') $File $Label $Name $replace @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Could not configure $Name in $Label." }
}

function Install-Godot { Write-Title 'Godot MCP'; Require-Command 'npm' 'install Godot MCP'; Invoke-Step 'install Godot MCP' { npm install --prefix $NpmRoot -g '@coding-solo/godot-mcp@0.1.1' }; Register-Mcp -Name 'godot' -Arguments @((Get-NodePath), (Join-Path $NpmRoot 'node_modules\@coding-solo\godot-mcp\build\index.js')); Write-Note 'Open Godot once after installation. If it is not found automatically, set GODOT_PATH in the MCP entry.' }
function Install-Blender {
    Write-Title 'Blender MCP'; Require-Command 'python' 'install Blender MCP'; Require-Command 'git' 'install Blender MCP from Blender Lab'
    $venvRoot = Join-Path $InstallRoot 'blender-mcp'; $venvPython = Join-Path $venvRoot 'Scripts\python.exe'
    if (-not $InstallerIsWindows) { $venvPython = Join-Path $venvRoot 'bin/python' }
    if (-not (Test-Path $venvPython)) { Invoke-Step 'create Blender MCP private environment' { python -m venv $venvRoot } }
    Invoke-Step 'install Blender MCP from Blender Lab' { & $venvPython -m pip install 'git+https://projects.blender.org/lab/blender_mcp.git#subdirectory=mcp' }
    Register-Mcp -Name 'blender' -Arguments @($venvPython, '-m', 'blmcp')
    Write-Note 'In Blender: Preferences > Get Extensions > add https://lab.blender.org/ > install and enable MCP. Then start its local bridge.'
}
function Install-AfterEffects {
    Write-Title 'After Effects MCP'
    if (-not $InstallerIsWindows) { Write-WarningNote 'After Effects MCP is not installed: run Install on macOS.command for macOS support.'; return }
    Require-Command 'git' 'download After Effects MCP'; Require-Command 'npm' 'build After Effects MCP'
    if (-not (Test-Path $InstallRoot)) { Invoke-Step 'create the private creative MCP folder' { New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null } }
    $repo = Join-Path $InstallRoot 'after-effects-mcp'
    if (-not (Test-Path $repo)) { Invoke-Step 'download After Effects MCP' { git clone 'https://github.com/HeroicSwan/after-effects-mcp.git' $repo } } else { Write-Note "Using existing independent copy at $repo (not updated automatically)." }
    Invoke-Step 'install After Effects MCP dependencies' { Push-Location $repo; try { npm install --package-lock=false } finally { Pop-Location } }
    Invoke-Step 'build After Effects MCP' { Push-Location $repo; try { npm run build } finally { Pop-Location } }
    Invoke-Step 'install the After Effects bridge' { Push-Location $repo; try { npm run install-bridge } finally { Pop-Location } }
    Register-Mcp -Name 'after-effects' -Arguments @((Get-NodePath), (Join-Path $repo 'dist\index.js'), 'serve')
    Write-Note 'In After Effects enable Allow Scripts to Write Files and Access Network, then open Window > ae-mcp-status.jsx and click CONNECT BRIDGE.'
}
function Install-Premiere { Write-Title 'Premiere Pro MCP'; if (-not $InstallerIsWindows -and $PSVersionTable.Platform -eq 'Unix' -and $IsMacOS -eq $false) { Write-WarningNote 'Premiere Pro MCP is not installed: Adobe Premiere Pro is not supported on Linux.'; return }; Require-Command 'npm' 'install Premiere Pro MCP'; Invoke-Step 'install Premiere Pro MCP' { npm install --prefix $NpmRoot -g 'premiere-pro-mcp@1.31.0' }; Invoke-Step 'install the Premiere bridge panel' { & (Get-NodePath) (Join-Path $NpmRoot 'node_modules\premiere-pro-mcp\dist\index.js') --install-cep }; Invoke-Step 'verify the Premiere bridge panel' { & (Get-NodePath) (Join-Path $NpmRoot 'node_modules\premiere-pro-mcp\dist\index.js') --diagnose-cep }; Register-Mcp -Name 'premiere-pro' -Arguments @((Get-NodePath), (Join-Path $NpmRoot 'node_modules\premiere-pro-mcp\dist\index.js')); Write-Note 'Restart Premiere Pro, then confirm Window > Extensions > MCP for Adobe Premiere Pro says the Connector is running.' }
function Install-Unreal { Write-Title 'Unreal Engine MCP'; Register-Mcp -Name 'unreal-engine' -Arguments @('http://127.0.0.1:8000/mcp') -Http; Write-Note 'In Unreal Engine 5.8, enable Unreal MCP, Python Editor Script Plugin, and EditorToolset. Restart the editor and start the loopback MCP server on port 8000.' }

# No options (double-clicked): show the checkbox window. Falls back to typed answers if it cannot open.
if (-not $Selection -and -not $Apps -and $InstallerIsWindows -and [Environment]::UserInteractive) {
    $picked = 'typed'
    try { $picked = Show-Picker } catch { Write-WarningNote "The checkbox window could not open ($($_.Exception.Message)). Answer in this window instead." }
    if ($null -eq $picked) { Write-Host 'Cancelled. Nothing was installed.'; exit 0 }
    if ($picked -is [hashtable]) { $Selection = $picked.Mcps; $Apps = $picked.Apps; if ($picked.Action -eq 'preview') { $DryRun = $true } }
}
if (-not $Selection) {
    Write-Host 'Choose all, or any of godot,blender,after-effects,premiere-pro,unreal-engine (comma separated).'
    $Selection = Read-Host 'Press Enter for all'
    if ([string]::IsNullOrWhiteSpace($Selection)) { $Selection = 'all' }
}
if (-not $Apps) { $Apps = 'auto' }
$requested = @($Selection.ToLowerInvariant() -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($requested -contains 'all') { $requested = $AllMcps }
foreach ($item in $requested) { if ($AllMcps -notcontains $item) { throw "Unknown choice '$item'." } }
$script:WantedApps = @($Apps.ToLowerInvariant() -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
foreach ($app in $script:WantedApps) {
    if ($app -ne 'auto' -and $AllApps -notcontains $app) { throw "Unknown app '$app'." }
    if ($app -ne 'auto' -and -not $DryRun -and -not (Test-AppFound $app)) { Write-WarningNote "$app was picked but is not installed here, so it will be skipped." }
}

Write-Host 'Creative MCP Installer' -ForegroundColor Green
if (-not $NoConfig -and -not $DryRun -and -not ($AllApps | Where-Object { Test-AppWanted $_ })) { throw 'No AI app to configure was found (Codex, Claude Code, Claude desktop or Gemini CLI). Install one, or use -NoConfig.' }
Write-Note 'This installer creates independent per-user copies and preserves existing MCP entries unless -ReplaceConfig is set. Existing MCP source folders are never changed.'
foreach ($item in $requested) {
    switch ($item) {
        'godot' { Install-Godot }; 'blender' { Install-Blender }; 'after-effects' { Install-AfterEffects }; 'premiere-pro' { Install-Premiere }; 'unreal-engine' { Install-Unreal }
    }
}
if ($DryRun) { Write-Host "`nPreview complete. Nothing was installed."; exit 0 }
Write-Host "`nInstallation steps completed. Restart your AI apps and follow the app-side steps above. Live app connections have not been tested by this installer." -ForegroundColor Green
