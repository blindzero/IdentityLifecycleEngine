@{
    Name           = 'Live test - Entra ID failure'
    LifecycleEvent = 'Mover'
    Description    = 'Fails on purpose: the user does not exist.'

    Steps          = @(
        @{
            Name = 'Fail'
            Type = 'IdLE.Step.EnsureAttributes'
            With = @{
                AuthSessionName = 'MicrosoftGraph'
                IdentityKey     = '00000000-0000-0000-0000-000000000000'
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
