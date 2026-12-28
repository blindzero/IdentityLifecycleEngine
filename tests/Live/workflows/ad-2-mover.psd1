@{
    Name           = 'Live test - AD mover'
    LifecycleEvent = 'Mover'
    Description    = 'Changes and clears attributes and removes one group.'

    Steps          = @(
        @{
            Name = 'Attributes'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Attributes      = @{
                    Department = 'Mover'
                    Title      = $null
                    Country    = $null
                }
            }
        }

        @{
            Name = 'RemoveGroupA'
            Type = 'IdLE.Step.EnsureEntitlement'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.GroupADn}}' }
                State           = 'Absent'
            }
        }
    )
}
