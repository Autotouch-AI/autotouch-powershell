# Autotouch PowerShell Module

[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/Autotouch.svg)](https://www.powershellgallery.com/packages/Autotouch)
[![CI](https://github.com/Autotouch-AI/autotouch-powershell/actions/workflows/ci.yml/badge.svg)](https://github.com/Autotouch-AI/autotouch-powershell/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/Autotouch-AI/autotouch-powershell/blob/main/LICENSE)

Official PowerShell module for [Autotouch AI](https://www.autotouch.ai).

Autotouch is an outbound harness for B2B sales teams: one tool to find your best leads and run multichannel outreach across email, phone calls, and LinkedIn, with a parallel dialer (up to 6 lines at once) and a unified inbox. AI agents research accounts, find verified work emails and mobile numbers, build lists, and draft sequences. Reps approve every email and message before it goes out.

- **Zero external dependencies** — built directly on `Invoke-RestMethod` and `ConvertTo-Json`.
- **Cross-platform** — supports Windows PowerShell 5.1 (`Desktop`) and PowerShell 7+ (`Core`) on Windows, macOS, and Linux.
- **Idiomatic PowerShell** — pipeline support, `-WhatIf`/`-Confirm` on write and delete cmdlets, and full comment-based help (`Get-Help`).

## Installation

Install the `Autotouch` module from the PowerShell Gallery:

```powershell
Install-Module -Name Autotouch -Scope CurrentUser
```

Import the module into your session:

```powershell
Import-Module Autotouch
```

## Authentication

Generate a scoped Developer API Key in [Autotouch](https://app.autotouch.ai) (**Settings -> Developer API Keys**). See the [Autotouch API Documentation](https://www.autotouch.ai/docs/api) for required scopes such as `leads:read`, `leads:write`, `companies:read`, and `companies:write`.

Set `AUTOTOUCH_API_KEY` in your environment, or configure module-scoped credentials with `Connect-Autotouch`:

```powershell
$env:AUTOTOUCH_API_KEY = "your-api-key"

# Verify your credentials and inspect granted scopes
Test-AutotouchAuth
```

Or connect explicitly (with an optional custom `-BaseUrl`; default is `https://app.autotouch.ai/api`, also overridable via `$env:AUTOTOUCH_BASE_URL`):

```powershell
Connect-Autotouch -ApiKey "your-api-key" -BaseUrl "https://app.autotouch.ai/api"
Test-AutotouchAuth
```

Every cmdlet also accepts per-call `-ApiKey` and `-BaseUrl` overrides.

## Quickstart

### Leads

```powershell
Import-Module Autotouch
Connect-Autotouch -ApiKey $env:AUTOTOUCH_API_KEY

# Create a lead (POST /leads/)
$lead = New-AutotouchLead `
    -Email "alex@acme.com" `
    -FirstName "Alex" `
    -LastName "Rivera" `
    -Title "VP of Sales" `
    -CompanyName "Acme Corp" `
    -CompanyDomain "acme.com" `
    -LeadStatus "qualified"

# Retrieve a lead by ID (GET /leads/{id})
$fetched = Get-AutotouchLead -LeadId $lead.id

# Update scalar profile fields (PUT /leads/{id})
$updated = Update-AutotouchLead -LeadId $lead.id -Title "SVP of Sales"

# Merge additional email or phone contact channels (POST /leads/{id}/contact-channels)
Add-AutotouchLeadContactChannel `
    -LeadId $lead.id `
    -Emails @("alex.rivera@acme.com") `
    -Phones @("+14155550199")

# Query leads (POST /leads/query)
$page = Find-AutotouchLeads -Search "acme.com" -Limit 25
$page.leads | Format-Table id, first_name, last_name, title

# Delete one or more leads (POST /leads/delete)
Remove-AutotouchLeads -LeadIds $lead.id
# Or via the pipeline:
"lead_123", "lead_456" | Remove-AutotouchLeads
```

### Companies

```powershell
Import-Module Autotouch
Connect-Autotouch -ApiKey $env:AUTOTOUCH_API_KEY

# Create a company (POST /companies/; employee_count is sent as a string)
$company = New-AutotouchCompany `
    -Name "Acme Corp" `
    -Domain "acme.com" `
    -Industry "Software" `
    -EmployeeCount "120" `
    -City "New York" `
    -Country "United States"

# Retrieve a company by ID (GET /companies/{id})
$fetched = Get-AutotouchCompany -CompanyId $company.id

# Update mutable company fields (PATCH /companies/{id}; domain is immutable and omitted)
$updated = Update-AutotouchCompany -CompanyId $company.id -Industry "B2B SaaS"

# Query companies (POST /companies/query)
$page = Find-AutotouchCompanies -Search "acme.com" -Limit 25
$page.companies | Format-Table id, name, domain, industry

# Delete one or more companies (POST /companies/delete)
Remove-AutotouchCompanies -CompanyIds $company.id
```

### Error Handling

Non-2xx API responses throw a terminating exception containing the HTTP status code and parsed API error detail without exposing your API key:

```powershell
try {
    Test-AutotouchAuth
}
catch {
    Write-Error "Autotouch call failed: $($_.Exception.Message)"
}
```

## Cmdlet Reference

| Cmdlet | HTTP Endpoint | Description |
| --- | --- | --- |
| `Connect-Autotouch` | Local configuration | Set module-scoped API key and base URL |
| `Test-AutotouchAuth` | `GET /auth/check` | Verify credentials and inspect granted scopes |
| `New-AutotouchLead` | `POST /leads/` | Create a lead |
| `Get-AutotouchLead` | `GET /leads/{id}` | Retrieve a lead by ID |
| `Update-AutotouchLead` | `PUT /leads/{id}` | Update a lead's scalar profile fields |
| `Add-AutotouchLeadContactChannel` | `POST /leads/{id}/contact-channels` | Merge email or phone contact channels onto a lead |
| `Find-AutotouchLeads` | `POST /leads/query` | Search, filter, and paginate leads |
| `Remove-AutotouchLeads` | `POST /leads/delete` | Delete one or more leads by ID |
| `New-AutotouchCompany` | `POST /companies/` | Create a company (`employee_count` serialized as string) |
| `Get-AutotouchCompany` | `GET /companies/{id}` | Retrieve a company by ID |
| `Update-AutotouchCompany` | `PATCH /companies/{id}` | Update mutable company fields (`domain` omitted) |
| `Find-AutotouchCompanies` | `POST /companies/query` | Search, filter, and paginate companies |
| `Remove-AutotouchCompanies` | `POST /companies/delete` | Delete one or more companies by ID |

Run `Get-Help <CmdletName> -Full` in PowerShell for detailed parameter documentation and examples.

## Related Resources

- [Autotouch AI](https://www.autotouch.ai)
- [Autotouch API Documentation](https://www.autotouch.ai/docs/api)
- [REST API Quickstart](https://www.autotouch.ai/docs/api/quickstart)
- [Autotouch App](https://app.autotouch.ai)

## License

MIT — see [LICENSE](https://github.com/Autotouch-AI/autotouch-powershell/blob/main/LICENSE).
