@{
    Name           = 'Live test - Entra ID leaver'
    LifecycleEvent = 'Leaver'
    Description    = 'Disables the test user, revokes sessions and prunes groups and Administrative Units.'

    Steps          = @(
        @{
            Name = 'Disable'
            Type = 'IdLE.Step.DisableIdentity'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
            }
        }

        @{
            Name = 'RevokeSessions'
            Type = 'IdLE.Step.RevokeIdentitySessions'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
            }
        }

        @{
            Name = 'PruneGroups'
            Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Kind            = 'Group'
                Keep            = @( @{ Id = '{{Request.Intent.GroupCId}}' } )
            }
        }

        @{
            Name = 'PruneAdministrativeUnits'
            Type = 'IdLE.Step.PruneEntitlements'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '{{Request.Intent.UserPrincipalName}}'
                Kind            = 'AdministrativeUnit'
                Keep            = @()
            }
        }
    )
}
