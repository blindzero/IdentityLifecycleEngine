Set-StrictMode -Version Latest

BeforeDiscovery {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'IdLE.Core - Get-IdleProviderCapabilities (provider capability discovery)' {

    InModuleScope 'IdLE.Core' {

        BeforeAll {
            # Guard: ensure the helper is available inside the module scope.
            Get-Command Get-IdleProviderCapabilities -ErrorAction Stop | Out-Null
        }

        Context 'Explicit advertisement' {
            It 'returns explicitly advertised capabilities (sorted and unique)' {
                $provider = [pscustomobject]@{
                    Name = 'TestProvider'
                }

                $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                    return @(
                        'IdLE.Identity.Disable'
                        'IdLE.Identity.Read'
                        'IdLE.Identity.Read'            # duplicate on purpose
                        'IdLE.Identity.Attribute.Ensure'
                    )
                } -Force

                $caps = Get-IdleProviderCapabilities -Provider $provider

                $caps | Should -Be @(
                    'IdLE.Identity.Attribute.Ensure'
                    'IdLE.Identity.Disable'
                    'IdLE.Identity.Read'
                )
            }

            It 'throws when provider advertises invalid capability identifiers' {
                $provider = [pscustomobject]@{
                    Name = 'BadProvider'
                }

                $provider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value {
                    return @(
                        'Identity Read'            # whitespace => invalid
                    )
                } -Force

                { Get-IdleProviderCapabilities -Provider $provider } | Should -Throw
            }
        }

        Context 'No advertisement' {
            It 'returns an empty list and does not infer capabilities from provider methods' {
                $provider = [pscustomobject]@{
                    Name = 'SilentProvider'
                }

                $provider | Add-Member -MemberType ScriptMethod -Name GetIdentity -Value { param([string] $IdentityKey) } -Force

                $caps = Get-IdleProviderCapabilities -Provider $provider
                @($caps).Count | Should -Be 0
            }
        }
    }
}
