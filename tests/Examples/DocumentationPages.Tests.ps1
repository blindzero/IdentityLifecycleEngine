Set-StrictMode -Version Latest

BeforeDiscovery {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent

    # Not tested: the provider template with its placeholders.
    $pages = @(Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'docs') -Filter '*.md' -File -Recurse |
            ForEach-Object { [System.IO.Path]::GetRelativePath($repoRoot, $_.FullName).Replace('\', '/') } |
            Where-Object { $_ -notlike '*/_*' })
    $pages += 'examples/README.md'

    $examples = foreach ($page in $pages) {
        $text = (Get-Content -Path (Join-Path -Path $repoRoot -ChildPath $page) -Raw) -replace "`r`n", "`n"
        foreach ($match in [regex]::Matches($text, '(?ms)^ *```powershell[^\n]*\n(.*?)^ *```')) {
            $code = $match.Groups[1].Value
            # A list of steps or of workflows starts with @{ and has a Type or a LifecycleEvent.
            $kind = if ($code -notmatch '^\s*(#[^\n]*\n\s*)*@\{') { 'Other' }
            elseif ($code -match '(?m)^\s*LifecycleEvent\s*=') { 'Workflow' }
            elseif ($code -match "(?m)^\s*Type\s*=\s*'IdLE\.Step\.") { 'Step' }
            else { 'Other' }

            @{
                Page = $page
                Line = ($text.Substring(0, $match.Index) -split "`n").Count
                Code = $code
                Kind = $kind
            }
        }
    }
    $planned = @($examples | Where-Object { $_.Kind -ne 'Other' })

    # Names in the text and in the examples. Not Contoso.IdLE.Step.*, which are examples of other owners.
    $stepNames = @(foreach ($page in $pages) {
            $text = (Get-Content -Path (Join-Path -Path $repoRoot -ChildPath $page) -Raw) -replace "`r`n", "`n"
            foreach ($match in [regex]::Matches($text, '(?<![\w.])IdLE\.Step(?:\.[A-Za-z]+)+')) {
                @{ Page = $page; Line = ($text.Substring(0, $match.Index) -split "`n").Count; Name = $match.Value }
            }
        })

    # Links in the section Next of the tutorials to other pages.
    $nextLinks = @(foreach ($page in $pages | Where-Object { $_ -like 'docs/use/*' }) {
            $text = (Get-Content -Path (Join-Path -Path $repoRoot -ChildPath $page) -Raw) -replace "`r`n", "`n"
            $next = [regex]::Match($text, '(?s)\n## Next\n(.*)\z').Groups[1].Value
            foreach ($match in [regex]::Matches($next, '\[([^\]]+)\]\((\.[^)#]+\.md)\)')) {
                @{ Page = $page; Text = $match.Groups[1].Value; Target = $match.Groups[2].Value }
            }
        })

    $providerPages = @(Get-ChildItem -Path (Join-Path -Path $repoRoot -ChildPath 'docs/reference/providers') -Filter 'provider-*.md' -File |
            ForEach-Object { @{ Name = $_.BaseName; Path = $_.FullName } })
}

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    $namespaces = Import-PowerShellDataFile -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath 'src/IdLE.Core/Data/ReservedNamespaces.psd1')

    # Supports everything that planning needs, so that every step type can be planned.
    $provider = [pscustomobject]@{ Capabilities = $namespaces.Capability.Defined }
    $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { $this.Capabilities }
    $provider | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value {
        param($IdentityKey, $AuthSession)
        [pscustomobject]@{ IdentityKey = $IdentityKey; Enabled = $true; Attributes = @{ DisplayName = 'Max Power' } }
    }
    $provider | Add-Member -MemberType ScriptMethod -Name ListEntitlements -Value {
        param($IdentityKey, $AuthSession)
        @([pscustomobject]@{ Kind = 'Group'; Id = 'Sales' })
    }
    $broker = New-IdleAuthSession -AuthSessionType 'HostProcess'

    $script:Providers = @{ AuthSessionBroker = $broker }
    foreach ($alias in 'Identity', 'AD', 'Entra', 'ExchangeOnline', 'DirectorySync') {
        $script:Providers[$alias] = $provider
    }

    # Request with a value for every key that the example uses, so only wrong paths fail.
    function New-ExampleRequest {
        param([string] $Code, [string] $LifecycleEvent)

        $data = @{ IdentityKeys = @{}; Intent = @{} }
        foreach ($match in [regex]::Matches($Code, 'Request\.(IdentityKeys|Intent)\.(\w+(?:\.\w+)*)')) {
            $node = $data[$match.Groups[1].Value]
            $keys = $match.Groups[2].Value -split '\.'
            foreach ($key in ($keys | Select-Object -SkipLast 1)) {
                if (-not $node.ContainsKey($key)) { $node[$key] = @{} }
                $node = $node[$key]
            }
            $node[$keys[-1]] = 'value'
        }

        New-IdleRequest -LifecycleEvent $LifecycleEvent -Actor 'test-user' -IdentityKeys $data.IdentityKeys -Intent $data.Intent
    }
}

Describe 'Examples in the documentation' {
    It 'finds examples to plan' -ForEach @(@{ Count = $planned.Count }) {
        $Count | Should -BeGreaterThan 10
    }

    It '<Page>:<Line> has valid syntax' -ForEach $examples {
        # Some examples show only keys or metadata entries. They are valid inside of a hashtable.
        foreach ($text in $Code, "@{`n$Code`n}") {
            $errors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref] $null, [ref] $errors)
            if ($errors.Count -eq 0) { break }
        }

        $errors | Should -BeNullOrEmpty
    }

    It '<Page>:<Line> can be planned' -ForEach $planned {
        $content = if ($Kind -eq 'Workflow') { $Code } else { "@{ Name = 'Example'; LifecycleEvent = 'Joiner'; Steps = @(`n$Code`n) }" }
        $path = New-IdleTestWorkflowFile -FileName 'example.psd1' -Content $content
        $lifecycleEvent = (Import-PowerShellDataFile -Path $path).LifecycleEvent

        $plan = New-IdlePlan -WorkflowPath $path -Request (New-ExampleRequest -Code $Code -LifecycleEvent $lifecycleEvent) -Providers $script:Providers

        $plan.Steps | Should -Not -BeNullOrEmpty
    }
}

Describe 'Generated pages' {
    # The generators escape text for MDX. In a code block, the website shows the escaped text as it is.
    It '<Page> has no escaped text in code, and no code outside of a code block' -ForEach @(
        $pages | Where-Object { $_ -match '^docs/reference/(cmdlets|steps)(/|\.md$)' } | ForEach-Object { @{ Page = $_ } }
    ) {
        $text = (Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $Page) -Raw) -replace "`r`n", "`n"
        $body = [regex]::Replace($text, '(?s)\A---\n.*?\n---\n', '')
        $code = @([regex]::Matches($body, '(?ms)^```.*?^```') | ForEach-Object { $_.Value }) -join "`n"
        $prose = [regex]::Replace($body, '(?ms)^```.*?^```$', '')

        $code | Should -Not -Match '&(lt|gt);|\\[{}`]'
        $prose | Should -Not -Match '\\`|(?m)^\s*(@\\?\{|\\?\}|# \$)'
        $body | Should -Not -Match '(?m)^```$\n(?!\n|\z)'
    }
}

Describe 'Step types in the documentation' {
    BeforeAll {
        $script:StepTypes = InModuleScope 'IdLE.Core' { @((Resolve-IdleStepMetadataCatalog -Providers $null).Keys) }

        # Step types and events of steps have the same prefix. The first column of a table in events.md has the event types.
        $events = Get-Content -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath 'docs/extend/events.md') -Raw
        $script:EventTypes = @([regex]::Matches($events, '(?m)^\| `(IdLE\.[A-Za-z.]+)` \|') | ForEach-Object { $_.Groups[1].Value })
    }

    It 'finds step types, event types and names' -ForEach @(@{ Count = $stepNames.Count }) {
        $Count | Should -BeGreaterThan 50
        $script:StepTypes | Should -Contain 'IdLE.Step.CreateIdentity'
        $script:StepTypes | Should -Contain 'IdLE.Step.Mailbox.GetInfo'
        $script:EventTypes | Should -Contain 'IdLE.Step.Started'
    }

    It '<Page> names only step types and event types that exist' -ForEach @($stepNames | Group-Object -Property { $_.Page } | ForEach-Object {
            @{ Page = $_.Name; Names = $_.Group }
        }) {
        $unknown = @($Names | Where-Object { $_.Name -cnotin $script:StepTypes -and $_.Name -cnotin $script:EventTypes } |
                ForEach-Object { "line $($_.Line): $($_.Name)" })

        $unknown | Should -BeNullOrEmpty
    }
}

Describe 'Links to the next page' {
    It 'finds links' -ForEach @(@{ Count = $nextLinks.Count }) {
        $Count | Should -BeGreaterThan 5
    }

    It '<Page> uses the name in the navigation for <Target>' -ForEach $nextLinks {
        $folder = Split-Path -Path (Join-Path -Path (Get-RepoRootPath) -ChildPath $Page) -Parent
        $label = Get-Content -Path (Join-Path -Path $folder -ChildPath $Target) | Where-Object { $_ -match '^sidebar_label: ' } | Select-Object -First 1

        $Text | Should -BeExactly ($label -replace '^sidebar_label: ', '').Trim('"')
    }
}

Describe 'Provider pages' {
    BeforeAll {
        # The prerequisites of the providers, for example the module ActiveDirectory, are not installed here.
        $script:ProviderByPage = @{
            'provider-ad'                         = New-IdleADIdentityProvider -AllowDelete -WarningAction SilentlyContinue
            'provider-directorysync-entraconnect' = New-IdleEntraConnectDirectorySyncProvider
            'provider-entraID'                    = New-IdleEntraIDIdentityProvider -AllowDelete
            'provider-exchangeonline'             = New-IdleExchangeOnlineProvider -WarningAction SilentlyContinue
            'provider-mock'                       = New-IdleMockIdentityProvider
        }
        $script:RequiredCapabilities = InModuleScope 'IdLE.Core' {
            $catalog = Resolve-IdleStepMetadataCatalog -Providers $null
            $result = @{}
            foreach ($type in $catalog.Keys) { $result[$type] = @($catalog[$type].RequiredCapabilities) }
            $result
        }
    }

    It '<Name> has the sections of the template and all step types' -ForEach $providerPages {
        $text = (Get-Content -Path $Path -Raw) -replace "`r`n", "`n"
        $sections = @([regex]::Matches($text, '(?m)^## (.+)$') | ForEach-Object { $_.Groups[1].Value })
        $optional = 'Attributes', 'Errors'
        @($sections | Where-Object { $_ -notin $optional }) |
            Should -Be @('Summary', 'Requirements', 'Authentication', 'Step types', 'Data for context resolvers', 'Options', 'Example')

        $capabilities = @($script:ProviderByPage[$Name].GetCapabilities())
        $expected = @($script:RequiredCapabilities.Keys | Where-Object {
                $required = @($script:RequiredCapabilities[$_])
                $required.Count -gt 0 -and @($required | Where-Object { $_ -notin $capabilities }).Count -eq 0
            } | Sort-Object)

        $table = [regex]::Match($text, '(?s)\n## Step types\n(.*?)\n## ').Groups[1].Value
        $documented = @([regex]::Matches($table, '(?m)^\| .*$') | ForEach-Object {
                [regex]::Matches(($_.Value -split '\|')[1], '`(IdLE\.Step\.[A-Za-z.]+)`') | ForEach-Object { $_.Groups[1].Value }
            } | Sort-Object -Unique)

        $documented | Should -Be $expected
    }
}
