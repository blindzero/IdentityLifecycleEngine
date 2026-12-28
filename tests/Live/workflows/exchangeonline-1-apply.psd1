@{
    Name           = 'Live test - Exchange Online apply'
    LifecycleEvent = 'Leaver'
    Description    = 'Reads the mailbox, converts it to shared, enables Out of Office and grants permissions.'

    Steps          = @(
        @{
            Name = 'GetInfo'
            Type = 'IdLE.Step.Mailbox.GetInfo'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
            }
        }

        @{
            Name = 'EnsureShared'
            Type = 'IdLE.Step.Mailbox.EnsureType'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                MailboxType = 'Shared'
            }
        }

        @{
            Name = 'EnableOutOfOffice'
            Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                Config      = @{
                    Mode             = 'Enabled'
                    InternalMessage  = 'IdLE live test (internal)'
                    ExternalMessage  = 'IdLE live test (external)'
                    ExternalAudience = 'All'
                }
            }
        }

        @{
            Name = 'GrantPermissions'
            Type = 'IdLE.Step.Mailbox.EnsurePermissions'
            With = @{
                IdentityKey = '{{Request.Intent.MailboxUpn}}'
                Permissions = @(
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'FullAccess'; Ensure = 'Present' }
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'SendAs'; Ensure = 'Present' }
                    @{ AssignedUser = '{{Request.Intent.DelegateUpn}}'; Right = 'SendOnBehalf'; Ensure = 'Present' }
                )
            }
        }
    )
}
