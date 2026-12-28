Describe 'CI gate test' {
    It 'fails on purpose' {
        $true | Should -BeFalse
    }
}
