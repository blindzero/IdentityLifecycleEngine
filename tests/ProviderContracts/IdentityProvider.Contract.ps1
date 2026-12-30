Set-StrictMode -Version Latest

function Invoke-IdleIdentityProviderContractTests {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [scriptblock] $NewProvider,

        [Parameter()]
        [string] $ProviderLabel = 'Identity provider',

        # Creates a key of an identity that does not exist yet, in a form that the provider supports.
        [Parameter()]
        [scriptblock] $NewIdentityKey = { "contract-$([guid]::NewGuid().ToString('N'))" },

        # Auth session for providers whose methods have the parameter AuthSession.
        [Parameter()]
        [object] $AuthSession = [pscustomobject]@{ PSTypeName = 'IdLE.HostProcessAuthSession' }
    )

    $cases = @(
        @{
            ProviderFactory = $NewProvider
            NewIdentityKey  = $NewIdentityKey
            AuthSession     = $AuthSession
        }
    )

    Context "$ProviderLabel contract" -ForEach $cases {
        BeforeAll {
            $providerFactory = $_.ProviderFactory

            if ($null -eq $providerFactory) {
                throw 'NewProvider scriptblock is required for identity provider contract tests.'
            }

            $script:Provider = & $providerFactory
            if ($null -eq $script:Provider) {
                throw 'NewProvider returned $null. A provider instance is required for contract tests.'
            }

            $script:NewIdentityKey = $_.NewIdentityKey

            # Call the methods as the engine does.
            $context = [pscustomobject]@{ Providers = @{ Identity = $script:Provider }; AuthSession = $_.AuthSession }
            $context | Add-Member -MemberType ScriptMethod -Name AcquireAuthSession -Value { param($Name, $Options) $this.AuthSession }
            $script:Handle = & (Get-Module -Name 'IdLE.Core' -All | Select-Object -First 1) { param($Context) New-IdleProviderHandle -Context $Context -Alias 'Identity' } $context
        }

        It 'Exposes required methods' {
            $script:Provider.PSObject.Methods.Name | Should -Contain 'GetIdentity'
            $script:Provider.PSObject.Methods.Name | Should -Contain 'EnsureAttribute'
            $script:Provider.PSObject.Methods.Name | Should -Contain 'DisableIdentity'
        }

        It 'GetIdentity returns an identity object with required keys/properties' {
            $id = & $script:NewIdentityKey
            $identity = $script:Handle.Invoke('GetIdentity', @($id))

            $identity | Should -Not -BeNullOrEmpty

            if ($identity -is [hashtable]) {
                $identity.Keys | Should -Contain 'IdentityKey'
                $identity.Keys | Should -Contain 'Enabled'
                $identity.Keys | Should -Contain 'Attributes'

                $identity.IdentityKey | Should -Be $id
                $identity.Enabled | Should -BeOfType [bool]
                $identity.Attributes | Should -BeOfType [hashtable]
            }
            else {
                $identity.PSObject.Properties.Name | Should -Contain 'IdentityKey'
                $identity.PSObject.Properties.Name | Should -Contain 'Enabled'
                $identity.PSObject.Properties.Name | Should -Contain 'Attributes'

                $identity.IdentityKey | Should -Be $id
                $identity.Enabled | Should -BeOfType [bool]
                $identity.Attributes | Should -BeOfType [hashtable]
            }
        }

        It 'EnsureAttribute returns a stable result shape' {
            $id = & $script:NewIdentityKey

            # Use 'Description' - a common attribute supported by most identity providers
            $result = $script:Handle.Invoke('EnsureAttribute', @($id, 'Description', 'contractValue'))

            $result | Should -Not -BeNullOrEmpty
            $result.PSObject.Properties.Name | Should -Contain 'Changed'
            $result.PSObject.Properties.Name | Should -Contain 'IdentityKey'

            $result.IdentityKey | Should -Be $id
            $result.Changed | Should -BeOfType [bool]
        }

        It 'DisableIdentity is idempotent and returns a Changed flag' {
            $id = & $script:NewIdentityKey

            $r1 = $script:Handle.Invoke('DisableIdentity', @($id))
            $r2 = $script:Handle.Invoke('DisableIdentity', @($id))

            $r1.PSObject.Properties.Name | Should -Contain 'Changed'
            $r1.Changed | Should -BeTrue

            $r2.PSObject.Properties.Name | Should -Contain 'Changed'
            $r2.Changed | Should -BeFalse
        }
    }
}
