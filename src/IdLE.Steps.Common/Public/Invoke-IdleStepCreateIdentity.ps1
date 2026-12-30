function Invoke-IdleStepCreateIdentity {
    <#
    .SYNOPSIS
    Creates an account.

    .DESCRIPTION
    If the account already exists, the step changes nothing, also not its attributes. To set attributes of an existing account,
    use `IdLE.Step.EnsureAttributes`.

    If the attributes contain no password, the provider can generate one. The result then contains it.

    .PARAMETER With
    Keys of With in the workflow:
    - IdentityKey: Account, for example a UPN. The supported forms depend on the provider.
    - Attributes: Attribute names and values. The provider defines the names.

    .PARAMETER Provider
    Provider handle created by the engine (see docs/extend/steps.md).

    .EXAMPLE
    @{
      Name = 'Create account'
      Type = 'IdLE.Step.CreateIdentity'
      With = @{
        IdentityKey = '{{Request.IdentityKeys.UserPrincipalName}}'
        Attributes  = @{
          SamAccountName = '{{Request.Intent.SamAccountName}}'
          GivenName      = '{{Request.Intent.GivenName}}'
          Surname        = '{{Request.Intent.Surname}}'
        }
      }
    }

    .OUTPUTS
    System.Collections.Hashtable (Changed, Data)
    - Data.PasswordGenerated: `$true` if the provider generated a password. Without a generated password, there is no `Data`.
    - Data.GeneratedAccountPasswordProtected: The generated password from `ConvertFrom-SecureString`. IdLE does not redact it, so do not write the result to a log.
    - Data.GeneratedAccountPasswordPlainText: The generated password as text, only with the attribute `AllowPlainTextPasswordOutput = $true`.
    - Data.PasswordGenerationPolicyUsed: Password policy that the provider used. Not all providers return it.
    - Data.PasswordGenerationMethod: How the password was generated. Not all providers return it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [hashtable] $With,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [object] $Provider
    )

    # Provider contract: CreateIdentity(IdentityKey, Attributes) returns an object with the property Changed.
    $result = $Provider.Invoke('CreateIdentity', @($With.IdentityKey, $With.Attributes))

    $changed = $null -ne $result -and ($result.PSObject.Properties.Name -contains 'Changed') -and [bool]$result.Changed
    $output = @{ Changed = $changed }

    # Nobody else knows a generated password. Only these fields are passed on, not the complete provider result.
    $passwordFields = @(
        'PasswordGenerated'
        'GeneratedAccountPasswordProtected'
        'GeneratedAccountPasswordPlainText'
        'PasswordGenerationPolicyUsed'
        'PasswordGenerationMethod'
    )
    $data = @{}
    foreach ($field in $passwordFields) {
        if ($null -ne $result -and $result.PSObject.Properties.Name -contains $field) {
            $data[$field] = $result.$field
        }
    }
    if ($data.Count -gt 0) { $output.Data = $data }

    return $output
}
