Set-StrictMode -Version Latest

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule
}

Describe 'Test-IdleWorkflow' {
    Context 'Validation' {
        It 'returns a valid result for a minimal correct workflow' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner.psd1' -Content @'
@{
  Name           = 'Joiner - Standard'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'ResolveIdentity'; Type = 'Test.IdLE.Step.ResolveIdentity' }
  )
}
'@

            $result = Test-IdleWorkflow -WorkflowPath $wfPath

            $result | Should -Not -BeNullOrEmpty
            $result.IsValid | Should -BeTrue
            $result.WorkflowName | Should -Be 'Joiner - Standard'
            $result.LifecycleEvent | Should -Be 'Joiner'
            $result.StepCount | Should -Be 1
        }

        It 'accepts OnFailureSteps as an optional top-level section' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-onfailure.psd1' -Content @'
@{
  Name           = 'Joiner - OnFailure'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'ResolveIdentity'; Type = 'Test.IdLE.Step.ResolveIdentity' }
  )
  OnFailureSteps = @(
    @{ Name = 'Containment'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1' } }
  )
}
'@

            { Test-IdleWorkflow -WorkflowPath $wfPath } | Should -Not -Throw

            $result = Test-IdleWorkflow -WorkflowPath $wfPath
            $result.IsValid | Should -BeTrue
            $result.WorkflowName | Should -Be 'Joiner - OnFailure'
            $result.LifecycleEvent | Should -Be 'Joiner'
            $result.StepCount | Should -Be 1
        }
    }

    Context 'Schema errors' {
        It 'reports a required root key in the same way: <Key> = <Value>' -ForEach @(
            foreach ($key in 'Name', 'LifecycleEvent', 'Steps') {
                @{ Key = $key; Value = '(missing)' }
                @{ Key = $key; Value = '$null' }
            }
        ) {
            $values = @{ Name = "'x'"; LifecycleEvent = "'Joiner'"; Steps = "@(@{ Name = 'Step'; Type = 'IdLE.Step.EmitEvent' })" }
            if ($Value -eq '(missing)') { $values.Remove($Key) } else { $values[$Key] = $Value }
            $content = "@{ $(($values.Keys | ForEach-Object { "$_ = $($values[$_])" }) -join '; ') }"
            $wfPath = New-IdleTestWorkflowFile -FileName 'root-key.psd1' -Content $content

            $expected = [WildcardPattern]::Escape("Workflow validation failed:`n- Missing or empty required root key '$Key'. (Parameter 'WorkflowPath')")
            { Test-IdleWorkflow -WorkflowPath $wfPath } | Should -Throw -ExpectedMessage $expected
            { New-IdlePlan -WorkflowPath $wfPath -Request (New-IdleRequest -LifecycleEvent 'Joiner') } | Should -Throw -ExpectedMessage $expected
        }

        It 'reports every error of a step in <List> once' -ForEach @(
            @{ List = 'Steps'; Other = '' }
            @{ List = 'OnFailureSteps'; Other = "Steps = @(@{ Name = 'Step'; Type = 'IdLE.Step.EmitEvent' });" }
        ) {
            $step = "@{ With = 'x'; Condition = 'x' }"
            $wfPath = New-IdleTestWorkflowFile -FileName 'step-errors.psd1' -Content "@{ Name = 'x'; LifecycleEvent = 'Joiner'; $Other $List = @($step, 'x') }"

            $exception = { Test-IdleWorkflow -WorkflowPath $wfPath } | Should -Throw -PassThru

            @($exception.Exception.Message -split "`n- ").Count | Should -Be 6 -Because 'the message has a heading and 5 errors: Name, Type, Condition, With, no hashtable'
        }

        It 'reports an entry of <List> that is $null' -ForEach @(
            @{ List = 'Steps'; Content = "Steps = @(`$null, @{ Name = 'Step'; Type = 'IdLE.Step.EmitEvent' })" }
            @{ List = 'OnFailureSteps'; Content = "Steps = @(@{ Name = 'Step'; Type = 'IdLE.Step.EmitEvent' }); OnFailureSteps = @(`$null, @{ Name = 'Other'; Type = 'IdLE.Step.EmitEvent' })" }
        ) {
            $wfPath = New-IdleTestWorkflowFile -FileName 'null-step.psd1' -Content "@{ Name = 'x'; LifecycleEvent = 'Joiner'; $Content }"

            { Test-IdleWorkflow -WorkflowPath $wfPath } |
                Should -Throw -ExpectedMessage ([WildcardPattern]::Escape("Workflow validation failed:`n- $List[0] must be a hashtable. (Parameter 'WorkflowPath')"))
        }

        It 'rejects unknown root keys such as CleanupSteps' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-cleanupsteps.psd1' -Content @'
@{
  Name           = 'Joiner - Invalid'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'ResolveIdentity'; Type = 'Test.IdLE.Step.ResolveIdentity' }
  )
  CleanupSteps   = @(
    @{ Name = 'Nope'; Type = 'IdLE.Step.DisableIdentity' }
  )
}
'@

            try {
                Test-IdleWorkflow -WorkflowPath $wfPath | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'Unknown root key'
                $_.Exception.Message | Should -Match 'CleanupSteps'
            }
        }

        It 'fails when workflow LifecycleEvent does not match request LifecycleEvent' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'joiner-mismatch.psd1' -Content @'
@{
  Name           = 'Joiner - Standard'
  LifecycleEvent = 'Joiner'
  Steps          = @(
    @{ Name = 'ResolveIdentity'; Type = 'Test.IdLE.Step.ResolveIdentity' }
  )
}
'@

            $req = New-IdleTestRequest -LifecycleEvent 'Leaver'

            try {
                Test-IdleWorkflow -WorkflowPath $wfPath -Request $req | Out-Null
                throw 'Expected an exception but none was thrown.'
            }
            catch {
                $_.Exception.Message | Should -Match 'does not match request LifecycleEvent'
            }
        }
    }

    Context 'Step inputs' {
        BeforeAll {
            function Get-WorkflowError {
                param([string] $Path)

                try {
                    $null = Test-IdleWorkflow -WorkflowPath $Path
                }
                catch {
                    return $_.Exception.Message
                }

                throw 'Expected an exception but none was thrown.'
            }
        }

        It 'reports all unknown and missing keys at once, with step name and supported keys' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-all.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1'; Reason = 'left' } }
    @{ Name = 'Move'; Type = 'IdLE.Step.MoveIdentity'; With = @{ IdentityKey = 'user1' } }
    @{ Name = 'NoWith'; Type = 'IdLE.Step.EnableIdentity' }
  )
  OnFailureSteps = @(
    @{ Name = 'Notify'; Type = 'IdLE.Step.EmitEvent'; With = @{ Text = 'failed' } }
  )
}
'@

            $message = Get-WorkflowError -Path $wfPath

            $message | Should -BeLike "*WithKeyUnknown: Step 'Disable' (type 'IdLE.Step.DisableIdentity'): With.Reason is not supported. Supported keys: AuthSessionName, AuthSessionOptions, IdentityKey, Provider.*"
            $message | Should -BeLike "*WithKeyMissing: Step 'Move' (type 'IdLE.Step.MoveIdentity'): With.TargetContainer is required. Supported keys: *"
            $message | Should -BeLike "*WithKeyMissing: Step 'NoWith' (type 'IdLE.Step.EnableIdentity'): With.IdentityKey is required.*"
            $message | Should -BeLike "*WithKeyUnknown: OnFailureSteps step 'Notify' (type 'IdLE.Step.EmitEvent'): With.Text is not supported.*"
            @($message -split "`n" | Where-Object { $_ -like '- *' }).Count | Should -Be 4
        }

        It 'reports step input errors together with structural errors' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-structure.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Unknown        = 'x'
  Steps          = @(
    @{ Name = 'Disable'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = 'user1'; Reason = 'left' } }
  )
}
'@

            $message = Get-WorkflowError -Path $wfPath

            $message | Should -BeLike '*Unknown root key*'
            $message | Should -BeLike '*With.Reason is not supported*'
        }

        It 'checks nested keys in hashtables and arrays' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-nested.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Grant'; Type = 'IdLE.Step.EnsureEntitlement'; With = @{ IdentityKey = 'user1'; Entitlement = @{ Kind = 'Group' } } }
    @{ Name = 'Oof'; Type = 'IdLE.Step.Mailbox.EnsureOutOfOffice'; With = @{ IdentityKey = 'user1'; Config = @{ Mode = 'Enabled'; Message = 'x' } } }
    @{
      Name = 'Permissions'
      Type = 'IdLE.Step.Mailbox.EnsurePermissions'
      With = @{
        IdentityKey = 'user1'
        Permissions = @(
          @{ AssignedUser = 'a'; Right = 'SendAs'; Ensure = 'Present' }
          @{ AssignedUser = 'b'; Right = 'SendAs'; State = 'Present' }
        )
      }
    }
  )
}
'@

            $message = Get-WorkflowError -Path $wfPath

            $message | Should -BeLike '*With.Entitlement.Id is required*'
            $message | Should -BeLike '*With.Config.Message is not supported*'
            $message | Should -BeLike '*With.Permissions`[1`].State is not supported*'
            $message | Should -BeLike '*With.Permissions`[1`].Ensure is required*'
            $message | Should -Not -BeLike '*Permissions`[0`]*'
        }

        It 'treats a required key with $null as missing and ignores the key casing' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-null.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Null'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = $null } }
    @{ Name = 'Casing'; Type = 'IdLE.Step.DisableIdentity'; With = @{ identitykey = 'user1'; provider = 'Identity' } }
  )
}
'@

            $message = Get-WorkflowError -Path $wfPath

            $message | Should -BeLike "*WithKeyMissing: Step 'Null'*"
            $message | Should -Not -BeLike "*Step 'Casing'*"
        }

        It 'does not check values, templates, additional keys and free-form content' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-values.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Template'; Type = 'IdLE.Step.DisableIdentity'; With = @{ IdentityKey = '{{Request.Intent.NotSet}}' } }
    @{ Name = 'WrongValue'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'x'; Level = 'Loud' } }
    @{ Name = 'WholeTemplate'; Type = 'IdLE.Step.EnsureEntitlement'; With = @{ IdentityKey = 'user1'; Entitlement = '{{Request.Intent.Entitlement}}' } }
    @{ Name = 'Additional'; Type = 'IdLE.Step.EnsureEntitlement'; With = @{ IdentityKey = 'user1'; Entitlement = @{ Kind = 'Group'; Id = 'g'; Custom = 1 } } }
    @{ Name = 'FreeForm'; Type = 'IdLE.Step.EnsureAttributes'; With = @{ IdentityKey = 'user1'; Attributes = @{ Anything = 'x' } } }
  )
}
'@

            { Test-IdleWorkflow -WorkflowPath $wfPath } | Should -Not -Throw
        }

        It 'rejects the common provider keys for steps without a provider' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-provider.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @( @{ Name = 'Emit'; Type = 'IdLE.Step.EmitEvent'; With = @{ Message = 'x'; Provider = 'Identity' } } )
}
'@

            Get-WorkflowError -Path $wfPath | Should -BeLike '*With.Provider is not supported*'
        }

        It 'writes one warning per step type without loaded metadata' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-unknown-type.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{ Name = 'Custom1'; Type = 'Test.IdLE.Step.NotLoaded'; With = @{ Anything = 'x' } }
    @{ Name = 'Custom2'; Type = 'Test.IdLE.Step.NotLoaded' }
  )
}
'@

            $result = Test-IdleWorkflow -WorkflowPath $wfPath -WarningVariable warnings -WarningAction SilentlyContinue 3>$null

            $result.IsValid | Should -BeTrue
            @($warnings).Count | Should -Be 1
            [string]$warnings[0] | Should -BeLike "*'Test.IdLE.Step.NotLoaded'*no loaded metadata*"
        }

        It 'does not change planning: inputs of steps that are not applicable are not checked' {
            $wfPath = New-IdleTestWorkflowFile -FileName 'inputs-planning.psd1' -Content @'
@{
  Name           = 'Inputs'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{
      Name      = 'Optional'
      Type      = 'IdLE.Step.EmitEvent'
      Condition = @{ Equals = @{ Path = 'Request.Intent.Notify'; Value = $true } }
      With      = @{ Unknown = 'x' }
    }
  )
}
'@
            $request = New-IdleTestRequest -LifecycleEvent 'Leaver' -Intent @{ Notify = $false }

            (New-IdlePlan -WorkflowPath $wfPath -Request $request).Steps[0].Status | Should -Be 'NotApplicable'
            Get-WorkflowError -Path $wfPath | Should -BeLike '*With.Unknown is not supported*'
        }
    }
}
