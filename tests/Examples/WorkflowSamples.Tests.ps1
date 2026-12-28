Set-StrictMode -Version Latest

BeforeDiscovery {
    $templatesPath = Join-Path -Path $PSScriptRoot -ChildPath '../../examples/workflows/templates'
    $templateFiles = @(Get-ChildItem -Path $templatesPath -Filter '*.psd1' -File | ForEach-Object { @{ FileName = $_.Name } })
    $adTemplateFiles = @($templateFiles | Where-Object { $_.FileName -like 'ad-*' })
}

BeforeAll {
    . (Join-Path (Split-Path -Path $PSScriptRoot -Parent) '_testHelpers.ps1')
    Import-IdleTestModule

    $workflowsPath = Join-Path -Path (Get-RepoRootPath) -ChildPath 'examples/workflows'
}

Describe 'Example workflows' {
    Context 'Mock workflows' {
        BeforeAll {
            $mockWorkflowsPath = Join-Path -Path $workflowsPath -ChildPath 'mock'
            $mockWorkflows = Get-ChildItem -Path $mockWorkflowsPath -Filter '*.psd1' -File -ErrorAction SilentlyContinue
        }

        It 'discovers mock workflow files' {
            $mockWorkflowsPath | Should -Exist
            $mockWorkflows | Should -Not -BeNullOrEmpty
        }

        It 'validates mock workflows with Test-IdleWorkflow' {
            foreach ($file in $mockWorkflows) {
                { Test-IdleWorkflow -WorkflowPath $file.FullName } | Should -Not -Throw
            }
        }

        It 'creates a plan for every mock workflow' {
            $providers = @{ Identity = New-IdleMockIdentityProvider }

            foreach ($file in $mockWorkflows) {
                $workflow = Import-PowerShellDataFile -Path $file.FullName
                $lifecycleEvent = if ($workflow.ContainsKey('LifecycleEvent')) { $workflow.LifecycleEvent } else { 'Joiner' }
                $request = New-IdleTestRequest -LifecycleEvent $lifecycleEvent -Actor 'test-user'
            
                { New-IdlePlan -WorkflowPath $file.FullName -Request $request -Providers $providers } | Should -Not -Throw
            }
        }

        It 'executes every mock workflow successfully' {
            $providers = @{ Identity = New-IdleMockIdentityProvider }

            foreach ($file in $mockWorkflows) {
                $workflow = Import-PowerShellDataFile -Path $file.FullName
                $lifecycleEvent = if ($workflow.ContainsKey('LifecycleEvent')) { $workflow.LifecycleEvent } else { 'Joiner' }
                $request = New-IdleTestRequest -LifecycleEvent $lifecycleEvent -Actor 'test-user'
            
                $plan = New-IdlePlan -WorkflowPath $file.FullName -Request $request -Providers $providers
                $result = Invoke-IdlePlan -Plan $plan -Providers $providers
            
                $result.Status | Should -Be 'Completed' -Because "Mock workflow '$($file.Name)' should complete successfully"
            }
        }
    }

    Context 'Template workflows' {
        BeforeAll {
            $templatesWorkflowsPath = Join-Path -Path $workflowsPath -ChildPath 'templates'

            Import-IdleTestMailboxModule

            # One stub for every provider alias. It advertises all capabilities that the loaded step packs require.
            $capabilities = @(
                foreach ($module in 'IdLE.Steps.Common', 'IdLE.Steps.DirectorySync', 'IdLE.Steps.Mailbox') {
                    $catalog = & "$module\Get-IdleStepMetadataCatalog"
                    foreach ($metadata in $catalog.Values) { $metadata['RequiredCapabilities'] }
                }
            ) | Where-Object { $_ } | Sort-Object -Unique

            $stubProvider = [pscustomobject]@{ Capabilities = $capabilities }
            $stubProvider | Add-Member -MemberType ScriptMethod -Name GetCapabilities -Value { return $this.Capabilities }

            $templateProviders = @{
                Identity       = $stubProvider
                Directory      = $stubProvider
                DirectorySync  = $stubProvider
                ExchangeOnline = $stubProvider
            }

            # Request values per template. All optional steps are enabled, because planning does not check
            # the With of steps that are not applicable.
            $templateRequests = @{
                'ad-joiner.psd1'                               = @{
                    Intent = @{
                        SamAccountName           = 'jdoe'
                        GivenName                = 'Jane'
                        Surname                  = 'Doe'
                        DisplayName              = 'Jane Doe'
                        EmailAddress             = 'jane.doe@contoso.com'
                        Department               = 'Sales'
                        Title                    = 'Manager'
                        Company                  = 'Contoso'
                        Office                   = 'Berlin'
                        ManagerSamAccountName    = 'boss'
                        OfficePhone              = '+49 30 123456'
                        AllEmployeesGroupDn      = 'CN=All-Employees,OU=Groups,DC=contoso,DC=com'
                        LocationGroupDn          = 'CN=Berlin,OU=Groups,DC=contoso,DC=com'
                        IsMover                  = $true
                        NewDepartment            = 'Marketing'
                        NewTitle                 = 'Director'
                        NewOffice                = 'Munich'
                        NewManagerSamAccountName = 'newboss'
                        NewLocationGroupDn       = 'CN=Munich,OU=Groups,DC=contoso,DC=com'
                        NewDepartmentGroupDn     = 'CN=Marketing,OU=Groups,DC=contoso,DC=com'
                        ProjectGroupDn           = 'CN=Project-X,OU=Groups,DC=contoso,DC=com'
                    }
                }
                'ad-leaver.psd1'                               = @{
                    Intent = @{
                        SamAccountName      = 'jdoe'
                        LeaverReason        = 'Contract ended'
                        PruneGroups         = $true
                        LeaverRetainGroupDn = 'CN=Leaver,OU=Groups,DC=contoso,DC=com'
                        RemoveGroups        = $true
                        DepartmentGroupDn   = 'CN=Sales,OU=Groups,DC=contoso,DC=com'
                        ProjectGroupDn      = 'CN=Project-X,OU=Groups,DC=contoso,DC=com'
                        MoveToDisabledOu    = $true
                        DisabledOuPath      = 'OU=Disabled,DC=contoso,DC=com'
                    }
                }
                'ad-joiner-entraconnect-entraid.psd1'          = @{
                    Intent = @{
                        SamAccountName        = 'jdoe'
                        GivenName             = 'Jane'
                        Surname               = 'Doe'
                        Department            = 'Sales'
                        EntraConnectServer    = 'sync01.contoso.com'
                        UserPrincipalName     = 'jane.doe@contoso.com'
                        AllEmployeesGroupId   = '00000000-0000-0000-0000-000000000001'
                        AllEmployeesGroupName = 'All Employees'
                    }
                }
                'directorysync-entraconnect-trigger-sync.psd1' = @{
                    Intent = @{
                        ComputerName = 'sync01.contoso.com'
                        PolicyType   = 'Delta'
                    }
                }
                'entraid-joiner.psd1'                          = @{
                    IdentityKeys = @{ UserPrincipalName = 'jane.doe@contoso.com' }
                    Intent       = @{
                        UserPrincipalName                 = 'jane.doe@contoso.com'
                        DisplayName                       = 'Jane Doe'
                        GivenName                         = 'Jane'
                        Surname                           = 'Doe'
                        Mail                              = 'jane.doe@contoso.com'
                        Department                        = 'Sales'
                        JobTitle                          = 'Manager'
                        OfficeLocation                    = 'Berlin'
                        CompanyName                       = 'Contoso'
                        TemporaryPassword                 = 'not-a-real-password'
                        AllEmployeesGroupId               = '00000000-0000-0000-0000-000000000001'
                        DepartmentGroupId                 = '00000000-0000-0000-0000-000000000002'
                        DepartmentAdministrativeUnitId    = '00000000-0000-0000-0000-000000000003'
                        IsMover                           = $true
                        NewDepartment                     = 'Marketing'
                        NewJobTitle                       = 'Director'
                        NewOfficeLocation                 = 'Munich'
                        NewManagerObjectId                = '00000000-0000-0000-0000-000000000004'
                        ProjectGroupId                    = '00000000-0000-0000-0000-000000000005'
                        NewDepartmentAdministrativeUnitId = '00000000-0000-0000-0000-000000000006'
                    }
                }
                'entraid-leaver.psd1'                          = @{
                    IdentityKeys = @{ UserPrincipalName = 'jane.doe@contoso.com' }
                    Intent       = @{
                        DisplayName                         = 'Jane Doe'
                        RevokeAllGroupMemberships           = $true
                        PruneGroupMemberships               = $true
                        LeaverRetainGroupId                 = '00000000-0000-0000-0000-000000000001'
                        RevokeAdministrativeUnitMemberships = $true
                        PruneAdministrativeUnitMemberships  = $true
                        RetainAdministrativeUnitId          = '00000000-0000-0000-0000-000000000002'
                        DeleteAfterDisable                  = $true
                    }
                }
                'entraid-exo-leaver.psd1'                      = @{
                    Intent = @{
                        UserPrincipalName = 'jane.doe@contoso.com'
                        UserObjectId      = '00000000-0000-0000-0000-000000000001'
                    }
                }
                'exo-joiner.psd1'                              = @{
                    Intent = @{ UserPrincipalName = 'jane.doe@contoso.com' }
                }
                'exo-leaver.psd1'                              = @{
                    Intent = @{
                        UserPrincipalName = 'jane.doe@contoso.com'
                        Manager           = @{ Mail = 'boss@contoso.com'; DisplayName = 'The Boss' }
                        ServiceDesk       = @{ Mail = 'servicedesk@contoso.com'; DisplayName = 'Service Desk' }
                    }
                }
            }

            function New-TemplatePlan {
                param(
                    [string] $FileName,
                    [string] $Path = (Join-Path -Path $templatesWorkflowsPath -ChildPath $FileName)
                )

                $requestValues = $templateRequests[$FileName]
                $lifecycleEvent = [string](Import-PowerShellDataFile -Path $Path).LifecycleEvent
                $request = New-IdleTestRequest -LifecycleEvent $lifecycleEvent -Actor 'test-user' @requestValues

                return New-IdlePlan -WorkflowPath $Path -Request $request -Providers $templateProviders
            }
        }

        It 'validates <FileName> with Test-IdleWorkflow' -ForEach $templateFiles {
            { Test-IdleWorkflow -WorkflowPath (Join-Path -Path $templatesWorkflowsPath -ChildPath $FileName) } | Should -Not -Throw
        }

        It 'creates a plan with all steps for <FileName>' -ForEach $templateFiles {
            $templateRequests.Keys | Should -Contain $FileName -Because 'every template needs request values in this test'

            $plan = New-TemplatePlan -FileName $FileName

            $plan.Steps | Should -Not -BeNullOrEmpty
            foreach ($step in $plan.Steps) {
                $step.Status | Should -Be 'Planned' -Because "the request values must enable step '$($step.Name)'"
            }
        }

        It 'rejects an unknown With key in <FileName>' -ForEach $templateFiles {
            $source = Get-Content -LiteralPath (Join-Path -Path $templatesWorkflowsPath -ChildPath $FileName) -Raw
            $path = Join-Path -Path $TestDrive -ChildPath $FileName
            [regex]::new('With(\s*)= @\{').Replace($source, "With`$1= @{`n UnknownTestKey = 'x'`n", 1) | Set-Content -LiteralPath $path

            { New-TemplatePlan -FileName $FileName -Path $path } | Should -Throw '*UnknownTestKey*'
        }

        It 'uses only attributes from the AD attribute contract in <FileName>' -ForEach $adTemplateFiles {
            # Planning does not know the provider contract, so a wrong attribute would only fail at execution time.
            . (Join-Path -Path (Get-RepoRootPath) -ChildPath 'src/IdLE.Provider.AD/Private/Get-IdleADAttributeContract.ps1')
            $workflow = Import-PowerShellDataFile -Path (Join-Path -Path $templatesWorkflowsPath -ChildPath $FileName)
            $steps = @($workflow.Steps | Where-Object {
                    $_.Type -in 'IdLE.Step.CreateIdentity', 'IdLE.Step.EnsureAttributes' -and $_.With.AuthSessionName -eq 'Directory'
                })

            $steps | Should -Not -BeNullOrEmpty
            foreach ($step in $steps) {
                $contract = Get-IdleADAttributeContract -Operation ($step.Type -replace '^IdLE\.Step\.')
                foreach ($attribute in $step.With.Attributes.Keys) {
                    $contract.Keys | Should -Contain $attribute -Because "step '$($step.Name)' uses it"
                }
            }
        }
    }
}
