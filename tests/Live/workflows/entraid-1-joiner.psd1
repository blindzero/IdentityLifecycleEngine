@{
    Name           = 'Live test - Entra ID joiner'
    LifecycleEvent = 'Joiner'
    Description    = 'Creates a test user, sets attributes and adds two groups and one Administrative Unit.'

    Steps          = @(
        @{
            Name = 'Create'
            Type = 'IdLE.Step.CreateIdentity'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Attributes      = @{
                    UserPrincipalName = '{{Request.Intent.UserPrincipalName}}'
                    DisplayName       = 'IdLE Live Test'
                    GivenName         = 'Live'
                    Surname           = 'Test'
                }
            }
        }

        @{
            Name = 'Attributes'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Attributes      = @{
                    Department = 'Joiner'
                    JobTitle   = 'Live Test'
                }
            }
        }

        @{
            Name = 'AddGroupA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupAId}}' }
                State           = 'Present'
            }
        }

        @{
            Name = 'AddGroupB'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupBId}}' }
                State           = 'Present'
            }
        }

        @{
            Name = 'AddAdministrativeUnitA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Entitlement     = @{ Kind = 'AdministrativeUnit'; Id = '{{Request.Intent.AdministrativeUnitAId}}' }
                State           = 'Present'
            }
        }
    )
}
