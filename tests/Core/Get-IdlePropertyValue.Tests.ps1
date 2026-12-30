Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    . (Join-Path $PSScriptRoot '../../src/IdLE.Core/Private/Get-IdlePropertyValue.ps1')
}

Describe 'Get-IdlePropertyValue' {

    Context 'Basic property access' {
        It 'returns property value from PSCustomObject' {
            $obj = [pscustomobject]@{ Name = 'John'; Age = 30 }
            $result = Get-IdlePropertyValue -Object $obj -Name 'Name'
            $result | Should -Be 'John'
        }

        It 'returns property value from hashtable' {
            $obj = @{ Name = 'Jane'; Age = 25 }
            $result = Get-IdlePropertyValue -Object $obj -Name 'Name'
            $result | Should -Be 'Jane'
        }

        It 'returns null for non-existent property' {
            $obj = [pscustomobject]@{ Name = 'John' }
            $result = Get-IdlePropertyValue -Object $obj -Name 'Missing'
            $result | Should -BeNullOrEmpty
        }

        It 'returns null for non-existent key in hashtable' {
            $obj = @{ Name = 'John' }
            $result = Get-IdlePropertyValue -Object $obj -Name 'Missing'
            $result | Should -BeNullOrEmpty
        }

        It 'returns null when Object is null' {
            $result = Get-IdlePropertyValue -Object $null -Name 'Name'
            $result | Should -BeNullOrEmpty
        }
    }

    Context 'Edge cases' {
        It 'does not enumerate strings as character arrays' {
            $obj = [pscustomobject]@{ Name = 'Hello' }
            $result = Get-IdlePropertyValue -Object $obj -Name 'Name'

            $result | Should -Be 'Hello'
            $result | Should -BeOfType [string]
        }

        It 'does not read the property from the entries of a list' {
            Get-IdlePropertyValue -Object @([pscustomobject]@{ Id = 'g1' }) -Name 'Id' | Should -BeNullOrEmpty
        }
    }
}
