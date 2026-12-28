@{
    Name           = 'Live test - Exchange Online failure'
    LifecycleEvent = 'Mover'
    Description    = 'Fails on purpose: the mailbox does not exist.'

    Steps          = @(
        @{
            Name = 'Fail'
            Type = 'IdLE.Step.Mailbox.EnsureType'
            With = @{
                IdentityKey = 'idle-live-does-not-exist@invalid.invalid'
                MailboxType = 'Shared'
            }
        }
    )

    OnFailureSteps = @(
        @{
            Name = 'ReportFailure'
            Type = 'IdLE.Step.EmitEvent'
            With = @{
                Message = 'OnFailureSteps ran'
                Level   = 'Warning'
            }
        }
    )
}
