<#
.SYNOPSIS
Determines which CI areas are affected by a set of changed files.

.DESCRIPTION
The CI workflow always starts and decides per job what to run. This script is the single source of truth for that
decision. It maps changed files to three areas:

- Code:      Pester and PSScriptAnalyzer
- Reference: cmdlet and step reference checks
- Site:      docs audit and website build

The mapping fails safe: a file that no rule knows counts as code, and an empty change set selects every area.

.PARAMETER ChangedFile
Repository-relative paths of the changed files, with forward slashes.

.PARAMETER BaseRef
Git ref to compare from. Changed files are read from git. A rename is reported with its old and its new path.

.PARAMETER HeadRef
Git ref to compare to. Defaults to HEAD.

.PARAMETER RepositoryPath
Path of the git repository. Defaults to the parent directory of the 'tools' folder.

.PARAMETER All
Selects every area regardless of the changed files.

.EXAMPLE
./tools/Get-IdleCiScope.ps1 -ChangedFile 'docs/use/installation.md'

.EXAMPLE
./tools/Get-IdleCiScope.ps1 -BaseRef 'origin/main'

.EXAMPLE
./tools/Get-IdleCiScope.ps1 -All

.OUTPUTS
PSCustomObject with the boolean properties Code, Reference and Site.
#>

[CmdletBinding(DefaultParameterSetName = 'Files')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Files')]
    [AllowEmptyCollection()]
    [string[]] $ChangedFile,

    [Parameter(Mandatory, ParameterSetName = 'Git')]
    [ValidateNotNullOrEmpty()]
    [string] $BaseRef,

    [Parameter(ParameterSetName = 'Git')]
    [ValidateNotNullOrEmpty()]
    [string] $HeadRef = 'HEAD',

    [Parameter(ParameterSetName = 'Git')]
    [ValidateNotNullOrEmpty()]
    [string] $RepositoryPath = (Join-Path -Path $PSScriptRoot -ChildPath '..'),

    [Parameter(Mandatory, ParameterSetName = 'All')]
    [switch] $All
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Markdown files that Pester reads. A change can break a test, so they count as code.
# Exception: tests/Examples/DocumentationPages.Tests.ps1 reads all pages and runs in the docs audit job.
$testedMarkdown = @(
    'docs/extend/events.md'
    'docs/reference/capabilities.md'
    'docs/reference/plan-export-format.md'
    'docs/use/quickstart.md'
    'docs/use/walkthrough/01-workflow-definition.md'
    'docs/use/walkthrough/02-request-creation.md'
    'docs/use/walkthrough/03-plan-creation.md'
    'docs/use/walkthrough/04-invoke-results.md'
    'docs/use/walkthrough/05-active-directory.md'
    'docs/use/walkthrough/06-entra-id.md'
    'docs/use/installation.md'
    'docs/use/workflows/conditions.md'
    'docs/use/how-to/read-the-password-of-a-new-account.md'
    'docs/use/how-to/run-only-an-approved-plan.md'
    'docs/use/how-to/skip-step-for-protected-accounts.md'
    'docs/use/plan-export.md'
    'docs/use/workflows/retry.md'
    'docs/use/how-to/find-the-path-of-a-value.md'
    'docs/use/how-to/get-an-access-token-for-entra-id.md'
    'docs/use/how-to/set-an-automatic-reply-from-a-file.md'
    'docs/reference/providers/provider-ad.md'
    'docs/use/how-to/use-the-account-of-the-host-process.md'
    'docs/use/providers.md'
    'docs/use/workflows/context-resolver.md'
    'docs/use/how-to/stop-until-manual-task-is-done.md'
    'examples/README.md'
    'LICENSE.md'
)

$referencePrefixes = @('src/', 'tools/', 'docs/reference/')
$sitePrefixes = @('docs/', 'website/', 'examples/workflows/templates/', 'tools/')

function Test-IdlePathPrefix {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [string[]] $Prefix
    )

    foreach ($candidate in $Prefix) {
        if ($Path.StartsWith($candidate, [System.StringComparison]::Ordinal)) {
            return $true
        }
    }

    return $false
}

function Test-IdleCodePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    if ($testedMarkdown -ccontains $Path) {
        return $true
    }

    if (Test-IdlePathPrefix -Path $Path -Prefix @('docs/', 'website/')) {
        return $false
    }

    return -not $Path.EndsWith('.md', [System.StringComparison]::Ordinal)
}

if ($PSCmdlet.ParameterSetName -eq 'Git') {
    # --no-renames lists a rename as delete + add, so moving a file out of an area still selects that area.
    # -z avoids quoted paths, which would not match any prefix.
    $output = & git -C $RepositoryPath diff --name-only --no-renames -z $BaseRef $HeadRef --
    if ($LASTEXITCODE -ne 0) {
        throw "git diff failed for '$BaseRef' and '$HeadRef' (exit code $LASTEXITCODE)."
    }

    $ChangedFile = @((@($output) -join "`n") -split "`0")
}

$files = @($ChangedFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

$runAll = $All.IsPresent -or $files.Count -eq 0
$scope = [ordered]@{
    Code      = $runAll
    Reference = $runAll
    Site      = $runAll
}

foreach ($file in $files) {
    $isWorkflow = Test-IdlePathPrefix -Path $file -Prefix '.github/workflows/'

    if ($isWorkflow -or (Test-IdleCodePath -Path $file)) {
        $scope.Code = $true
    }
    if ($isWorkflow -or (Test-IdlePathPrefix -Path $file -Prefix $referencePrefixes)) {
        $scope.Reference = $true
    }
    if ($isWorkflow -or (Test-IdlePathPrefix -Path $file -Prefix $sitePrefixes)) {
        $scope.Site = $true
    }
}

[pscustomobject] $scope
