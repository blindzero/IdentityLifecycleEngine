#requires -Version 7.0

<#
.SYNOPSIS
Sets up an AD LDS instance for the integration tests of the Active Directory provider.

.DESCRIPTION
Installs the Windows features AD LDS and the ActiveDirectory module, creates an instance with an empty directory
(DC=idle,DC=test) and extends its schema with the user attributes that the provider uses.

Made for a temporary machine such as a GitHub-hosted runner. It changes Windows features and needs administrator rights.

.PARAMETER Port
LDAP port of the instance. The next port is used for SSL. Do not use a port from 49152 on, because Windows assigns these
ports to other programs at random.

.OUTPUTS
System.String. The server name for the -Server parameter of the ActiveDirectory cmdlets.

.EXAMPLE
$env:IDLE_TEST_AD_SERVER = ./tests/Integration/Start-IdleAdLds.ps1
#>
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateRange(1024, 49150)]
    [int] $Port = 3890
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$server = "localhost:$Port"
$adamPath = Join-Path -Path $env:SystemRoot -ChildPath 'ADAM'
$dataPath = Join-Path -Path $env:SystemDrive -ChildPath 'idle-ad-lds'

$null = Install-WindowsFeature -Name ADLDS, RSAT-AD-PowerShell -WarningAction SilentlyContinue

$answerFile = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'idle-ad-lds.txt'
@(
    '[ADAMInstall]'
    'InstallType=Unique'
    'InstanceName=idle'
    "LocalLDAPPortToListenOn=$Port"
    "LocalSSLPortToListenOn=$($Port + 1)"
    'NewApplicationPartitionToCreate="DC=idle,DC=test"'
    "DataFilesPath=$dataPath"
    "LogFilesPath=$dataPath"
) | Set-Content -Path $answerFile -Encoding ascii

$setup = Start-Process -FilePath (Join-Path -Path $adamPath -ChildPath 'adaminstall.exe') -ArgumentList '/quiet', "/answer:$answerFile" -PassThru -Wait
if ($setup.ExitCode -ne 0) {
    $result = Get-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\ADAM_Installer_Results' -ErrorAction SilentlyContinue
    throw "adaminstall.exe failed with exit code $($setup.ExitCode): $($result | Select-Object -Property ADAMInstall* | Out-String)"
}

# MS-User.LDF contains the user class for AD LDS. The second file contains the Active Directory schema; existing
# entries are skipped (-k). Only the second file is Unicode (-u).
foreach ($import in @(
        @{ File = 'MS-User.LDF'; Arguments = @('-c', 'CN=Schema,CN=Configuration,DC=X', '#schemaNamingContext') }
        @{ File = 'MS-AdamSchemaW2K8.LDF'; Arguments = @('-u', '-c', 'CN=Configuration,DC=X', '#configurationNamingContext') }
    )) {
    $arguments = @('-i', '-k', '-f', (Join-Path -Path $adamPath -ChildPath $import.File), '-s', $server, '-j', $dataPath) + $import.Arguments
    $output = & ldifde @arguments
    if ($LASTEXITCODE -ne 0) {
        throw "The import of $($import.File) failed: $($output -join ' ')"
    }
}

Import-Module -Name ActiveDirectory -WarningAction SilentlyContinue

function Restart-IdleAdLds {
    # The Active Directory Web Services find a new or changed instance only after a restart.
    Restart-Service -Name 'ADAM_idle' -Force
    Restart-Service -Name 'ADWS'
    for ($attempt = 1; ; $attempt++) {
        try { return Get-ADRootDSE -Server $server }
        catch {
            if ($attempt -ge 20) { throw }
            Start-Sleep -Seconds 1
        }
    }
}

$root = Restart-IdleAdLds

# In Active Directory, a user has more attributes than the user class of AD LDS.
$schema = $root.schemaNamingContext
$userClass = Get-ADObject -Server $server -SearchBase $schema -Filter "lDAPDisplayName -eq 'user'"
foreach ($attribute in 'sAMAccountName', 'department', 'company', 'employeeID', 'c', 'mail', 'manager', 'title', 'displayName', 'userPrincipalName') {
    try {
        Set-ADObject -Server $server -Identity $userClass -Partition $schema -Add @{ mayContain = $attribute }
    }
    catch {
        # The class already has some of them. The tests show if one is missing.
        Write-Verbose "Attribute '$attribute' not added: $($_.Exception.Message)"
    }
}

# The provider searches without a search base, so the instance needs a default partition as in a domain.
Set-ADObject -Server $server -Identity $root.dsServiceName -Partition $root.configurationNamingContext -Replace @{ 'msDS-DefaultNamingContext' = 'DC=idle,DC=test' }
$null = Restart-IdleAdLds

return $server
