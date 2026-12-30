[CmdletBinding()]
param(
    # Path to the IdLE module manifest to import for documentation generation.
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $ModuleManifestPath,

    # Output folder for generated cmdlet Markdown files.
    # The folder will be created if it does not exist.
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $OutputFolder,

    # Optional: Create/overwrite an index Markdown file that links all generated cmdlet pages.
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $IndexPath,

    # Optional: Command names to exclude from generation (exact match).
    [Parameter()]
    [string[]] $ExcludeCommands = @(),

    # Install platyPS automatically if it is missing (requires internet access).
    [Parameter()]
    [switch] $InstallPlatyPS
)

<#
.SYNOPSIS
Generates Markdown reference documentation for IdLE cmdlets using platyPS.

.DESCRIPTION
This script imports the IdLE module from the current repository clone and then uses the classic
platyPS module (PowerShell Gallery) to generate Markdown reference pages for exported public cmdlets.

Important:
- This generator intentionally uses ONLY the classic 'platyPS' module and the cmdlet 'New-MarkdownHelp'.
- No fallback to 'Microsoft.PowerShell.PlatyPS' is implemented on purpose to avoid API instability.

It also generates an index page (docs/reference/cmdlets.md).

The pages keep the usual structure of PowerShell help (SYNOPSIS, SYNTAX, ...). A second pass changes the output of
platyPS for the website:
- Text outside of code is escaped for MDX. Code stays as it is.
- Examples have the language powershell.
- Empty sections and the common parameter ProgressAction, which this platyPS version does not know, are removed.

.PARAMETER ModuleManifestPath
Path to the IdLE module manifest (IdLE.psd1). Defaults to ./src/IdLE/IdLE.psd1 relative to this script.

.PARAMETER OutputFolder
Output folder for the per-cmdlet Markdown files. Defaults to ./docs/reference/cmdlets relative to this script.

.PARAMETER IndexPath
Path to the index Markdown file. Defaults to ./docs/reference/cmdlets.md relative to this script.

.PARAMETER ExcludeCommands
Command names to exclude (exact match). Useful if some exported commands are internal or experimental.

.PARAMETER InstallPlatyPS
If specified, installs platyPS automatically when it is not available. For CI pipelines, you may prefer
pre-installing dependencies and omitting this switch.

.EXAMPLE
pwsh ./tools/Generate-IdleCmdletReference.ps1

.EXAMPLE
pwsh ./tools/Generate-IdleCmdletReference.ps1 -InstallPlatyPS

.OUTPUTS
System.IO.FileInfo
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-IdleRepoPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Path
    )

    return (Resolve-Path -Path $Path).Path
}

function Import-IdlePlatyPS {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [switch] $AllowInstall
    )

    $moduleName = 'platyPS'

    if (Get-Module -ListAvailable -Name $moduleName) {
        Import-Module -Name $moduleName -ErrorAction Stop | Out-Null
        return
    }

    if (-not $AllowInstall) {
        throw "Required module '$moduleName' is not installed. Install it (PowerShell Gallery) or rerun with -InstallPlatyPS."
    }

    if (-not (Get-Command -Name Install-Module -ErrorAction SilentlyContinue)) {
        throw "Cannot auto-install '$moduleName' because 'Install-Module' is not available. Install '$moduleName' manually and retry."
    }

    Install-Module -Name $moduleName -Scope CurrentUser -Force -AllowClobber -ErrorAction Stop | Out-Null
    Import-Module -Name $moduleName -ErrorAction Stop | Out-Null
}

function Get-IdleCmdletMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $ModuleName,

        [Parameter()]
        [string[]] $Exclude = @()
    )

    $cmds = Get-Command -Module $ModuleName -CommandType Function, Cmdlet -ErrorAction Stop |
        Where-Object { $_.Name -and $_.Name -notin $Exclude } |
        Sort-Object -Property Name -Unique

    foreach ($cmd in $cmds) {
        $help = $null
        try {
            $help = Get-Help -Name $cmd.Name -Full -ErrorAction Stop
        }
        catch {
            # Missing help should not fail generation; we reflect it in the synopsis.
            Write-Verbose "Help not available for '$($cmd.Name)': $($_.Exception.Message)"
        }

        $synopsis = ''
        if ($null -ne $help -and $help.Synopsis) {
            $synopsis = ($help.Synopsis | Out-String).Trim()
        }

        if ([string]::IsNullOrWhiteSpace($synopsis)) {
            $synopsis = 'No synopsis available (missing comment-based help).'
        }

        [pscustomobject]@{
            Name     = $cmd.Name
            Synopsis = $synopsis
        }
    }
}

function ConvertTo-IdleMdxSafeText {
    <#
    .SYNOPSIS
    Escapes Markdown text for MDX. Inline code stays as it is.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Text
    )

    # platyPS escapes the backticks of inline code in the help.
    $segments = @(($Text -replace '\\`', '`') -split '`')
    for ($i = 0; $i -lt $segments.Count; $i += 2) {
        # Outside of inline code, MDX reads < as a tag and { as an expression.
        $segments[$i] = $segments[$i] -replace '\\?<', '&lt;' -replace '\\?>', '&gt;' -replace '\\?([{}])', '\$1'
    }

    return $segments -join '`'
}

function ConvertTo-IdleCmdletPage {
    <#
    .SYNOPSIS
    Changes a page of platyPS for the website.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Markdown
    )

    $text = $Markdown -replace "`r`n?", "`n"

    # ProgressAction is a common parameter since PowerShell 7.4. platyPS lists it as a parameter of the command.
    $text = [regex]::Replace($text, '(?ms)^### -ProgressAction\n.*?(?=^### )', '')
    $text = $text -replace '\s\[-ProgressAction <ActionPreference>\]', ''
    $text = $text.Replace('-PipelineVariable, -Verbose', '-PipelineVariable, -ProgressAction, -Verbose')
    $text = $text.Replace('http://go.microsoft.com', 'https://go.microsoft.com')

    # The first line is the front matter of platyPS. Generated pages cannot be edited on GitHub.
    $text = [regex]::Replace($text, '\A---\n', "---`n# Generated by tools/Generate-IdleCmdletReference.ps1. Do not edit by hand.`ncustom_edit_url: null`n")

    $lines = [System.Collections.Generic.List[string]]::new()
    $section = ''
    $inFrontMatter = $false
    $inCode = $false
    $lineNumber = 0
    foreach ($line in ($text.TrimEnd() -split "`n")) {
        $lineNumber++
        if ($line -eq '---' -and ($lineNumber -eq 1 -or $inFrontMatter)) {
            $inFrontMatter = -not $inFrontMatter
        }
        elseif ($line.StartsWith('```')) {
            $inCode = -not $inCode
            if ($inCode -and $line -eq '```') {
                $line = if ($section -eq 'EXAMPLES') { '```powershell' } else { '```text' }
            }
        }
        elseif (-not $inCode -and -not $inFrontMatter) {
            if ($line.StartsWith('## ')) { $section = $line.Substring(3) }
            if ($line -match '\{\{\s*Fill') {
                throw "The help is not complete: $line"
            }
            $line = ConvertTo-IdleMdxSafeText -Text $line
        }
        $lines.Add($line)
    }
    $text = ($lines -join "`n") + "`n"

    # Sections without content, for example INPUTS and RELATED LINKS. A heading needs an empty line before it.
    $text = [regex]::Replace($text, '(?m)^## [A-Z ]+\n\s*(?=^## |\z)', '')
    $text = [regex]::Replace($text, '(?m)(?<=[^\n])\n(?=##+ )', "`n`n")
    return $text.TrimEnd() + "`n"
}

function Update-IdleCmdletPage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $FolderPath
    )

    foreach ($file in Get-ChildItem -Path $FolderPath -Filter '*.md' -File) {
        try {
            $page = ConvertTo-IdleCmdletPage -Markdown (Get-Content -Path $file.FullName -Raw)
        }
        catch {
            throw "$($file.BaseName): $($_.Exception.Message)"
        }
        Set-Content -Path $file.FullName -Value $page -Encoding utf8 -NoNewline
    }
}

function New-IdleCmdletIndexMarkdown {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $IndexPath,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $OutputFolder,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [pscustomobject[]] $Cmdlets
    )

    $indexDir = Split-Path -Path $IndexPath -Parent
    if (-not (Test-Path -Path $indexDir)) {
        New-Item -Path $indexDir -ItemType Directory -Force | Out-Null
    }

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($line in '---', '# Generated by tools/Generate-IdleCmdletReference.ps1. Do not edit by hand.', 'title: Cmdlets', 'sidebar_label: Cmdlets',
        'doc_type: navigation', 'custom_edit_url: null', '---', '', 'The module `IdLE` exports these commands. All other functions are internal.', '', '| Cmdlet | Description |', '| --- | --- |') {
        $lines.Add($line)
    }

    foreach ($cmd in ($Cmdlets | Sort-Object -Property Name)) {
        $mdFile = Join-Path -Path $OutputFolder -ChildPath "$($cmd.Name).md"
        if (-not (Test-Path -Path $mdFile)) {
            continue
        }

        # Build a relative link for GitHub rendering.
        $relative = [System.IO.Path]::GetRelativePath($indexDir, $mdFile) -replace '\\', '/'

        # Escape table-sensitive characters in synopsis.
        $synopsis = (ConvertTo-IdleMdxSafeText -Text $cmd.Synopsis) -replace '\|', '\|'

        $lines.Add("| [$($cmd.Name)]($relative) | $synopsis |")
    }
    $lines.Add('')

    $indexContent = $lines -join "`n"

    Write-Verbose "Writing index file: $IndexPath"
    Set-Content -Path $IndexPath -Value $indexContent -Encoding utf8 -NoNewline

    $indexFile = Get-Item -Path $IndexPath
    "Generated cmdlet reference index: $($indexFile.FullName) ($($indexFile.Length) bytes)"
}

# Resolve defaults relative to this script to keep usage simple in a repo clone.
$repoRoot = Split-Path -Path $PSScriptRoot -Parent

if (-not $PSBoundParameters.ContainsKey('ModuleManifestPath')) {
    $ModuleManifestPath = Join-Path -Path $repoRoot -ChildPath 'src/IdLE/IdLE.psd1'
}
if (-not $PSBoundParameters.ContainsKey('OutputFolder')) {
    $OutputFolder = Join-Path -Path $repoRoot -ChildPath 'docs/reference/cmdlets'
}
if (-not $PSBoundParameters.ContainsKey('IndexPath')) {
    $IndexPath = Join-Path -Path $repoRoot -ChildPath 'docs/reference/cmdlets.md'
}

$ModuleManifestPath = Resolve-IdleRepoPath -Path $ModuleManifestPath

# Ensure output folder exists.
if (-not (Test-Path -Path $OutputFolder)) {
    New-Item -Path $OutputFolder -ItemType Directory -Force | Out-Null
}

# Load classic platyPS dependency (hard requirement).
Import-IdlePlatyPS -AllowInstall:$InstallPlatyPS

if (-not (Get-Command -Name 'New-MarkdownHelp' -ErrorAction SilentlyContinue)) {
    throw "platyPS is loaded but 'New-MarkdownHelp' is not available. Ensure you installed the classic 'platyPS' module."
}

# Import IdLE from working tree (deterministic doc generation).
Remove-Module -Name 'IdLE*' -Force -ErrorAction SilentlyContinue
Import-Module -Name $ModuleManifestPath -Force -ErrorAction Stop

$moduleNameForDocs = 'IdLE'

# Determine exported commands and synopsis (for index generation).
$cmdletMetadata = @(Get-IdleCmdletMetadata -ModuleName $moduleNameForDocs -Exclude $ExcludeCommands)

if ($cmdletMetadata.Count -eq 0) {
    throw "No exported commands found in module '$moduleNameForDocs'. Ensure the manifest exports public functions."
}

# Generate per-cmdlet Markdown using classic platyPS.
New-MarkdownHelp -Module $moduleNameForDocs -OutputFolder $OutputFolder -Force | Out-Null
Update-MarkdownHelp -Path $OutputFolder -Force | Out-Null

# Change the output of platyPS for the website.
Update-IdleCmdletPage -FolderPath $OutputFolder

# Create/overwrite the index page (table with synopsis).
New-IdleCmdletIndexMarkdown -IndexPath $IndexPath -OutputFolder $OutputFolder -Cmdlets $cmdletMetadata
