# Run with: pwsh -NoProfile -File tests\addon_folder_links.ps1
$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\Add-AddonFolderLinks.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$main = $ast.EndBlock.Statements |
    Where-Object { $_ -is [System.Management.Automation.Language.TryStatementAst] } |
    Select-Object -Last 1
if (-not $main) { throw 'Addon link setup block not found.' }
$setup = [scriptblock]::Create($main.Extent.Text)

$sourceDir = 'C:\Repos\SlackHacks'
$configDir = 'C:\Repos\SlackHacks_Config'
$script:configPresent = $false
$script:classicPresent = $false
$script:items = @{}
$script:created = @()
$script:removed = @()
$script:statuses = @()
$script:failPath = $null

function Get-WowRoot { 'C:\WoW' }
function Get-ChildItem {
    [CmdletBinding()] param($Path, [switch]$Directory)
    @(
        [pscustomobject]@{ Name = '_retail_'; FullName = 'C:\WoW\_retail_' }
        [pscustomobject]@{ Name = '_classic_'; FullName = 'C:\WoW\_classic_' }
    )
}
function Test-Path {
    [CmdletBinding()] param($Path, $LiteralPath, $PathType)
    if ($LiteralPath -eq $configDir) { return $script:configPresent }
    return $script:classicPresent -or $Path -ne 'C:\WoW\_classic_\Interface\AddOns'
}
function Get-Item {
    [CmdletBinding()] param($LiteralPath, [switch]$Force)
    return $script:items[$LiteralPath]
}
function New-Item {
    [CmdletBinding()] param($ItemType, $Path, $Target)
    if ($Path -eq $script:failPath) { throw 'Simulated junction failure.' }
    $script:created += [pscustomobject]@{ Path = $Path; Target = $Target }
}
function Remove-Item {
    [CmdletBinding()] param($LiteralPath, [switch]$Force)
    $script:removed += $LiteralPath
}
function Write-ScriptStatus {
    param($Level, $Message)
    $script:statuses += "$Level $Message"
}
function Write-Error { param($ErrorRecord) }
function pause {}

& $setup
if ($script:created.Count -ne 1 -or $script:created[0].Target -ne $sourceDir) {
    throw 'Without the optional addon, only the existing flavor should receive the main link.'
}

$script:configPresent = $true
$script:classicPresent = $true
$script:created = @()
& $setup
if ($script:created.Count -ne 4 -or @($script:created | Where-Object { $_.Target -eq $configDir }).Count -ne 2) {
    throw 'Both addons should be linked for each installed flavor.'
}

$script:classicPresent = $false
$mainPath = 'C:\WoW\_retail_\Interface\AddOns\SlackHacks'
$configPath = 'C:\WoW\_retail_\Interface\AddOns\SlackHacks_Config'
$script:items[$mainPath] = [pscustomobject]@{ LinkType = 'Junction'; Target = $sourceDir }
$script:items[$configPath] = [pscustomobject]@{ LinkType = 'Junction'; Target = 'C:\Old' }
$script:created = @()
& $setup
if ($script:created.Count -ne 1 -or $script:created[0].Target -ne $configDir -or
    $script:removed.Count -ne 1 -or $script:removed[0] -ne $configPath) {
    throw 'Correct links should be kept and stale junctions should be replaced.'
}

$script:items[$configPath] = [pscustomobject]@{ LinkType = $null }
$script:created = @()
$script:removed = @()
$script:statuses = @()
& $setup
if ($script:created.Count -ne 0 -or $script:removed.Count -ne 0 -or
    -not ($script:statuses -match 'Finished with errors')) {
    throw 'An existing non-junction must remain untouched and be reported as an error.'
}

$script:items.Remove($configPath)
$script:failPath = $configPath
$script:statuses = @()
& $setup
if (-not ($script:statuses -match 'Finished with errors')) {
    throw 'A junction creation failure must be reported.'
}

Write-Output 'Addon folder link tests passed.'
