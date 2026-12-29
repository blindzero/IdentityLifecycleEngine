Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    $script:AuditScript = Join-Path -Path (Get-RepoRootPath) -ChildPath 'tools/Test-DocsConsistency.ps1'

    # A small website: one page in the sidebar, and one page that the website excludes.
    function Invoke-TestAudit {
        param([string] $Page = 'Text', [string] $ExcludedPage = 'Text', [switch] $NotInSidebar)

        $root = (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid()))).FullName
        $null = New-Item -ItemType Directory -Path "$root/docs/extend", "$root/website"
        Set-Content -Path "$root/docs/page.md" -Value $Page
        Set-Content -Path "$root/docs/extend/guide.md" -Value $ExcludedPage
        Set-Content -Path "$root/website/docusaurus.config.js" -Value "module.exports = { docs: { exclude: ['extend/guide.md'] } };"
        Set-Content -Path "$root/website/sidebars.js" -Value "module.exports = { docs: [$(if (-not $NotInSidebar) { "'page'" })] };"

        $output = & pwsh -NoProfile -File $script:AuditScript -DocsPath "$root/docs" -WebsitePath "$root/website" -OutputJsonPath "$root/audit.json"
        $exitCode = $LASTEXITCODE
        $report = Get-Content -Path "$root/audit.json" -Raw | ConvertFrom-Json
        return @{ ExitCode = $exitCode; Report = $report; Output = $output -join "`n" }
    }
}

Describe 'Test-DocsConsistency.ps1' {
    It 'passes, and does not report an excluded page as an orphan or as an MDX risk' {
        $audit = Invoke-TestAudit -Page '[guide](./extend/guide.md)' -ExcludedPage 'A <placeholder>, see [page](../page.md).'

        $audit.ExitCode | Should -Be 0 -Because $audit.Output
        $audit.Report.ExcludedDocsFileCount | Should -Be 1
    }

    It 'reports a dead link on <Case>' -ForEach @(
        @{ Case = 'a page of the website'; Pages = @{ Page = '[x](./missing.md)' } }
        @{ Case = 'an excluded page'; Pages = @{ ExcludedPage = '[x](../use/missing.md#anchor)' } }
    ) {
        $audit = Invoke-TestAudit @Pages

        $audit.ExitCode | Should -Be 1
        @($audit.Report.LinkIssues).Count | Should -Be 1
        $audit.Report.LinkIssues[0].Target | Should -BeLike '*missing.md*'
    }

    It 'reports a page of the website that is not in the sidebar' {
        $audit = Invoke-TestAudit -NotInSidebar

        $audit.ExitCode | Should -Be 1
        $audit.Report.OrphanDocIds | Should -Be @('page')
    }

    It 'reports an MDX risk on a page of the website' {
        $audit = Invoke-TestAudit -Page 'A <placeholder>'

        $audit.ExitCode | Should -Be 1
        @($audit.Report.MdxRisks).Count | Should -Be 1
    }
}
