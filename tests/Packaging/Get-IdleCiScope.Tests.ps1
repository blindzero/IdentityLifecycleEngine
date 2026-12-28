Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')

    $script:RepoRoot = Get-RepoRootPath
    $script:ScopeScriptPath = Join-Path $script:RepoRoot 'tools/Get-IdleCiScope.ps1'
}

Describe 'Get-IdleCiScope.ps1' {

    Context 'File classification' {

        It 'maps <File> to Code=<Code>, Reference=<Reference>, Site=<Site>' -ForEach @(
            @{ File = 'src/IdLE.Core/Private/Test.ps1'; Code = $true; Reference = $true; Site = $false }
            @{ File = 'src/IdLE.Core/README.md'; Code = $false; Reference = $true; Site = $false }
            @{ File = 'tests/Core/Test.Tests.ps1'; Code = $true; Reference = $false; Site = $false }
            @{ File = 'tools/Test-DocsConsistency.ps1'; Code = $true; Reference = $true; Site = $true }
            @{ File = 'docs/use/installation.md'; Code = $false; Reference = $false; Site = $true }
            @{ File = 'docs/reference/steps.md'; Code = $false; Reference = $true; Site = $true }
            @{ File = 'docs/reference/capabilities.md'; Code = $true; Reference = $true; Site = $true }
            @{ File = 'docs/extend/events.md'; Code = $true; Reference = $false; Site = $true }
            @{ File = 'docs/use/quickstart.md'; Code = $true; Reference = $false; Site = $true }
            @{ File = 'docs/use/workflows/conditions.md'; Code = $true; Reference = $false; Site = $true }
            @{ File = 'website/src/pages/index.js'; Code = $false; Reference = $false; Site = $true }
            @{ File = 'examples/workflows/templates/ad-joiner.psd1'; Code = $true; Reference = $false; Site = $true }
            @{ File = 'examples/workflows/mock/joiner-minimal.psd1'; Code = $true; Reference = $false; Site = $false }
            @{ File = 'examples/README.md'; Code = $true; Reference = $false; Site = $false }
            @{ File = 'LICENSE.md'; Code = $true; Reference = $false; Site = $false }
            @{ File = 'README.md'; Code = $false; Reference = $false; Site = $false }
            @{ File = '.github/dependabot.yml'; Code = $true; Reference = $false; Site = $false }
            @{ File = '.github/workflows/release.yml'; Code = $true; Reference = $true; Site = $true }
        ) {
            $scope = & $script:ScopeScriptPath -ChangedFile $File

            $scope.Code | Should -Be $Code
            $scope.Reference | Should -Be $Reference
            $scope.Site | Should -Be $Site
        }

        It 'counts unknown files as code: <_>' -ForEach @(
            'new-folder/file.txt'
            'LICENSE'
            'docsify/index.html'
            'Docs/use/installation.txt'
        ) {
            (& $script:ScopeScriptPath -ChangedFile $_).Code | Should -BeTrue
        }

        It 'combines the areas of all files' {
            $scope = & $script:ScopeScriptPath -ChangedFile 'README.md', 'tests/Core/Test.Tests.ps1', 'website/README.md'

            $scope.Code | Should -BeTrue
            $scope.Reference | Should -BeFalse
            $scope.Site | Should -BeTrue
        }

        It 'selects every area for an empty change set' {
            $scope = & $script:ScopeScriptPath -ChangedFile @()

            @($scope.Code, $scope.Reference, $scope.Site) | Should -Be @($true, $true, $true)
        }

        It 'selects every area with -All' {
            $scope = & $script:ScopeScriptPath -All

            @($scope.Code, $scope.Reference, $scope.Site) | Should -Be @($true, $true, $true)
        }

        It 'knows only tested documentation files that exist' {
            $source = Get-Content -Path $script:ScopeScriptPath -Raw
            $list = [regex]::Match($source, '(?s)\$testedMarkdown = @\((.*?)\n\)').Groups[1].Value
            $files = @([regex]::Matches($list, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })

            $files.Count | Should -BeGreaterThan 0
            foreach ($file in $files) {
                Join-Path $script:RepoRoot $file | Should -Exist
            }
        }
    }

    Context 'Changed files from git' {

        BeforeAll {
            $script:GitRepo = Join-Path $TestDrive 'repo'
            $null = New-Item -Path $script:GitRepo -ItemType Directory

            $script:InvokeGit = {
                $output = & git -C $script:GitRepo -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false @args 2>&1
                if ($LASTEXITCODE -ne 0) {
                    throw "git $args failed: $output"
                }
            }

            $script:AddCommit = {
                param([string] $Path)

                $fullPath = Join-Path $script:GitRepo $Path
                $null = New-Item -Path (Split-Path -Path $fullPath -Parent) -ItemType Directory -Force
                Set-Content -LiteralPath $fullPath -Value "content of $Path"
                & $script:InvokeGit add --all
                & $script:InvokeGit commit -m $Path
            }

            & $script:InvokeGit init
            & $script:AddCommit 'src/Module/File.ps1'
        }

        It 'counts a rename with its old and its new path' {
            $null = New-Item -Path (Join-Path $script:GitRepo 'website') -ItemType Directory -Force
            & $script:InvokeGit mv 'src/Module/File.ps1' 'website/File.ps1'
            & $script:InvokeGit commit -m 'rename'

            $scope = & $script:ScopeScriptPath -RepositoryPath $script:GitRepo -BaseRef 'HEAD~1'

            $scope.Code | Should -BeTrue
            $scope.Reference | Should -BeTrue
            $scope.Site | Should -BeTrue
        }

        It 'classifies paths with special characters' {
            & $script:AddCommit "website/$([char]0x00FC)ber uns.md"

            $scope = & $script:ScopeScriptPath -RepositoryPath $script:GitRepo -BaseRef 'HEAD~1'

            $scope.Code | Should -BeFalse
            $scope.Reference | Should -BeFalse
            $scope.Site | Should -BeTrue
        }

        It 'throws when the base ref does not exist' {
            { & $script:ScopeScriptPath -RepositoryPath $script:GitRepo -BaseRef 'does-not-exist' 2>$null } |
                Should -Throw '*git diff failed*'
        }
    }
}
