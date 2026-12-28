Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    $script:ScriptPath = Join-Path -Path (Get-RepoRootPath) -ChildPath 'tools' -AdditionalChildPath 'New-IdleDocsVersion.ps1'

    # Replaces 'npx docusaurus docs:version <Version>', which copies docs/ to the snapshot.
    function global:npx {
        $version = $args[2]
        $null = New-Item -Path "versioned_docs/version-$version" -ItemType Directory -Force
        Copy-Item -Path '../docs/*' -Destination "versioned_docs/version-$version" -Recurse
        $global:LASTEXITCODE = 0
    }
}

AfterAll {
    Remove-Item -Path 'Function:\npx'
}

Describe 'New-IdleDocsVersion' {
    BeforeEach {
        $script:Root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
        $files = @{
            'docs/reference/providers/provider-ad.md'     = "import AdJoiner from '@site/../examples/workflows/templates/ad-joiner.psd1';`n`nText`n"
            'docs/about/intro.md'                         = "# Intro`n"
            'docs/assets/logo.png'                        = 'image'
            'examples/workflows/templates/ad-joiner.psd1' = "@{ Name = 'Released' }"
            'website/node_modules/readme.txt'             = ''
        }
        foreach ($file in $files.Keys) {
            $path = Join-Path -Path $script:Root -ChildPath $file
            $null = New-Item -Path (Split-Path -Path $path -Parent) -ItemType Directory -Force
            [System.IO.File]::WriteAllText($path, $files[$file])
        }
        $script:Snapshot = Join-Path -Path $script:Root -ChildPath 'website/versioned_docs/version-1.0'
    }

    It 'freezes the embedded templates and removes the assets' {
        & $script:ScriptPath -Version '1.0' -RepoRootPath $script:Root 6>$null

        Get-Content -Raw -Path "$script:Snapshot/reference/providers/provider-ad.md" |
            Should -Be "import AdJoiner from '@site/versioned_examples/version-1.0/ad-joiner.psd1';`n`nText`n"
        Get-Content -Raw -Path "$script:Root/website/versioned_examples/version-1.0/ad-joiner.psd1" | Should -Be "@{ Name = 'Released' }"
        Test-Path -Path "$script:Snapshot/about/intro.md" | Should -BeTrue
        Test-Path -Path "$script:Snapshot/assets" | Should -BeFalse
        # The documentation of main is unchanged.
        Get-Content -Raw -Path "$script:Root/docs/reference/providers/provider-ad.md" | Should -BeLike '*@site/../examples/*'
        Test-Path -Path "$script:Root/docs/assets/logo.png" | Should -BeTrue
    }

    It 'does not overwrite a snapshot' {
        & $script:ScriptPath -Version '1.0' -RepoRootPath $script:Root 6>$null

        { & $script:ScriptPath -Version '1.0' -RepoRootPath $script:Root 6>$null } | Should -Throw '*already exists*'
    }

    It 'creates nothing for <Problem>' -ForEach @(
        @{ Problem = 'an import from outside of examples'; Import = '@site/../LICENSE.md'; Expected = '*intro.md*not below*' }
        @{ Problem = 'a template that does not exist'; Import = '@site/../examples/workflows/templates/none.psd1'; Expected = '*intro.md*does not exist*' }
        @{ Problem = 'two templates with the same name'; Import = '@site/../examples/other/ad-joiner.psd1'; Expected = '*same file name*' }
    ) {
        $null = New-Item -Path "$script:Root/examples/other/ad-joiner.psd1" -ItemType File -Force
        Add-Content -Path "$script:Root/docs/about/intro.md" -Value "import File from '$Import';"

        { & $script:ScriptPath -Version '1.0' -RepoRootPath $script:Root 6>$null } | Should -Throw $Expected

        Test-Path -Path "$script:Root/website/versioned_docs" | Should -BeFalse
    }

    It 'rejects the version <Version>' -ForEach @(
        @{ Version = '1.0.0' }
        @{ Version = 'v1.0' }
        @{ Version = '1' }
    ) {
        { & $script:ScriptPath -Version $Version -RepoRootPath $script:Root } | Should -Throw '*Version*'
    }
}
