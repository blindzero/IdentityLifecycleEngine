@{
    Name           = 'Live test - Entra ID mover'
    LifecycleEvent = 'Mover'
    Description    = 'Changes and clears attributes, removes one group and changes the Administrative Unit.'

    Steps          = @(
        @{
            Name = 'Attributes'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Attributes      = @{
                    Department = 'Mover'
                    JobTitle   = $null
                }
            }
        }

        @{
            Name = 'RemoveGroupA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupAId}}' }
                State           = 'Absent'
            }
        }

        @{
            Name = 'RemoveAdministrativeUnitA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'AdministrativeUnit'; Id = '{{Request.Intent.AdministrativeUnitAId}}' }
                State           = 'Absent'
            }
        }

        @{
            Name = 'AddAdministrativeUnitB'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'AdministrativeUnit'; Id = '{{Request.Intent.AdministrativeUnitBId}}' }
                State           = 'Present'
            }
        }
    )
}
