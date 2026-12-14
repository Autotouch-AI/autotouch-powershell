@{
    RootModule           = 'Autotouch.psm1'
    ModuleVersion        = '0.1.0'
    CompatiblePSEditions = @('Desktop', 'Core')
    GUID                 = '52794ff1-488d-4a50-b890-0f0a3261008a'
    Author               = 'Autotouch AI'
    CompanyName          = 'Autotouch AI'
    Copyright            = '(c) 2026 Autotouch AI. All rights reserved.'
    Description          = 'Official PowerShell module for the Autotouch AI REST API. Manage B2B leads, contact channels, and companies from Windows PowerShell 5.1 and PowerShell 7+.'
    PowerShellVersion    = '5.1'

    FunctionsToExport    = @(
        'Connect-Autotouch'
        'Test-AutotouchAuth'
        'New-AutotouchLead'
        'Get-AutotouchLead'
        'Update-AutotouchLead'
        'Add-AutotouchLeadContactChannel'
        'Find-AutotouchLeads'
        'Remove-AutotouchLeads'
        'New-AutotouchCompany'
        'Get-AutotouchCompany'
        'Update-AutotouchCompany'
        'Find-AutotouchCompanies'
        'Remove-AutotouchCompanies'
    )

    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags         = @('Autotouch', 'Sales', 'Outbound', 'B2B', 'CRM', 'Prospecting', 'API', 'SDK')
            LicenseUri   = 'https://github.com/Autotouch-AI/autotouch-powershell/blob/main/LICENSE'
            ProjectUri   = 'https://www.autotouch.ai'
            ReleaseNotes = 'Initial 0.1.0 release with authentication checks and full lead, contact-channel, and company CRUD, query, and batch deletion cmdlets.'
        }
    }
}
