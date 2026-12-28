Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'ConvertTo-IdleCanonicalData' {
    It 'sorts the keys of nested dictionaries and objects by ordinal value' {
        InModuleScope 'IdLE.Core' {
            $value = [ordered]@{
                b = [pscustomobject]@{ z = 1; Y = 2 }
                a = @(@{ d = 1; C = 2 })
            }

            $json = ConvertTo-IdleCanonicalData -Value $value | ConvertTo-Json -Depth 5 -Compress

            $json | Should -BeExactly '{"a":[{"C":2,"d":1}],"b":{"Y":2,"z":1}}'
        }
    }

    It 'keeps the array <Json>' -ForEach @(
        @{ Json = '[]' }
        @{ Json = '["a"]' }
        @{ Json = '[["b"]]' }
        @{ Json = '[null,1]' }
    ) {
        InModuleScope 'IdLE.Core' -Parameters @{ Json = $Json } {
            $value = @{ list = (ConvertFrom-Json -InputObject $Json -NoEnumerate) }

            $redacted = Copy-IdleRedactedObject -Value $value
            $result = ConvertTo-IdleCanonicalData -Value $redacted

            ConvertTo-Json -InputObject $result -Depth 5 -Compress | Should -BeExactly "{`"list`":$Json}"
        }
    }

    It 'handles a key named Keys' {
        InModuleScope 'IdLE.Core' {
            ConvertTo-IdleCanonicalData -Value @{ Keys = 1; A = 2 } | ConvertTo-Json -Compress | Should -BeExactly '{"A":2,"Keys":1}'
        }
    }

    It 'returns $null and scalars unchanged' {
        InModuleScope 'IdLE.Core' {
            ConvertTo-IdleCanonicalData -Value $null | Should -BeNullOrEmpty
            ConvertTo-IdleCanonicalData -Value 'x' | Should -Be 'x'
            ConvertTo-IdleCanonicalData -Value 5 | Should -Be 5
        }
    }
}
