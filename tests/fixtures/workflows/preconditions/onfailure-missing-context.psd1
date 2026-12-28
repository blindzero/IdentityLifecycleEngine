@{
  Name           = 'OnFailure Precondition With Missing Context Path'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{
      Name                = 'Main'
      Type                = 'Test.IdLE.Step.Main'
      Precondition        = @{ Equals = @{ Path = 'Plan.LifecycleEvent'; Value = 'Joiner' } }
      OnPreconditionFalse = 'Fail'
    }
  )
  OnFailureSteps = @(
    @{
      Name                = 'First'
      Type                = 'Test.IdLE.Step.OnFailure'
      Precondition        = @{ NotContains = @{ Path = 'Request.Context.NA'; Value = 'X' } }
      OnPreconditionFalse = 'Fail'
    }
    @{
      Name = 'Second'
      Type = 'Test.IdLE.Step.OnFailure'
    }
  )
}
