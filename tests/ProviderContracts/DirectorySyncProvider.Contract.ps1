Set-StrictMode -Version Latest

function Invoke-IdleDirectorySyncProviderContractTests {
    # The caller replaces the connection to the server.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [scriptblock] $ProviderFactory
    )

    Context 'Directory sync provider contract' -ForEach @(@{ ProviderFactory = $ProviderFactory }) {
        BeforeEach {
            $script:ContractProvider = & $ProviderFactory
            $script:ContractCredential = [pscredential]::new('contoso\syncadmin', [securestring]::new())
        }

        It 'StartSyncCycle(PolicyType, ComputerName, AuthSession) returns Started and Message' {
            $result = $script:ContractProvider.StartSyncCycle('Delta', 'sync01.contoso.com', $script:ContractCredential)

            $result.Started | Should -BeTrue
            $result.PSObject.Properties.Name | Should -Contain 'Message'
        }

        It 'GetSyncCycleState(ComputerName, AuthSession) returns InProgress, State and Details' {
            $result = $script:ContractProvider.GetSyncCycleState('sync01.contoso.com', $script:ContractCredential)

            $result.InProgress | Should -BeOfType [bool]
            $result.State | Should -BeIn 'InProgress', 'Idle'
            $result.PSObject.Properties.Name | Should -Contain 'Details'
        }
    }
}
