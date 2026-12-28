@{
    Name           = 'Live test - AD joiner'
    LifecycleEvent = 'Joiner'
    Description    = 'Creates a test user, sets attributes and adds two groups.'

    Steps          = @(
        @{
            Name = 'Create'
            Type = 'IdLE.Step.CreateIdentity'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Attributes      = @{
                    SamAccountName    = '{{Request.Intent.SamAccountName}}'
                    UserPrincipalName = '{{Request.Intent.UserPrincipalName}}'
                    Path              = '{{Request.Intent.OuPath}}'
                    GivenName         = 'Live'
                    Surname           = 'Test'
                    DisplayName       = 'IdLE Live Test'
                }
            }
        }

        @{
            Name = 'Attributes'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Attributes      = @{
                    Department  = 'Joiner'
                    Title       = 'Live Test'
                    Country     = 'DE'
                    Description = 'IdLE live test account'
                }
            }
        }

        @{
            Name = 'AddGroupA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupADn}}' }
                State           = 'Present'
            }
        }

        @{
            Name = 'AddGroupB'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupBDn}}' }
                State           = 'Present'
            }
        }
    )
}
