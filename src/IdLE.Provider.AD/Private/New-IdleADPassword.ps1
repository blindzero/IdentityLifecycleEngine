function New-IdleADPassword {
    <#
    .SYNOPSIS
    Generates a policy-compliant Active Directory password.

    .DESCRIPTION
    Uses the password policy of the domain. The fallback parameters apply if the policy cannot be read. FallbackMinLength
    is also a minimum if the domain allows shorter passwords.

    .PARAMETER Credential
    Credential for reading the policy. Without it, the command uses the account of the host process.

    .PARAMETER FallbackMinLength
    Minimum length.

    .PARAMETER FallbackRequireUpper
    The password must contain an uppercase letter.

    .PARAMETER FallbackRequireLower
    The password must contain a lowercase letter.

    .PARAMETER FallbackRequireDigit
    The password must contain a digit.

    .PARAMETER FallbackRequireSpecial
    The password must contain a special character.

    .PARAMETER FallbackSpecialCharSet
    Special characters for passwords. An empty text means the default.

    .OUTPUTS
    PSCustomObject with PlainText, SecureString, ProtectedString (text from ConvertFrom-SecureString) and UsedPolicy
    (DomainPolicy or Fallback).
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'This function generates passwords and must convert the generated plaintext to SecureString')]
    param(
        [Parameter()]
        [AllowNull()]
        [PSCredential] $Credential,

        [Parameter()]
        [int] $FallbackMinLength = 24,

        [Parameter()]
        [bool] $FallbackRequireUpper = $true,

        [Parameter()]
        [bool] $FallbackRequireLower = $true,

        [Parameter()]
        [bool] $FallbackRequireDigit = $true,

        [Parameter()]
        [bool] $FallbackRequireSpecial = $true,

        [Parameter()]
        [string] $FallbackSpecialCharSet = '!@#$%&*+-_=?'
    )

    $usedPolicy = 'Fallback'
    $minLength = $FallbackMinLength
    $requireUpper = $FallbackRequireUpper
    $requireLower = $FallbackRequireLower
    $requireDigit = $FallbackRequireDigit
    $requireSpecial = $FallbackRequireSpecial

    try {
        $parameters = @{ ErrorAction = 'Stop' }
        if ($null -ne $Credential) { $parameters['Credential'] = $Credential }
        $domainPolicy = Get-ADDefaultDomainPasswordPolicy @parameters

        if ($null -ne $domainPolicy) {
            $usedPolicy = 'DomainPolicy'
            $minLength = [Math]::Max($domainPolicy.MinPasswordLength, $minLength)
            if ($domainPolicy.ComplexityEnabled) {
                $requireUpper = $requireLower = $requireDigit = $requireSpecial = $true
            }
        }
    }
    catch {
        Write-Verbose "The password policy of the domain cannot be read, using the fallback options: $_"
    }

    $upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
    $lower = 'abcdefghijklmnopqrstuvwxyz'
    $digit = '0123456789'
    $special = if ([string]::IsNullOrEmpty($FallbackSpecialCharSet)) { '!@#$%&*+-_=?' } else { $FallbackSpecialCharSet }

    # At least one character of each required set, then characters of all required sets.
    $required = @(
        if ($requireUpper) { $upper }
        if ($requireLower) { $lower }
        if ($requireDigit) { $digit }
        if ($requireSpecial) { $special }
    )
    $characters = @(foreach ($set in $required) { $set[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($set.Length)] })
    $pool = if ($required.Count -gt 0) { -join $required } else { $upper + $lower + $digit + $special }
    while ($characters.Count -lt [Math]::Max($minLength, 8)) {
        $characters += $pool[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($pool.Length)]
    }

    # The required characters must not always be at the start (Fisher-Yates shuffle).
    for ($i = $characters.Count - 1; $i -gt 0; $i--) {
        $j = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32($i + 1)
        $characters[$i], $characters[$j] = $characters[$j], $characters[$i]
    }

    $plainText = -join $characters
    $secureString = ConvertTo-SecureString -String $plainText -AsPlainText -Force
    return [pscustomobject]@{
        PlainText       = $plainText
        SecureString    = $secureString
        ProtectedString = ConvertFrom-SecureString -SecureString $secureString
        UsedPolicy      = $usedPolicy
    }
}
