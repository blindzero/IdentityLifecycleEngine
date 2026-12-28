@{
    Name           = 'Live test - AD failure'
    LifecycleEvent = 'Mover'
    Description    = 'Fails on purpose: the user does not exist.'

    Steps          = @(
        @{
            Name = 'Fail'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = 'idle-live-does-not-exist'
                Attributes      = @{ Department = 'x' }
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
