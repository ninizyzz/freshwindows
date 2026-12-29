$ErrorActionPreference = 'Stop'
$setupPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'setup.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($setupPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "setup.ps1 contains parse errors: $parseErrors" }

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

# Exercise the real Chocolatey invocation against a harmless stub.
$chocoCommand = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'choco' }, $true)
Assert-True ($null -ne $chocoCommand) 'Could not find the Chocolatey invocation.'
function choco { $script:chocoArgs = @($args) }
& ([scriptblock]::Create($chocoCommand.Extent.Text))
Assert-True ($script:chocoArgs -contains 'pyenv-win') 'Expected pyenv-win in the package list.'
Assert-True (-not ($script:chocoArgs -contains 'Start-Sleep')) 'Sleep command was passed to Chocolatey as a package.'
Assert-True (-not ($script:chocoArgs -contains '-Seconds')) 'Sleep option was passed to Chocolatey.'
Write-Output 'PASS: Chocolatey receives only intended package arguments.'

# Test the Winget preflight without opening the Store or changing the machine.
$source = Get-Content -Raw -Path $setupPath
$wingetSection = [regex]::Match($source, '(?s)# Ensure Winget.*?(?=# Install essential applications)').Value
Assert-True (-not [string]::IsNullOrWhiteSpace($wingetSection)) 'Could not find the Winget preflight.'
function Get-AppxPackage { param($Name, $ErrorAction) }
function Get-Command { param($Name, $ErrorAction) if ($script:wingetAvailable) { 'winget' } }
function Start-Process { param($FilePath) $script:storeOpened = $true }
function Read-Host { param($Prompt) $script:wingetAvailable = $true }
$script:wingetAvailable = $false
$script:storeOpened = $false
& ([scriptblock]::Create($wingetSection))
Assert-True $script:storeOpened 'Missing Winget did not trigger the installation prompt.'
$script:wingetAvailable = $true
$script:storeOpened = $false
& ([scriptblock]::Create($wingetSection))
Assert-True (-not $script:storeOpened) 'Installed Winget unnecessarily triggered the installation prompt.'
Write-Output 'PASS: Winget preflight handles absent and present commands.'
function Read-Host { param($Prompt) }
$script:wingetAvailable = $false
$failedAsExpected = $false
try { & ([scriptblock]::Create($wingetSection)) } catch { $failedAsExpected = $true }
Assert-True $failedAsExpected 'Setup continued even though Winget remained unavailable.'
Write-Output 'PASS: Winget preflight stops if manual installation is incomplete.'

# Evaluate the actual profile line with a stubbed Oh My Posh executable.
$profileCommand = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Add-Content' }, $true)
Assert-True ($null -ne $profileCommand) 'Could not find the profile configuration.'
function Add-Content { param($Path, $Value) $script:profileLine = $Value }
function oh-my-posh {
    if ($args[0] -eq 'get') { '{"path":"C:\\test\\theme.json"}' }
    if ($args[0] -eq 'init') { $script:themeArgument = $args[3]; '# harmless stub' }
}
$pws7Profile = 'unused'
& ([scriptblock]::Create($profileCommand.Extent.Text))
& ([scriptblock]::Create($script:profileLine))
Assert-True ($script:themeArgument -eq 'jandedobbeleer') "Wrong Oh My Posh theme argument: $script:themeArgument"
Write-Output 'PASS: PowerShell profile initializes the intended theme.'

# Verify settings are downloaded only after the parent directory exists.
$settingsSection = [regex]::Match($source, '(?s)# Apply VS Code settings.*\z').Value
Assert-True (-not [string]::IsNullOrWhiteSpace($settingsSection)) 'Could not find VS Code settings step.'
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing)
    Assert-True (Test-Path -LiteralPath (Split-Path -Parent $OutFile) -PathType Container) 'VS Code settings directory was not created.'
    $script:settingsDownloadCalled = $true
}
$oldAppData = $env:APPDATA
$testAppData = Join-Path $PSScriptRoot ('.test-appdata-' + [guid]::NewGuid().ToString())
try {
    $env:APPDATA = $testAppData
    & ([scriptblock]::Create($settingsSection))
    Assert-True $script:settingsDownloadCalled 'VS Code settings download was not called.'
} finally {
    $env:APPDATA = $oldAppData
    if (Test-Path -LiteralPath $testAppData) { Remove-Item -Recurse -Force -LiteralPath $testAppData }
}
Write-Output 'PASS: VS Code settings parent directory exists before download.'

# A failed Chocolatey run must stop setup rather than using missing packages.
$installSection = [regex]::Match($source, '(?s)# Install essential applications.*?(?=# Add pyenv to the current session)').Value
function choco { $global:LASTEXITCODE = 1 }
function Start-Sleep { param($Seconds) }
$failedAsExpected = $false
try { & ([scriptblock]::Create($installSection)) } catch { $failedAsExpected = $true }
Assert-True $failedAsExpected 'A failed Chocolatey install did not stop setup.'
Write-Output 'PASS: A failed Chocolatey install stops setup.'

# Python installation and selection must both report failures.
$pythonSection = [regex]::Match($source, '(?s)# Install Python 3\.13.*?(?=# Apply common Windows settings tweaks)').Value
function pyenv {
    if ($args[0] -eq 'install') { $global:LASTEXITCODE = $script:installExitCode }
    if ($args[0] -eq 'global') { $script:globalCalled = $true; $global:LASTEXITCODE = $script:globalExitCode }
}
$script:installExitCode = 1
$script:globalExitCode = 0
$script:globalCalled = $false
$failedAsExpected = $false
try { & ([scriptblock]::Create($pythonSection)) } catch { $failedAsExpected = $true }
Assert-True ($failedAsExpected -and -not $script:globalCalled) 'Failed Python installation did not stop setup before selection.'
$script:installExitCode = 0
$script:globalExitCode = 1
$failedAsExpected = $false
try { & ([scriptblock]::Create($pythonSection)) } catch { $failedAsExpected = $true }
Assert-True $failedAsExpected 'Failed Python version selection did not stop setup.'
Write-Output 'PASS: Python installation and selection failures stop setup.'
$script:installExitCode = 0
$script:globalExitCode = 0
$script:globalCalled = $false
& ([scriptblock]::Create($pythonSection))
Assert-True $script:globalCalled 'Successful Python installation did not select the version.'
Write-Output 'PASS: Successful Python installation selects the version.'

$poshSection = [regex]::Match($source, '(?s)# Install Oh My Posh.*?(?=# Add Oh My Posh)').Value
function winget { $global:LASTEXITCODE = 1 }
$failedAsExpected = $false
try { & ([scriptblock]::Create($poshSection)) } catch { $failedAsExpected = $true }
Assert-True $failedAsExpected 'A failed Oh My Posh install did not stop setup.'
Write-Output 'PASS: Failed Oh My Posh installation stops setup.'
