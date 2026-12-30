# Requires -Version 7.0
Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')

    $script:RepoRoot = Get-RepoRootPath
    $script:GeneratorPath = Join-Path $script:RepoRoot 'tools/Generate-IdleStepReference.ps1'

    if (-not (Test-Path -LiteralPath $script:GeneratorPath)) {
        throw "Step reference generator not found: $script:GeneratorPath"
    }

    $script:OutputPath = Join-Path $TestDrive 'steps.md'
    $script:DetailDirectory = Join-Path $TestDrive 'steps'

    # The generator removes and re-imports all IdLE modules, so run it in a separate process to keep the
    # module state of this test session intact.
    $output = & pwsh -NoProfile -NonInteractive -File $script:GeneratorPath -OutputPath $script:OutputPath -DetailOutputDirectory $script:DetailDirectory 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Step reference generator failed (exit code $LASTEXITCODE): $($output -join [Environment]::NewLine)"
    }

    # Map step type -> generated page content.
    $script:PagesByStepType = @{}
    foreach ($file in Get-ChildItem -Path $script:DetailDirectory -Filter '*.md' -File) {
        $text = Get-Content -LiteralPath $file.FullName -Raw
        $stepType = [regex]::Match($text, '(?m)^title: (.+?)\s*$').Groups[1].Value
        $script:PagesByStepType[$stepType] = $text
    }
}

Describe 'Generate-IdleStepReference.ps1' {

    Context 'Structure' {
        It 'has the sections of a reference page: Summary first, Example last' {
            foreach ($stepType in $script:PagesByStepType.Keys) {
                $sections = @([regex]::Matches($script:PagesByStepType[$stepType], '(?m)^## (.+?)\s*$') | ForEach-Object { $_.Groups[1].Value })

                $sections[0..1] | Should -Be @('Summary', 'Keys in With') -Because $stepType
                $sections[-1] | Should -Be 'Example' -Because $stepType
                @($sections | Where-Object { $_ -notin 'Summary', 'Keys in With', 'Values for later steps', 'Data in the result', 'Example' }) | Should -BeNullOrEmpty -Because $stepType
            }
        }

        It 'describes nested keys, defaults and allowed values' {
            $page = $script:PagesByStepType['IdLE.Step.Mailbox.EnsureOutOfOffice']
            $page | Should -Match '\| `Config\.Mode` \| String \| Yes \|  \| `Enabled`, `Disabled`, or `Scheduled`'
            $page | Should -Match '\| `Config\.ExternalAudience` \| .* One of: `None`, `Known`, `All` \|'

            $script:PagesByStepType['IdLE.Step.TriggerDirectorySync'] | Should -Match '\| `Wait` \| Bool \| No \| `\$false` \|'
        }
    }

    Context 'Providers and data' {
        It 'names the providers that support <StepType>' -ForEach @(
            @{ StepType = 'IdLE.Step.MoveIdentity'; Providers = @('Active Directory') }
            @{ StepType = 'IdLE.Step.DeleteIdentity'; Providers = @('Active Directory', 'Entra ID') }
            @{ StepType = 'IdLE.Step.DisableIdentity'; Providers = @('Active Directory', 'Entra ID', 'Mock') }
            @{ StepType = 'IdLE.Step.Mailbox.GetInfo'; Providers = @('Exchange Online') }
        ) {
            $row = [regex]::Match($script:PagesByStepType[$StepType], '(?m)^\| Supported by \| (.+) \|').Groups[1].Value
            @([regex]::Matches($row, '\[([^\]]+)\]') | ForEach-Object { $_.Groups[1].Value }) | Should -Be $Providers
        }

        It 'names no provider for a step type that needs none' {
            $script:PagesByStepType['IdLE.Step.EmitEvent'] | Should -Not -Match 'Supported by'
        }

        It 'shows how to read Data with the name of the step in the example' {
            $page = $script:PagesByStepType['IdLE.Step.CreateIdentity']
            $page | Should -Match ([regex]::Escape("(`$result.Steps | Where-Object Name -eq 'Create account').Data"))
            $page | Should -Match "(?m)^  Name = 'Create account'"
        }
    }

    Context 'Incomplete help' {
        BeforeAll {
            # A copy of the repository, so that the help of a step can be changed.
            $script:CopyRoot = Join-Path $TestDrive 'copy'
            $null = New-Item -ItemType Directory -Path "$script:CopyRoot/tools", "$script:CopyRoot/docs/reference" -Force
            Copy-Item -Path (Join-Path $script:RepoRoot 'src') -Destination $script:CopyRoot -Recurse
            Copy-Item -Path $script:GeneratorPath -Destination "$script:CopyRoot/tools"
            $script:StepFile = "$script:CopyRoot/src/IdLE.Steps.Common/Public/Invoke-IdleStepMoveIdentity.ps1"
            $script:StepText = Get-Content -Path $script:StepFile -Raw
        }

        It 'fails for <Case>' -ForEach @(
            @{ Case = 'a key without description'; Pattern = '(?m)^\s*- TargetContainer:.*$'; Replacement = ''; Message = "no description for 'TargetContainer'" }
            @{ Case = 'a key that does not exist'; Pattern = '- TargetContainer:'; Replacement = "- Typo: x`n    - TargetContainer:"; Message = 'keys that With does not have: Typo' }
            @{ Case = 'an example with an empty line'; Pattern = "(?m)^(\s*)Type = 'IdLE.Step.MoveIdentity'"; Replacement = "`n`$0"; Message = 'has an empty line' }
        ) {
            $changed = [regex]::Replace($script:StepText, $Pattern, $Replacement)
            $changed | Should -Not -Be $script:StepText
            Set-Content -Path $script:StepFile -Value $changed -NoNewline

            $output = & pwsh -NoProfile -NonInteractive -File "$script:CopyRoot/tools/Generate-IdleStepReference.ps1" 2>&1

            $LASTEXITCODE | Should -Not -Be 0
            # PowerShell wraps the message at the width of the console and starts each line with a pipe character.
            ($output -join ' ') -replace '\x1b\[[0-9;]*m', '' -replace '[\s|]+', ' ' | Should -Match ([regex]::Escape($Message))
        }
    }

    Context 'Required capabilities' {

        BeforeDiscovery {
            $repoRoot = (Resolve-Path -Path (Join-Path $PSScriptRoot '../..')).Path
            $catalogFiles = Get-ChildItem -Path (Join-Path $repoRoot 'src') -Directory -Filter 'IdLE.Steps.*' |
                ForEach-Object { Join-Path $_.FullName 'StepMetadataCatalog.psd1' } |
                Where-Object { Test-Path -LiteralPath $_ }

            $script:StepCases = foreach ($catalogFile in $catalogFiles) {
                $catalog = Import-PowerShellDataFile -Path $catalogFile
                foreach ($stepType in $catalog.Keys) {
                    $metadata = $catalog[$stepType]
                    if ($metadata.Contains('RequiredCapabilities') -and @($metadata['RequiredCapabilities']).Count -gt 0) {
                        @{ StepType = $stepType; Capabilities = @($metadata['RequiredCapabilities']) }
                    }
                }
            }
        }

        It 'catalogs declare at least one step with required capabilities' -ForEach @(@{ CaseCount = @($script:StepCases).Count }) {
            # Guards against the test silently passing because no cases were discovered.
            $CaseCount | Should -BeGreaterThan 0
        }

        It 'renders the required capabilities of <StepType>' -ForEach $script:StepCases {
            $script:PagesByStepType.ContainsKey($StepType) | Should -BeTrue -Because "a page for '$StepType' must be generated"

            $expected = ($Capabilities | ForEach-Object { "``$_``" }) -join ', '
            $script:PagesByStepType[$StepType] | Should -Match ([regex]::Escape("| Required [capabilities](../capabilities.md) | $expected |"))
        }
    }

    Context 'State outputs' {

        BeforeDiscovery {
            $repoRoot = (Resolve-Path -Path (Join-Path $PSScriptRoot '../..')).Path
            $catalogFiles = Get-ChildItem -Path (Join-Path $repoRoot 'src') -Directory -Filter 'IdLE.Steps.*' |
                ForEach-Object { Join-Path $_.FullName 'StepMetadataCatalog.psd1' } |
                Where-Object { Test-Path -LiteralPath $_ }

            $script:StateCases = foreach ($catalogFile in $catalogFiles) {
                $catalog = Import-PowerShellDataFile -Path $catalogFile
                foreach ($stepType in $catalog.Keys) {
                    $metadata = $catalog[$stepType]
                    @{
                        StepType  = $stepType
                        StateKeys = @(if ($metadata.Contains('StateSchema')) { $metadata['StateSchema']['Keys'].Keys })
                    }
                }
            }
        }

        It 'catalogs declare at least one step with a StateSchema' -ForEach @(@{ CaseCount = @($script:StateCases | Where-Object { $_.StateKeys.Count -gt 0 }).Count }) {
            $CaseCount | Should -BeGreaterThan 0
        }

        It 'renders the State outputs of <StepType> only if it declares a StateSchema' -ForEach $script:StateCases {
            $page = $script:PagesByStepType[$StepType]
            if ($StateKeys.Count -eq 0) {
                $page | Should -Not -Match '## Values for later steps'
                return
            }

            $page | Should -Match '## Values for later steps'
            foreach ($key in $StateKeys) {
                $page | Should -Match ([regex]::Escape("| ``$key`` |"))
            }
        }
    }
}
