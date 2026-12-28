Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
}

Describe 'docs/use/quickstart.md' {
    It 'runs from the first to the last step' {
        $repoRoot = Get-RepoRootPath
        $guide = (Get-Content -Path (Join-Path -Path $repoRoot -ChildPath 'docs/use/quickstart.md') -Raw) -replace "`r`n", "`n"

        # The section "What to do next" clones the repository and is not part of the guided steps.
        $steps = ($guide -split '(?m)^## What to do next$')[0]
        $blocks = @([regex]::Matches($steps, '(?ms)^```powershell\n(.*?)^```') | ForEach-Object { $_.Groups[1].Value })
        $blocks.Count | Should -BeGreaterOrEqual 6

        $script = "`$ErrorActionPreference = 'Stop'`n" + ($blocks -join "`n") + "`n'workflow=' + `$workflowPath`n'result=' + `$result.Status"
        $modulePath = (Join-Path -Path $repoRoot -ChildPath 'src') + [System.IO.Path]::PathSeparator + $env:PSModulePath

        $result = Invoke-IdleIsolatedPwsh -Script $script -Environment @{ PSModulePath = $modulePath }

        $result.ExitCode | Should -Be 0 -Because $result.StdErr
        $result.StdOut | Should -Match 'result=Completed'
        $result.StdOut | Should -Match ([regex]::Escape('workflow=' + [System.IO.Path]::GetTempPath()))
    }
}
