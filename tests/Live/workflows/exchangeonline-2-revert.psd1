@{
    Name           = 'Live test - Exchange Online revert'
    LifecycleEvent = 'Joiner'
    Description    = 'Removes the permissions, disables Out of Office and converts the mailbox back to a user mailbox.'

    Steps          = @(
        @{
            Name = 'RevokePermissions'
            Type = 'IdLE.Step.Mailbox.EnsurePermissions'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                Permissions = @(
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'FullAccess'; Ensure = 'Absent' }
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'SendAs'; Ensure = 'Absent' }
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'SendOnBehalf'; Ensure = 'Absent' }
                )
            }
        }

        @{
            Name = 'DisableOutOfOffice'
            Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                Config      = @{ Mode = 'Disabled' }
            }
        }

        @{
            Name = 'EnsureUser'
            Type = 'IdLE.Step.Mailbox.EnsureType'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                MailboxType = 'User'
            }
        }

        @{
            Name = 'GetInfo'
            Type = 'IdLE.Step.Mailbox.GetInfo'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
            }
        }
    )
}
