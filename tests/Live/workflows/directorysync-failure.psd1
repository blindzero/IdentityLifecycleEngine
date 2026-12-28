@{
    Name           = 'Live test - Entra Connect failure'
    LifecycleEvent = 'Operational'
    Description    = 'Fails on purpose: the server does not exist.'

    Steps          = @(
        @{
            Name = 'Fail'
            Type = 'IdLE.Step.TriggerDirectorySync'
            With = @{
                AuthSessionName = 'EntraConnect'
                ComputerName    = 'idle-live-does-not-exist.invalid'
                PolicyType      = 'Delta'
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
