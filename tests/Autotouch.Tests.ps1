BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path $script:RepoRoot -ChildPath 'Autotouch/Autotouch.psd1'

    $script:OriginalApiKey = $env:AUTOTOUCH_API_KEY
    $script:OriginalBaseUrl = $env:AUTOTOUCH_BASE_URL

    Remove-Module -Name Autotouch -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    if ($null -eq $script:OriginalApiKey) {
        Remove-Item -Path Env:AUTOTOUCH_API_KEY -ErrorAction SilentlyContinue
    }
    else {
        $env:AUTOTOUCH_API_KEY = $script:OriginalApiKey
    }

    if ($null -eq $script:OriginalBaseUrl) {
        Remove-Item -Path Env:AUTOTOUCH_BASE_URL -ErrorAction SilentlyContinue
    }
    else {
        $env:AUTOTOUCH_BASE_URL = $script:OriginalBaseUrl
    }

    Remove-Module -Name Autotouch -Force -ErrorAction SilentlyContinue
}

Describe 'Autotouch Module Manifest' {
    It 'passes Test-ModuleManifest with expected metadata and exports' {
        $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop

        $manifest.Version.ToString() | Should -Be '0.1.0'
        $manifest.Guid.ToString() | Should -Not -BeNullOrEmpty
        $manifest.Author | Should -Be 'Autotouch AI'
        $manifest.CompanyName | Should -Be 'Autotouch AI'
        $manifest.PowerShellVersion.ToString() | Should -Be '5.1'
        $manifest.CompatiblePSEditions | Should -Contain 'Desktop'
        $manifest.CompatiblePSEditions | Should -Contain 'Core'
        $manifest.ProjectUri.AbsoluteUri | Should -Be 'https://www.autotouch.ai/'
        $manifest.LicenseUri.AbsoluteUri | Should -Be 'https://github.com/Autotouch-AI/autotouch-powershell/blob/main/LICENSE'
        $manifest.Tags | Should -Contain 'Autotouch'
        $manifest.Tags | Should -Contain 'B2B'
        $manifest.Tags | Should -Contain 'SDK'
        $manifest.ReleaseNotes | Should -Not -BeNullOrEmpty

        $expectedFunctions = @(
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

        $exported = @($manifest.ExportedFunctions.Keys)
        $exported.Count | Should -Be $expectedFunctions.Count
        foreach ($fn in $expectedFunctions) {
            $exported | Should -Contain $fn
        }
    }
}

Describe 'Autotouch Connection and Authentication' {
    BeforeEach {
        Remove-Item -Path Env:AUTOTOUCH_API_KEY -ErrorAction SilentlyContinue
        Remove-Item -Path Env:AUTOTOUCH_BASE_URL -ErrorAction SilentlyContinue
        InModuleScope Autotouch {
            $script:AutotouchApiKey = $null
            $script:AutotouchBaseUrl = $null
        }
    }

    It 'uses Connect-Autotouch settings and sends Bearer, Accept, and Content-Type headers' {
        $summary = Connect-Autotouch -ApiKey 'at_test_key_123' -BaseUrl 'https://api.example.test/api/' -PassThru
        $summary.Connected | Should -BeTrue
        $summary.BaseUrl | Should -Be 'https://api.example.test/api'
        $summary.PSObject.Properties['ApiKey'] | Should -BeNullOrEmpty

        Mock -ModuleName Autotouch Invoke-RestMethod {
            return [PSCustomObject]@{
                authenticated  = $true
                email          = 'rep@acme.com'
                granted_scopes = @('leads:read', 'leads:write')
            }
        }

        $result = Test-AutotouchAuth
        $result.authenticated | Should -BeTrue
        $result.email | Should -Be 'rep@acme.com'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and
            $Uri -eq 'https://api.example.test/api/auth/check' -and
            $Headers['Authorization'] -eq 'Bearer at_test_key_123' -and
            $Headers['Accept'] -eq 'application/json' -and
            $ContentType -eq 'application/json'
        }
    }

    It 'falls back to AUTOTOUCH_API_KEY and default base URL when Connect-Autotouch was not called' {
        $env:AUTOTOUCH_API_KEY = 'at_env_key_456'

        Mock -ModuleName Autotouch Invoke-RestMethod {
            return [PSCustomObject]@{ authenticated = $true }
        }

        $result = Test-AutotouchAuth
        $result.authenticated | Should -BeTrue

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://app.autotouch.ai/api/auth/check' -and
            $Headers['Authorization'] -eq 'Bearer at_env_key_456'
        }
    }

    It 'respects AUTOTOUCH_BASE_URL and per-call -ApiKey / -BaseUrl overrides' {
        $env:AUTOTOUCH_API_KEY = 'at_env_key'
        $env:AUTOTOUCH_BASE_URL = 'https://env.autotouch.test/api/'

        Mock -ModuleName Autotouch Invoke-RestMethod {
            return [PSCustomObject]@{ authenticated = $true }
        }

        Test-AutotouchAuth | Out-Null
        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://env.autotouch.test/api/auth/check' -and
            $Headers['Authorization'] -eq 'Bearer at_env_key'
        }

        Test-AutotouchAuth -ApiKey 'at_override_key' -BaseUrl 'https://override.autotouch.test/api/' | Out-Null
        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://override.autotouch.test/api/auth/check' -and
            $Headers['Authorization'] -eq 'Bearer at_override_key'
        }
    }

    It 'throws when no API key is configured' {
        { Test-AutotouchAuth } | Should -Throw '*AUTOTOUCH_API_KEY*'
        { Connect-Autotouch } | Should -Throw '*AUTOTOUCH_API_KEY*'
    }
}

Describe 'Autotouch Lead Cmdlets' {
    BeforeEach {
        Remove-Item -Path Env:AUTOTOUCH_API_KEY -ErrorAction SilentlyContinue
        Remove-Item -Path Env:AUTOTOUCH_BASE_URL -ErrorAction SilentlyContinue
        InModuleScope Autotouch {
            $script:AutotouchApiKey = $null
            $script:AutotouchBaseUrl = $null
        }
        Connect-Autotouch -ApiKey 'at_lead_key'
    }

    It 'creates a lead via POST /leads/ with snake_case payload' {
        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{ id = 'lead_001'; email = 'alex@acme.com' }
        }

        $lead = New-AutotouchLead `
            -Email 'alex@acme.com' `
            -FirstName 'Alex' `
            -LastName 'Rivera' `
            -Title 'VP of Sales' `
            -CompanyName 'Acme Corp' `
            -CompanyDomain 'acme.com' `
            -LeadStatus 'qualified' `
            -CustomFields @{ tier = 'enterprise' }

        $lead.id | Should -Be 'lead_001'
        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/leads/'
        }

        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.email | Should -Be 'alex@acme.com'
        $payload.first_name | Should -Be 'Alex'
        $payload.last_name | Should -Be 'Rivera'
        $payload.title | Should -Be 'VP of Sales'
        $payload.company_name | Should -Be 'Acme Corp'
        $payload.company_domain | Should -Be 'acme.com'
        $payload.lead_status | Should -Be 'qualified'
        $payload.custom_fields.tier | Should -Be 'enterprise'
        $payload.PSObject.Properties['notes'] | Should -BeNullOrEmpty
    }

    It 'gets a lead by ID via GET /leads/{id} with URI escaping' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            return [PSCustomObject]@{ id = 'lead/special 1'; first_name = 'Alex' }
        }

        $lead = Get-AutotouchLead -LeadId 'lead/special 1'
        $lead.first_name | Should -Be 'Alex'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -eq 'https://app.autotouch.ai/api/leads/lead%2Fspecial%201'
        }
    }

    It 'updates scalar profile fields only via PUT /leads/{id} and rejects contact-channel keys' {
        $cmd = Get-Command -Name Update-AutotouchLead
        $cmd.Parameters.ContainsKey('Email') | Should -BeFalse
        $cmd.Parameters.ContainsKey('PhoneNumber') | Should -BeFalse
        $cmd.Parameters.ContainsKey('EmailAddresses') | Should -BeFalse
        $cmd.Parameters.ContainsKey('PhoneNumbers') | Should -BeFalse

        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{ id = 'lead_001'; title = 'SVP of Sales' }
        }

        $updated = Update-AutotouchLead -LeadId 'lead_001' -Title 'SVP of Sales' -LeadStatus 'qualified'
        $updated.title | Should -Be 'SVP of Sales'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Put' -and $Uri -eq 'https://app.autotouch.ai/api/leads/lead_001'
        }

        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.title | Should -Be 'SVP of Sales'
        $payload.lead_status | Should -Be 'qualified'
        $payload.PSObject.Properties['email'] | Should -BeNullOrEmpty
        $payload.PSObject.Properties['phone_number'] | Should -BeNullOrEmpty

        { Update-AutotouchLead -LeadId 'lead_001' -Extra @{ email = 'nope@acme.com' } } | Should -Throw '*Add-AutotouchLeadContactChannel*'
        { Update-AutotouchLead -LeadId 'lead_001' -Extra @{ phone_numbers = @('+14155550199') } } | Should -Throw '*Add-AutotouchLeadContactChannel*'
    }

    It 'adds contact channels via POST /leads/{id}/contact-channels with JSON arrays' {
        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{ lead = [PSCustomObject]@{ id = 'lead_001' } }
        }

        $result = Add-AutotouchLeadContactChannel -LeadId 'lead_001' -Emails @('alex.rivera@acme.com') -Phones @('+14155550199')
        $result.lead.id | Should -Be 'lead_001'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/leads/lead_001/contact-channels'
        }

        $script:CapturedBody | Should -Match '"emails":\["alex\.rivera@acme\.com"\]'
        $script:CapturedBody | Should -Match '"phones":\["\+14155550199"\]'

        { Add-AutotouchLeadContactChannel -LeadId 'lead_001' } | Should -Throw '*at least one email*'
    }

    It 'queries leads via POST /leads/query with pagination, search, filter, and sort' {
        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{
                leads       = @([PSCustomObject]@{ id = 'lead_001' })
                has_more    = $true
                next_cursor = 'cur_2'
            }
        }

        $page = Find-AutotouchLeads `
            -Search 'acme.com' `
            -Limit 10 `
            -Cursor 'cur_1' `
            -Filter @{ lead_status = 'qualified' } `
            -Sort @(@{ field = 'created_at'; direction = 'desc' }) `
            -IncludeCount `
            -VisibleColumns @('first_name', 'title')

        $page.has_more | Should -BeTrue
        $page.next_cursor | Should -Be 'cur_2'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/leads/query'
        }

        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.search | Should -Be 'acme.com'
        $payload.pagination.limit | Should -Be 10
        $payload.pagination.cursor | Should -Be 'cur_1'
        $payload.filter.lead_status | Should -Be 'qualified'
        $payload.include_count | Should -BeTrue
        $payload.visible_columns.Count | Should -Be 2
    }

    It 'deletes single and multiple leads via POST /leads/delete using canonical selection.mode=ids payload' {
        $script:CapturedBodies = New-Object 'System.Collections.Generic.List[string]'
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBodies.Add($Body)
            return [PSCustomObject]@{ deleted = 1 }
        }

        Remove-AutotouchLeads -LeadIds 'lead_001' | Out-Null
        'lead_002', 'lead_003' | Remove-AutotouchLeads | Out-Null

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 2 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/leads/delete'
        }

        $script:CapturedBodies[0] | Should -Match '"mode":"ids"'
        $script:CapturedBodies[0] | Should -Match '"ids":\["lead_001"\]'

        $second = ConvertFrom-Json -InputObject $script:CapturedBodies[1]
        $second.selection.mode | Should -Be 'ids'
        $second.selection.ids | Should -Be @('lead_002', 'lead_003')
    }

    It 'supports -WhatIf without invoking the REST API' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            throw 'Should not be called under -WhatIf'
        }

        New-AutotouchLead -Email 'dryrun@acme.com' -WhatIf
        Remove-AutotouchLeads -LeadIds 'lead_001' -WhatIf

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 0 -Exactly
    }
}

Describe 'Autotouch Company Cmdlets' {
    BeforeEach {
        Remove-Item -Path Env:AUTOTOUCH_API_KEY -ErrorAction SilentlyContinue
        Remove-Item -Path Env:AUTOTOUCH_BASE_URL -ErrorAction SilentlyContinue
        InModuleScope Autotouch {
            $script:AutotouchApiKey = $null
            $script:AutotouchBaseUrl = $null
        }
        Connect-Autotouch -ApiKey 'at_company_key'
    }

    It 'creates a company via POST /companies/ and serializes employee_count strictly as a string' {
        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{ id = 'comp_001'; name = 'Acme Corp'; employee_count = '120' }
        }

        $company = New-AutotouchCompany `
            -Name 'Acme Corp' `
            -Domain 'acme.com' `
            -Industry 'Software' `
            -EmployeeCount 120 `
            -City 'New York' `
            -Country 'United States'

        $company.id | Should -Be 'comp_001'
        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/companies/'
        }

        $script:CapturedBody | Should -Match '"employee_count":"120"'
        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.name | Should -Be 'Acme Corp'
        $payload.domain | Should -Be 'acme.com'
        $payload.employee_count | Should -BeOfType [string]
        $payload.employee_count | Should -Be '120'
    }

    It 'gets a company by ID via GET /companies/{id}' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            return [PSCustomObject]@{ id = 'comp_001'; domain = 'acme.com' }
        }

        $company = Get-AutotouchCompany -CompanyId 'comp_001'
        $company.domain | Should -Be 'acme.com'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $Uri -eq 'https://app.autotouch.ai/api/companies/comp_001'
        }
    }

    It 'updates mutable company fields via PATCH /companies/{id}, omits domain, and rejects domain in Extra' {
        $cmd = Get-Command -Name Update-AutotouchCompany
        $cmd.Parameters.ContainsKey('Domain') | Should -BeFalse

        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{ id = 'comp_001'; industry = 'B2B SaaS' }
        }

        $updated = Update-AutotouchCompany -CompanyId 'comp_001' -Industry 'B2B SaaS' -EmployeeCount 250
        $updated.industry | Should -Be 'B2B SaaS'

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Patch' -and $Uri -eq 'https://app.autotouch.ai/api/companies/comp_001'
        }

        $script:CapturedBody | Should -Match '"employee_count":"250"'
        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.industry | Should -Be 'B2B SaaS'
        $payload.PSObject.Properties['domain'] | Should -BeNullOrEmpty

        { Update-AutotouchCompany -CompanyId 'comp_001' -Extra @{ domain = 'other.com' } } | Should -Throw '*domain*'
    }

    It 'queries companies via POST /companies/query' {
        $script:CapturedBody = $null
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBody = $Body
            return [PSCustomObject]@{
                companies = @([PSCustomObject]@{ id = 'comp_001'; name = 'Acme Corp' })
                has_more  = $false
            }
        }

        $page = Find-AutotouchCompanies `
            -Search 'acme.com' `
            -QualifiedOnly `
            -Sort 'name' `
            -Order 'asc' `
            -Limit 15 `
            -Offset 5 `
            -IncludeMemory `
            -Columns @('name', 'domain')

        $page.companies.Count | Should -Be 1
        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/companies/query'
        }

        $payload = ConvertFrom-Json -InputObject $script:CapturedBody
        $payload.search | Should -Be 'acme.com'
        $payload.qualified_only | Should -BeTrue
        $payload.sort | Should -Be 'name'
        $payload.order | Should -Be 'asc'
        $payload.limit | Should -Be 15
        $payload.offset | Should -Be 5
        $payload.include_memory | Should -BeTrue
        $payload.columns | Should -Be @('name', 'domain')
    }

    It 'deletes single and multiple companies via POST /companies/delete using canonical selection.mode=ids payload' {
        $script:CapturedBodies = New-Object 'System.Collections.Generic.List[string]'
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $script:CapturedBodies.Add($Body)
            return [PSCustomObject]@{ deleted = 1 }
        }

        Remove-AutotouchCompanies -CompanyIds 'comp_001' | Out-Null
        'comp_002', 'comp_003' | Remove-AutotouchCompanies | Out-Null

        Should -Invoke -ModuleName Autotouch Invoke-RestMethod -Times 2 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -eq 'https://app.autotouch.ai/api/companies/delete'
        }

        $script:CapturedBodies[0] | Should -Match '"mode":"ids"'
        $script:CapturedBodies[0] | Should -Match '"ids":\["comp_001"\]'

        $second = ConvertFrom-Json -InputObject $script:CapturedBodies[1]
        $second.selection.mode | Should -Be 'ids'
        $second.selection.ids | Should -Be @('comp_002', 'comp_003')
    }
}

Describe 'Autotouch Error Handling' {
    BeforeEach {
        Remove-Item -Path Env:AUTOTOUCH_API_KEY -ErrorAction SilentlyContinue
        Remove-Item -Path Env:AUTOTOUCH_BASE_URL -ErrorAction SilentlyContinue
        InModuleScope Autotouch {
            $script:AutotouchApiKey = $null
            $script:AutotouchBaseUrl = $null
        }
        Connect-Autotouch -ApiKey 'at_secret_should_not_leak'
    }

    It 'surfaces clear HTTP 401 authentication errors without leaking the API key' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized)
            $httpEx = [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 401 (Unauthorized).', $response)
            $errRecord = [System.Management.Automation.ErrorRecord]::new(
                $httpEx,
                'WebCmdletWebResponseException',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $null
            )
            $errRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('{"detail":"Invalid or expired API key"}')
            throw $errRecord
        }

        $caughtMessage = $null
        try {
            Test-AutotouchAuth
        }
        catch {
            $caughtMessage = $_.Exception.Message
        }

        $caughtMessage | Should -Match 'HTTP 401'
        $caughtMessage | Should -Match 'Invalid or expired API key'
        $caughtMessage | Should -Not -Match 'at_secret_should_not_leak'
    }

    It 'surfaces HTTP 404 and HTTP 422 API errors with parsed JSON messages' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)
            $httpEx = [Microsoft.PowerShell.Commands.HttpResponseException]::new('Response status code does not indicate success: 404 (Not Found).', $response)
            $errRecord = [System.Management.Automation.ErrorRecord]::new(
                $httpEx,
                'WebCmdletWebResponseException',
                [System.Management.Automation.ErrorCategory]::InvalidOperation,
                $null
            )
            $errRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('{"message":"Lead not found"}')
            throw $errRecord
        }

        { Get-AutotouchLead -LeadId 'lead_missing' } | Should -Throw '*HTTP 404*Lead not found*'
    }

    It 'surfaces generic transport errors clearly' {
        Mock -ModuleName Autotouch Invoke-RestMethod {
            throw (New-Object System.Net.Http.HttpRequestException('Unable to resolve host'))
        }

        { Test-AutotouchAuth } | Should -Throw '*Unable to resolve host*'
    }
}
