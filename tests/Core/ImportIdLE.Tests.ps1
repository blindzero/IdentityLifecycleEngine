Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    $script:RepoRoot = Get-RepoRootPath
    $script:ImportScript = Join-Path -Path $script:RepoRoot -ChildPath 'tools/import-idle.ps1'
}

Describe 'Import-IdLE helper script' {
    Context 'Execution' {
        It 'import-idle.ps1 executes without errors' {
            { & $script:ImportScript -ErrorAction Stop } | Should -Not -Throw
        }
    }
}
