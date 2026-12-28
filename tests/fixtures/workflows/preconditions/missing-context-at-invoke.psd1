@{
  Name           = 'Missing Context Path At Invoke'
  LifecycleEvent = 'Leaver'
  Steps          = @(
    @{
      Name = 'First'
      Type = 'Test.IdLE.Step.First'
    }
    @{
      Name         = 'Guarded'
      Type         = 'Test.IdLE.Step.MissingContextAtInvoke'
      Precondition = @{
        All = @(
          @{ In = @{ Path = 'Request.Context.NA'; Values = @('EU', 'DE') } }
        )
      }
    }
  )
}
