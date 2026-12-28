@{
    Name           = 'Live test - AD leaver'
    LifecycleEvent = 'Leaver'
    Description    = 'Disables the test user, prunes all groups except group C and moves the user.'

    Steps          = @(
        @{
            Name = 'Disable'
            Type = 'IdLE.Step.DisableIdentity'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
            }
        }

        @{
            Name = 'PruneGroups'
            Type = 'IdLE.Step.PruneEntitlementsEnsureKeep'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Kind            = 'Group'
                Keep            = @( @{ Id = '{{Request.Intent.GroupCDn}}' } )
            }
        }

        @{
            Name = 'Move'
            Type = 'IdLE.Step.MoveIdentity'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                TargetContainer = '{{Request.Intent.DisabledOuPath}}'
            }
        }
    )
}
