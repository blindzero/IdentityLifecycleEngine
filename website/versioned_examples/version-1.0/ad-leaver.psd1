@{
    Name        = 'AD - Leaver (offboarding)'
    LifecycleEvent = 'Leaver'
    Description = 'Disables an AD identity and applies offboarding changes. Includes notes for mover-to-leaver transitions.'

    Steps = @(
        @{
            Type = 'IdLE.Step.DisableIdentity'
            Name     = 'Disable identity'
            With     = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
            }
        }

        @{
            Type = 'IdLE.Step.EnsureAttributes'
            Name     = 'Stamp offboarding attributes'
            With     = @{
                AuthSessionName = 'Directory'
                IdentityKey = '{{Request.Intent.SamAccountName}}'
                Attributes      = @{
                    Description = 'Leaver (CorrelationId: {{Request.CorrelationId}}) - {{Request.Intent.LeaverReason}}'
                }
            }
        }

        # Optional steps: the request must always contain PruneGroups, RemoveGroups and MoveToDisabledOu
        # in Request.Intent. Set a value to $true to run the step, and to $false to skip it.

        # Use with caution:
        # Removing groups can break business processes unexpectedly.
        # PruneEntitlementsEnsureKeep removes all groups except the keep set AND ensures
        # explicit Keep items are present. Use PruneEntitlements if you only need removal.
        @{
            Type      = 'IdLE.Step.PruneEntitlementsEnsureKeep'
            Name      = 'Prune group memberships (leaver)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.PruneGroups'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                Kind            = 'Group'

                # Explicitly retain this group and ensure it is present after pruning.
                Keep            = @(
                    @{ Id = '{{Request.Intent.LeaverRetainGroupDn}}' }
                )
                # Pattern-based retention is not supported by PruneEntitlementsEnsureKeep. Use a
                # separate IdLE.Step.PruneEntitlements step earlier in the workflow if you need to
                # preserve wildcard-matched memberships without granting them.
            }
        }

        # Alternatively, remove individual managed group memberships one by one:
        # Prefer PruneEntitlementsEnsureKeep above for bulk removal scenarios.
        @{
            Type      = 'IdLE.Step.EnsureEntitlement'
            Name      = 'Remove managed group membership (optional, department)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.RemoveGroups'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'

                # Only remove what you explicitly manage via IdLE.
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.DepartmentGroupDn}}' }
                State           = 'Absent'
            }
        }

        @{
            Type      = 'IdLE.Step.EnsureEntitlement'
            Name      = 'Remove managed group membership (optional, project)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.RemoveGroups'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'

                # Only remove what you explicitly manage via IdLE.
                Entitlement     = @{ Kind = 'Group'; Id = '{{Request.Intent.ProjectGroupDn}}' }
                State           = 'Absent'
            }
        }

        # --- Mover-to-leaver transition notes (operational) ---
        # Common approach:
        # - Day 0: Disable + stamp description (safe, minimal risk)
        # - Day N: Remove managed groups + move to Disabled OU (explicit opt-in)
        @{
            Type      = 'IdLE.Step.MoveIdentity'
            Name      = 'Move to Disabled OU (optional)'
            Condition = @{ Equals = @{ Path = 'Request.Intent.MoveToDisabledOu'; Value = $true } }
            With      = @{
                AuthSessionName = 'Directory'
                IdentityKey     = '{{Request.Intent.SamAccountName}}'
                TargetContainer = '{{Request.Intent.DisabledOuPath}}'
            }
        }
    )
}
