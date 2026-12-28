@{
    Name           = 'Live test - Entra Connect delta sync'
    LifecycleEvent = 'Operational'
    Description    = 'Triggers a delta sync and waits for completion.'

    Steps          = @(
        @{
            Name = 'DeltaSync'
            Type = 'IdLE.Step.TriggerDirectorySync'
            With = @{
                AuthSessionName     = 'EntraConnect'
                ComputerName        = '{{Request.Intent.EntraConnectServer}}'
                PolicyType          = 'Delta'
                Wait                = $true
                TimeoutSeconds      = 600
                PollIntervalSeconds = 10
            }
        }
    )
}
