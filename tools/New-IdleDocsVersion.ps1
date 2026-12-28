<#
.SYNOPSIS
Creates the documentation snapshot of a minor version for the website.

.DESCRIPTION
Freezes the documentation for a release with 'docusaurus docs:version' and adapts the snapshot:

- The workflow templates that provider pages embed are copied to website/versioned_examples/version-<Version>/ and
  the imports of the snapshot point to the copies. Otherwise the pages would change with main.
- docs/assets is removed from the snapshot. The website serves these files from website/static/assets.

The website then shows the snapshot under /docs and the documentation of main under /docs/next. Commit the changes
under website/. See docs/develop/releases.md for the process.

.PARAMETER Version
Minor version, e.g. 1.0. There is one snapshot for all patch releases of a minor version.

.PARAMETER RepoRootPath
Repository root. Defaults to the parent directory of the script folder.

.EXAMPLE
pwsh -NoProfile -File ./tools/New-IdleDocsVersion.ps1 -Version 1.0

.OUTPUTS
None. Writes the snapshot and throws on failure.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^(0|[1-9]\d*)\.(0|[1-9]\d*)$')]
    [string] $Version,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $RepoRootPath = (Split-Path -Path $PSScriptRoot -Parent)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$websitePath = Join-Path -Path $RepoRootPath -ChildPath 'website'
$snapshotPath = Join-Path -Path $websitePath -ChildPath 'versioned_docs' -AdditionalChildPath "version-$Version"
$examplesPath = Join-Path -Path $websitePath -ChildPath 'versioned_examples' -AdditionalChildPath "version-$Version"

foreach ($path in $snapshotPath, $examplesPath) {
    if (Test-Path -LiteralPath $path) {
        throw "The snapshot '$Version' already exists: $path. To correct released documentation, edit the snapshot."
    }
}

if (-not (Test-Path -LiteralPath (Join-Path -Path $websitePath -ChildPath 'node_modules') -PathType Container)) {
    throw "The website dependencies are not installed. Run 'npm ci' in $websitePath first."
}

Push-Location -LiteralPath $websitePath
try {
    npx docusaurus docs:version $Version
    if ($LASTEXITCODE -ne 0) {
        throw "'docusaurus docs:version $Version' failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}

$assetsPath = Join-Path -Path $snapshotPath -ChildPath 'assets'
if (Test-Path -LiteralPath $assetsPath) {
    Remove-Item -LiteralPath $assetsPath -Recurse -Force
}

# Imports such as: import AdJoiner from '@site/../examples/workflows/templates/ad-joiner.psd1';
$importPattern = "@site/\.\./(?<Source>examples/[^'""]+/(?<Name>[^/'""]+))"
$templates = @{}

foreach ($page in @(Get-ChildItem -LiteralPath $snapshotPath -Recurse -File | Where-Object { $_.Extension -in '.md', '.mdx' })) {
    $content = [System.IO.File]::ReadAllText($page.FullName)
    $importMatches = [regex]::Matches($content, $importPattern)

    foreach ($importMatch in $importMatches) {
        $name = $importMatch.Groups['Name'].Value
        $source = $importMatch.Groups['Source'].Value
        if ($templates.ContainsKey($name) -and $templates[$name] -ne $source) {
            throw "Two templates have the same file name '$name': $($templates[$name]) and $source."
        }
        $templates[$name] = $source
    }

    if ($importMatches.Count -gt 0) {
        $content = [regex]::Replace($content, $importPattern, "@site/versioned_examples/version-$Version/`${Name}")
        [System.IO.File]::WriteAllText($page.FullName, $content)
    }

    if ($content.Contains('@site/../')) {
        throw "The snapshot page '$($page.FullName)' still imports a file from outside of the website."
    }
}

if ($templates.Count -gt 0) {
    $null = New-Item -Path $examplesPath -ItemType Directory -Force
    foreach ($name in $templates.Keys) {
        Copy-Item -LiteralPath (Join-Path -Path $RepoRootPath -ChildPath $templates[$name]) -Destination $examplesPath
    }
}

Write-Host "Created the documentation snapshot '$Version' with $($templates.Count) templates."
