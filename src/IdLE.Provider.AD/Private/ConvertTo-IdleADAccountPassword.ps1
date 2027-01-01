function ConvertTo-IdleADAccountPassword {
    <#
    .SYNOPSIS
    Returns the password from the attributes of a workflow, or nothing if they do not contain one.

    .PARAMETER Attributes
    Attributes from the workflow.

    .OUTPUTS
    System.Security.SecureString
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'AccountPasswordAsPlainText is documented as plain text. IdLE redacts it in events and exports.')]
    [CmdletBinding()]
    [OutputType([securestring])]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Attributes
    )

    $hasPassword = $Attributes.ContainsKey('AccountPassword')
    $hasPlainText = $Attributes.ContainsKey('AccountPasswordAsPlainText')
    if ($hasPassword -and $hasPlainText) {
        throw "Ambiguous password configuration: both 'AccountPassword' and 'AccountPasswordAsPlainText' are provided. Use only one."
    }

    if ($hasPlainText) {
        $plainText = $Attributes['AccountPasswordAsPlainText']
        if ($plainText -isnot [string] -or [string]::IsNullOrWhiteSpace($plainText)) {
            throw 'AccountPasswordAsPlainText: Expected a text that is not empty.'
        }
        return ConvertTo-SecureString -String $plainText -AsPlainText -Force
    }

    if ($hasPassword) {
        $password = $Attributes['AccountPassword']
        if ($password -is [securestring]) {
            return $password
        }
        if ($password -isnot [string]) {
            throw 'AccountPassword: Expected a SecureString or ProtectedString (text from ConvertFrom-SecureString).'
        }
        try {
            return ConvertTo-SecureString -String $password -ErrorAction Stop
        }
        catch {
            # Without the original message: it can contain a part of the text, which can be a password by mistake.
            throw 'AccountPassword: Expected a ProtectedString (text from ConvertFrom-SecureString without -Key), created by the same Windows user on the same computer.'
        }
    }
}
