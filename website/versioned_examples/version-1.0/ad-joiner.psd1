@{
    Name           = 'AD Joiner - Complete Onboarding'
    LifecycleEvent = 'Joiner'
    Description    = 'Creates or updates an AD user with core attributes and baseline group memberships. Includes optional mover patterns.'

    Steps = @(
        # --- Identity creation / baseline ---
        @{
            Type = 'IdLE.Step.CreateIdentity'
            Name     = 'Create identity (if missing)'
            With     = @{
                # Required by the provider: which auth session to use
                AuthSessionName = 'Directory'

                # Provider-specific: identify the target identity
                # The exact key names depend on provider contracts; keep it consistent with your provider docs.
                IdentityKey  = '{{Request.Intent.SamAccountName}}'

                # Optional: initial attributes that are commonly required
                Attributes = @{
                    GivenName   = '{{Request.Intent.GivenName}}'
                    Surname     = '{{Request.Intent.Surname}}'
                    DisplayName = '{{Request.Intent.DisplayName}}'
                }
            }
        }

        @{
            Type = 'IdLE.Step.EnsureAttributes'
            Name     = 'Ensure core attributes'
            With     = @{
                AuthSessionName = 'Directory'
                IdentityKey         = '{{Request.Intent.SamAccountName}}'

                Attributes = @{
                    EmailAddress = '{{Request.Intent.EmailAddress}}'
                    Department   = '{{Request.Intent.Department}}'
                    Title        = '{{Request.Intent.Title}}'
                    Company      = '{{Request.Intent.Company}}'
                    Office       = '{{Request.Intent.Office}}'
                    Manager      = '{{Request.Intent.ManagerSamAccountName}}'
                    OfficePhone  = '{{Request.Intent.OfficePhone}}'
                }
            }
        }

        # Baseline groups: add one EnsureEntitlement step per group.
        @{
            Type = 'IdLE.Step.EnsureEntitlement'
            Name = 'Ensure baseline group membership (all employees)'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.AllEmployeesGroupDn}}' }
                State           = 'Present'
            }
        }

        @{
            Type = 'IdLE.Step.EnsureEntitlement'
            Name = 'Ensure baseline group membership (location)'
            With = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.LocationGroupDn}}' }
                State           = 'Present'
            }
        }

        # --- Optional: Mover patterns ---
        # The request must always contain Request.Intent.IsMover. Set it to $true to run these steps,
        # and to $false to skip them.

        @{
            Type      = 'IdLE.Step.EnsureAttributes'
            Name      = 'Mover: update org attributes (optional)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.IsMover'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Attributes      = @{
                    Department  = '{{Request.Intent.NewDepartment}}'
                    Title       = '{{Request.Intent.NewTitle}}'
                    Office      = '{{Request.Intent.NewOffice}}'
                    Manager     = '{{Request.Intent.NewManagerSamAccountName}}'
                    Description = 'Moved (CorrelationId: {{Request.CorrelationId}})'
                }
            }
        }

        # Add one EnsureEntitlement step per group change required on a mover.
        @{
            Type      = 'IdLE.Step.EnsureEntitlement'
            Name      = 'Mover: ensure group membership (optional, new location)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.IsMover'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.NewLocationGroupDn}}' }
                State           = 'Present'
            }
        }

        @{
            Type      = 'IdLE.Step.EnsureEntitlement'
            Name      = 'Mover: ensure group membership (optional, new department)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.IsMover'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.NewDepartmentGroupDn}}' }
                State           = 'Present'
            }
        }

        @{
            Type      = 'IdLE.Step.EnsureEntitlement'
            Name      = 'Mover: ensure group membership (optional, project)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.IsMover'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.ProjectGroupDn}}' }
                State           = 'Present'
            }
        }
    )
}
