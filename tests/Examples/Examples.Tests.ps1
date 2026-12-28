Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')

    $examplesPath = Join-Path -Path (Get-RepoRootPath) -ChildPath 'examples'
}

Describe 'examples/README.md' {
    BeforeAll {
        $readme = Get-Content -Path (Join-Path -Path $examplesPath -ChildPath 'README.md') -Raw
        $documentedFiles = @([regex]::Matches($readme, '[\w-]+\.psd1') | ForEach-Object { $_.Value } | Sort-Object -Unique)
        $existingFiles = @(Get-ChildItem -Path (Join-Path -Path $examplesPath -ChildPath 'workflows') -Filter '*.psd1' -File -Recurse |
                ForEach-Object { $_.Name })
    }

    It 'names only workflow files that exist' {
        $documentedFiles | Should -Not -BeNullOrEmpty
        @($documentedFiles | Where-Object { $_ -notin $existingFiles }) | Should -BeNullOrEmpty
    }

    It 'lists every workflow file' {
        @($existingFiles | Where-Object { $_ -notin $documentedFiles }) | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-LeaverWithManagerOOF.ps1' {
    It 'builds a plan with the manager from the directory' {
        # Isolated process: the script imports IdLE itself, and the lookup stub must not leak into other tests.
        $scriptPath = Join-Path -Path $examplesPath -ChildPath 'Invoke-LeaverWithManagerOOF.ps1'
        $result = Invoke-IdleIsolatedPwsh -Script @"
function Get-ADUser {
    param(`$Identity, `$Properties)
    if (`$Identity -eq 'user') { return [pscustomobject]@{ Manager = 'CN=Boss,DC=contoso,DC=com' } }
    return [pscustomobject]@{ DisplayName = 'The Boss'; Mail = 'boss@contoso.com' }
}
`$plan = & '$scriptPath' -UserPrincipalName 'user@contoso.com' 6>`$null
'steps=' + `$plan.Steps.Count
(`$plan.Steps | Where-Object Type -eq 'IdLE.Step.Mailbox.EnsureOutOfOffice').With.Config.InternalMessage
"@

        $result.ExitCode | Should -Be 0 -Because $result.StdErr
        $result.StdOut | Should -Match 'steps=4'
        $result.StdOut | Should -Match 'mailto:boss@contoso\.com">The Boss<'
    }
}
