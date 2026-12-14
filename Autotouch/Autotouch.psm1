$script:AutotouchDefaultBaseUrl = 'https://app.autotouch.ai/api'
$script:AutotouchApiKey = $null
$script:AutotouchBaseUrl = $null

function Resolve-AutotouchConfig {
    [CmdletBinding()]
    param(
        [string]$ApiKey,
        [string]$BaseUrl
    )

    $resolvedApiKey = $null
    if (-not [string]::IsNullOrWhiteSpace($ApiKey)) {
        $resolvedApiKey = $ApiKey.Trim()
    }
    elseif (-not [string]::IsNullOrWhiteSpace($script:AutotouchApiKey)) {
        $resolvedApiKey = $script:AutotouchApiKey.Trim()
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:AUTOTOUCH_API_KEY)) {
        $resolvedApiKey = $env:AUTOTOUCH_API_KEY.Trim()
    }

    if ([string]::IsNullOrWhiteSpace($resolvedApiKey)) {
        throw (New-Object System.UnauthorizedAccessException(
                "Autotouch API key is required. Run Connect-Autotouch -ApiKey '<key>', pass -ApiKey, or set the AUTOTOUCH_API_KEY environment variable."
            ))
    }

    $resolvedBaseUrl = $script:AutotouchDefaultBaseUrl
    if (-not [string]::IsNullOrWhiteSpace($BaseUrl)) {
        $resolvedBaseUrl = $BaseUrl.Trim()
    }
    elseif (-not [string]::IsNullOrWhiteSpace($script:AutotouchBaseUrl)) {
        $resolvedBaseUrl = $script:AutotouchBaseUrl.Trim()
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:AUTOTOUCH_BASE_URL)) {
        $resolvedBaseUrl = $env:AUTOTOUCH_BASE_URL.Trim()
    }

    $resolvedBaseUrl = $resolvedBaseUrl.TrimEnd('/')
    if ([string]::IsNullOrWhiteSpace($resolvedBaseUrl)) {
        throw (New-Object System.ArgumentException('BaseUrl must not be empty.', 'BaseUrl'))
    }

    return @{
        ApiKey  = $resolvedApiKey
        BaseUrl = $resolvedBaseUrl
    }
}

function ConvertTo-AutotouchNonEmptyId {
    [CmdletBinding()]
    param(
        [string]$Value,
        [string]$ParameterName
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw (New-Object System.ArgumentException("$ParameterName must be a non-empty string.", $ParameterName))
    }

    return $Value.Trim()
}

function ConvertTo-AutotouchIdList {
    [CmdletBinding()]
    param(
        [string[]]$Values,
        [string]$ParameterName
    )

    $cleaned = New-Object 'System.Collections.Generic.List[string]'
    if ($null -ne $Values) {
        foreach ($item in $Values) {
            if (-not [string]::IsNullOrWhiteSpace($item)) {
                $cleaned.Add($item.Trim())
            }
        }
    }

    if ($cleaned.Count -eq 0) {
        throw (New-Object System.ArgumentException("$ParameterName must contain at least one non-empty ID.", $ParameterName))
    }

    return [string[]]@($cleaned.ToArray())
}

function Add-AutotouchNonEmptyField {
    [CmdletBinding()]
    param(
        [hashtable]$Target,
        [string]$Key,
        [string]$Value
    )

    if (-not [string]::IsNullOrEmpty($Value)) {
        $Target[$Key] = $Value
    }
}

function Merge-AutotouchExtraField {
    [CmdletBinding()]
    param(
        [hashtable]$Target,
        [hashtable]$Extra,
        [string[]]$DisallowedKeys,
        [string]$DisallowedMessage
    )

    if ($null -eq $Extra) {
        return
    }

    foreach ($key in $Extra.Keys) {
        $keyString = [string]$key
        if ($null -ne $DisallowedKeys -and $DisallowedKeys -contains $keyString.ToLowerInvariant()) {
            throw (New-Object System.ArgumentException(
                    "Field '$keyString' is not allowed here. $DisallowedMessage",
                    'Extra'
                ))
        }

        $value = $Extra[$key]
        if ($null -ne $value) {
            $Target[$keyString] = $value
        }
    }
}

function Format-AutotouchError {
    [CmdletBinding()]
    param(
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $exception = $ErrorRecord.Exception
    $statusCode = 0

    if ($null -ne $exception -and $null -ne $exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) {
        $response = $exception.Response
        if ($null -ne $response.PSObject.Properties['StatusCode'] -and $null -ne $response.StatusCode) {
            try {
                $statusCode = [int]$response.StatusCode
            }
            catch {
                $statusCode = 0
            }
        }
    }

    $rawBody = $null
    if ($null -ne $ErrorRecord.ErrorDetails -and -not [string]::IsNullOrWhiteSpace($ErrorRecord.ErrorDetails.Message)) {
        $rawBody = $ErrorRecord.ErrorDetails.Message.Trim()
    }
    elseif ($null -ne $exception -and $null -ne $exception.PSObject.Properties['Response'] -and $null -ne $exception.Response) {
        $response = $exception.Response
        if ($null -ne $response.PSObject.Methods['GetResponseStream']) {
            try {
                $stream = $response.GetResponseStream()
                if ($null -ne $stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    try {
                        $rawBody = $reader.ReadToEnd()
                    }
                    finally {
                        $reader.Dispose()
                    }
                }
            }
            catch {
                $rawBody = $null
            }
        }
    }

    $detail = $null
    if (-not [string]::IsNullOrWhiteSpace($rawBody)) {
        try {
            $parsed = ConvertFrom-Json -InputObject $rawBody -ErrorAction Stop
            if ($null -ne $parsed) {
                if ($null -ne $parsed.PSObject.Properties['detail'] -and -not [string]::IsNullOrWhiteSpace([string]$parsed.detail)) {
                    $detail = [string]$parsed.detail
                }
                elseif ($null -ne $parsed.PSObject.Properties['message'] -and -not [string]::IsNullOrWhiteSpace([string]$parsed.message)) {
                    $detail = [string]$parsed.message
                }
                elseif ($null -ne $parsed.PSObject.Properties['error'] -and -not [string]::IsNullOrWhiteSpace([string]$parsed.error)) {
                    $detail = [string]$parsed.error
                }
            }
        }
        catch {
            $detail = $rawBody
        }

        if ([string]::IsNullOrWhiteSpace($detail)) {
            $detail = $rawBody
        }
    }

    if ([string]::IsNullOrWhiteSpace($detail) -and $null -ne $exception) {
        $detail = $exception.Message
    }

    if ($statusCode -eq 401) {
        return "Autotouch API authentication failed (HTTP 401): $detail"
    }

    if ($statusCode -gt 0) {
        return "Autotouch API request failed (HTTP $statusCode): $detail"
    }

    return "Autotouch API request failed: $detail"
}

function Invoke-AutotouchRequest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Get', 'Post', 'Put', 'Patch', 'Delete')]
        [string]$Method,

        [Parameter(Mandatory = $true)]
        [string]$Path,

        [object]$Body,

        [string]$ApiKey,

        [string]$BaseUrl
    )

    $config = Resolve-AutotouchConfig -ApiKey $ApiKey -BaseUrl $BaseUrl
    $uri = '{0}{1}' -f $config.BaseUrl, $Path

    $headers = @{
        'Authorization' = ('Bearer {0}' -f $config.ApiKey)
        'Accept'        = 'application/json'
    }

    $invokeParams = @{
        Uri         = $uri
        Method      = $Method
        Headers     = $headers
        ContentType = 'application/json'
        ErrorAction = 'Stop'
    }

    if ($null -ne $Body) {
        $invokeParams['Body'] = ConvertTo-Json -InputObject $Body -Depth 10 -Compress
    }

    Write-Verbose ("Autotouch API {0} {1}" -f $Method.ToUpperInvariant(), $uri)

    try {
        return Invoke-RestMethod @invokeParams
    }
    catch {
        $message = Format-AutotouchError -ErrorRecord $_
        throw (New-Object System.InvalidOperationException($message, $_.Exception))
    }
}

function Connect-Autotouch {
    <#
    .SYNOPSIS
        Configures the module-scoped Autotouch API key and base URL for subsequent cmdlet calls.

    .DESCRIPTION
        Stores the Autotouch Developer API key and optional base URL in module scope so that
        subsequent Autotouch cmdlets authenticate automatically. When -ApiKey is omitted, the
        AUTOTOUCH_API_KEY environment variable is used. When -BaseUrl is omitted, the
        AUTOTOUCH_BASE_URL environment variable or https://app.autotouch.ai/api is used.

    .PARAMETER ApiKey
        Scoped Autotouch Developer API key. Defaults to $env:AUTOTOUCH_API_KEY when omitted.

    .PARAMETER BaseUrl
        Autotouch REST API base URL. Defaults to $env:AUTOTOUCH_BASE_URL or https://app.autotouch.ai/api.

    .PARAMETER PassThru
        Returns a connection summary object containing BaseUrl and Connected status. The raw API key is never returned.

    .EXAMPLE
        Connect-Autotouch -ApiKey $env:AUTOTOUCH_API_KEY

    .EXAMPLE
        Connect-Autotouch -ApiKey 'at_live_example' -BaseUrl 'https://app.autotouch.ai/api' -PassThru

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [string]$ApiKey,

        [Parameter(Position = 1)]
        [string]$BaseUrl,

        [switch]$PassThru
    )

    $resolvedKey = $null
    if (-not [string]::IsNullOrWhiteSpace($ApiKey)) {
        $resolvedKey = $ApiKey.Trim()
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:AUTOTOUCH_API_KEY)) {
        $resolvedKey = $env:AUTOTOUCH_API_KEY.Trim()
    }

    if ([string]::IsNullOrWhiteSpace($resolvedKey)) {
        throw (New-Object System.ArgumentException(
                "ApiKey is required. Provide -ApiKey or set the AUTOTOUCH_API_KEY environment variable.",
                'ApiKey'
            ))
    }

    $script:AutotouchApiKey = $resolvedKey

    if (-not [string]::IsNullOrWhiteSpace($BaseUrl)) {
        $script:AutotouchBaseUrl = $BaseUrl.Trim().TrimEnd('/')
    }
    else {
        $script:AutotouchBaseUrl = $null
    }

    $effectiveBaseUrl = if (-not [string]::IsNullOrWhiteSpace($script:AutotouchBaseUrl)) {
        $script:AutotouchBaseUrl
    }
    elseif (-not [string]::IsNullOrWhiteSpace($env:AUTOTOUCH_BASE_URL)) {
        $env:AUTOTOUCH_BASE_URL.Trim().TrimEnd('/')
    }
    else {
        $script:AutotouchDefaultBaseUrl
    }

    Write-Verbose ("Connected Autotouch module to {0}" -f $effectiveBaseUrl)

    if ($PassThru) {
        return [PSCustomObject]@{
            BaseUrl   = $effectiveBaseUrl
            Connected = $true
        }
    }
}

function Test-AutotouchAuth {
    <#
    .SYNOPSIS
        Verifies Autotouch API credentials and inspects granted scopes.

    .DESCRIPTION
        Calls GET /auth/check against the Autotouch REST API to verify the configured Bearer token
        and inspect the authenticated account and granted API scopes.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Test-AutotouchAuth

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding()]
    param(
        [string]$ApiKey,
        [string]$BaseUrl
    )

    return Invoke-AutotouchRequest -Method Get -Path '/auth/check' -ApiKey $ApiKey -BaseUrl $BaseUrl
}

function New-AutotouchLead {
    <#
    .SYNOPSIS
        Creates a new lead in Autotouch.

    .DESCRIPTION
        Calls POST /leads/ to create a new lead record with optional profile fields,
        contact channels, and workspace custom fields.

    .PARAMETER Email
        Primary email address for the lead.

    .PARAMETER FirstName
        Lead first name.

    .PARAMETER LastName
        Lead last name.

    .PARAMETER Title
        Lead job title.

    .PARAMETER CompanyName
        Company name associated with the lead.

    .PARAMETER CompanyDomain
        Company website domain associated with the lead.

    .PARAMETER LinkedInUrl
        Lead LinkedIn profile URL.

    .PARAMETER PhoneNumber
        Lead phone number.

    .PARAMETER PrimaryPhone
        Lead primary phone number.

    .PARAMETER EmailAddresses
        Structured email address entries to attach on creation.

    .PARAMETER PhoneNumbers
        Structured phone number entries to attach on creation.

    .PARAMETER City
        Lead city.

    .PARAMETER State
        Lead state or region.

    .PARAMETER Country
        Lead country.

    .PARAMETER Location
        Lead location summary string.

    .PARAMETER LeadStatus
        Lead status value (for example, 'qualified').

    .PARAMETER Notes
        Free-form notes for the lead.

    .PARAMETER CustomFields
        Hashtable of workspace custom fields to set on the lead.

    .PARAMETER Extra
        Hashtable of additional top-level JSON fields to include in the request body.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        New-AutotouchLead -Email 'alex@acme.com' -FirstName 'Alex' -LastName 'Rivera' -Title 'VP of Sales' -CompanyName 'Acme Corp'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Email,
        [string]$FirstName,
        [string]$LastName,
        [string]$Title,
        [string]$CompanyName,
        [string]$CompanyDomain,
        [string]$LinkedInUrl,
        [string]$PhoneNumber,
        [string]$PrimaryPhone,
        [object[]]$EmailAddresses,
        [object[]]$PhoneNumbers,
        [string]$City,
        [string]$State,
        [string]$Country,
        [string]$Location,
        [string]$LeadStatus,
        [string]$Notes,
        [hashtable]$CustomFields,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    $body = @{}
    Add-AutotouchNonEmptyField -Target $body -Key 'email' -Value $Email
    Add-AutotouchNonEmptyField -Target $body -Key 'first_name' -Value $FirstName
    Add-AutotouchNonEmptyField -Target $body -Key 'last_name' -Value $LastName
    Add-AutotouchNonEmptyField -Target $body -Key 'title' -Value $Title
    Add-AutotouchNonEmptyField -Target $body -Key 'company_name' -Value $CompanyName
    Add-AutotouchNonEmptyField -Target $body -Key 'company_domain' -Value $CompanyDomain
    Add-AutotouchNonEmptyField -Target $body -Key 'linkedin_url' -Value $LinkedInUrl
    Add-AutotouchNonEmptyField -Target $body -Key 'phone_number' -Value $PhoneNumber
    Add-AutotouchNonEmptyField -Target $body -Key 'primary_phone' -Value $PrimaryPhone

    if ($null -ne $EmailAddresses -and $EmailAddresses.Count -gt 0) {
        $body['email_addresses'] = @($EmailAddresses)
    }

    if ($null -ne $PhoneNumbers -and $PhoneNumbers.Count -gt 0) {
        $body['phone_numbers'] = @($PhoneNumbers)
    }

    Add-AutotouchNonEmptyField -Target $body -Key 'city' -Value $City
    Add-AutotouchNonEmptyField -Target $body -Key 'state' -Value $State
    Add-AutotouchNonEmptyField -Target $body -Key 'country' -Value $Country
    Add-AutotouchNonEmptyField -Target $body -Key 'location' -Value $Location
    Add-AutotouchNonEmptyField -Target $body -Key 'lead_status' -Value $LeadStatus
    Add-AutotouchNonEmptyField -Target $body -Key 'notes' -Value $Notes

    if ($null -ne $CustomFields) {
        $body['custom_fields'] = $CustomFields
    }

    Merge-AutotouchExtraField -Target $body -Extra $Extra

    $targetLabel = if (-not [string]::IsNullOrWhiteSpace($Email)) { $Email } else { 'Autotouch lead' }
    if ($PSCmdlet.ShouldProcess($targetLabel, 'Create lead')) {
        return Invoke-AutotouchRequest -Method Post -Path '/leads/' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
    }
}

function Get-AutotouchLead {
    <#
    .SYNOPSIS
        Retrieves a single lead by ID.

    .DESCRIPTION
        Calls GET /leads/{id} to retrieve a lead record from Autotouch.

    .PARAMETER LeadId
        The identifier of the lead to retrieve.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Get-AutotouchLead -LeadId 'lead_123'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id')]
        [ValidateNotNullOrEmpty()]
        [string]$LeadId,

        [string]$ApiKey,
        [string]$BaseUrl
    )

    process {
        $id = ConvertTo-AutotouchNonEmptyId -Value $LeadId -ParameterName 'LeadId'
        $escapedId = [System.Uri]::EscapeDataString($id)
        return Invoke-AutotouchRequest -Method Get -Path "/leads/$escapedId" -ApiKey $ApiKey -BaseUrl $BaseUrl
    }
}

function Update-AutotouchLead {
    <#
    .SYNOPSIS
        Updates scalar profile fields on an existing lead.

    .DESCRIPTION
        Calls PUT /leads/{id} to update scalar profile fields on an existing lead.
        Contact-channel fields (email addresses and phone numbers) are not accepted on PUT;
        use Add-AutotouchLeadContactChannel to merge email addresses or phone numbers onto a lead.

    .PARAMETER LeadId
        The identifier of the lead to update.

    .PARAMETER FirstName
        Updated first name.

    .PARAMETER LastName
        Updated last name.

    .PARAMETER Title
        Updated job title.

    .PARAMETER CompanyName
        Updated company name.

    .PARAMETER CompanyDomain
        Updated company domain.

    .PARAMETER LinkedInUrl
        Updated LinkedIn profile URL.

    .PARAMETER City
        Updated city.

    .PARAMETER State
        Updated state or region.

    .PARAMETER Country
        Updated country.

    .PARAMETER Location
        Updated location summary string.

    .PARAMETER LeadStatus
        Updated lead status.

    .PARAMETER Notes
        Updated notes.

    .PARAMETER Extra
        Hashtable of additional scalar profile fields to include in the PUT body.
        Contact-channel keys are rejected; use Add-AutotouchLeadContactChannel instead.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Update-AutotouchLead -LeadId 'lead_123' -Title 'SVP of Sales' -LeadStatus 'qualified'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id')]
        [ValidateNotNullOrEmpty()]
        [string]$LeadId,

        [string]$FirstName,
        [string]$LastName,
        [string]$Title,
        [string]$CompanyName,
        [string]$CompanyDomain,
        [string]$LinkedInUrl,
        [string]$City,
        [string]$State,
        [string]$Country,
        [string]$Location,
        [string]$LeadStatus,
        [string]$Notes,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    process {
        $id = ConvertTo-AutotouchNonEmptyId -Value $LeadId -ParameterName 'LeadId'

        $body = @{}
        Add-AutotouchNonEmptyField -Target $body -Key 'first_name' -Value $FirstName
        Add-AutotouchNonEmptyField -Target $body -Key 'last_name' -Value $LastName
        Add-AutotouchNonEmptyField -Target $body -Key 'title' -Value $Title
        Add-AutotouchNonEmptyField -Target $body -Key 'company_name' -Value $CompanyName
        Add-AutotouchNonEmptyField -Target $body -Key 'company_domain' -Value $CompanyDomain
        Add-AutotouchNonEmptyField -Target $body -Key 'linkedin_url' -Value $LinkedInUrl
        Add-AutotouchNonEmptyField -Target $body -Key 'city' -Value $City
        Add-AutotouchNonEmptyField -Target $body -Key 'state' -Value $State
        Add-AutotouchNonEmptyField -Target $body -Key 'country' -Value $Country
        Add-AutotouchNonEmptyField -Target $body -Key 'location' -Value $Location
        Add-AutotouchNonEmptyField -Target $body -Key 'lead_status' -Value $LeadStatus
        Add-AutotouchNonEmptyField -Target $body -Key 'notes' -Value $Notes

        $contactChannelKeys = @(
            'email'
            'emails'
            'email_addresses'
            'phone'
            'phones'
            'phone_number'
            'phone_numbers'
            'primary_phone'
        )
        Merge-AutotouchExtraField `
            -Target $body `
            -Extra $Extra `
            -DisallowedKeys $contactChannelKeys `
            -DisallowedMessage 'PUT /leads/{id} accepts scalar profile fields only. Use Add-AutotouchLeadContactChannel for emails and phone numbers.'

        if ($PSCmdlet.ShouldProcess($id, 'Update lead')) {
            $escapedId = [System.Uri]::EscapeDataString($id)
            return Invoke-AutotouchRequest -Method Put -Path "/leads/$escapedId" -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
        }
    }
}

function Add-AutotouchLeadContactChannel {
    <#
    .SYNOPSIS
        Merges email addresses or phone numbers onto an existing lead.

    .DESCRIPTION
        Calls POST /leads/{id}/contact-channels to attach one or more email addresses or
        phone numbers onto an existing lead record.

    .PARAMETER LeadId
        The identifier of the lead to update.

    .PARAMETER Emails
        One or more email strings or structured email hashtables to merge onto the lead.

    .PARAMETER Phones
        One or more phone strings or structured phone hashtables to merge onto the lead.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Add-AutotouchLeadContactChannel -LeadId 'lead_123' -Emails @('alex.rivera@acme.com') -Phones @('+14155550199')

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id')]
        [ValidateNotNullOrEmpty()]
        [string]$LeadId,

        [object[]]$Emails,
        [object[]]$Phones,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    process {
        $id = ConvertTo-AutotouchNonEmptyId -Value $LeadId -ParameterName 'LeadId'

        $body = @{}
        if ($null -ne $Emails -and $Emails.Count -gt 0) {
            $body['emails'] = @($Emails)
        }

        if ($null -ne $Phones -and $Phones.Count -gt 0) {
            $body['phones'] = @($Phones)
        }

        if ($body.Count -eq 0) {
            throw (New-Object System.ArgumentException(
                    'Provide at least one email address (-Emails) or phone number (-Phones).',
                    'Emails'
                ))
        }

        if ($PSCmdlet.ShouldProcess($id, 'Add lead contact channels')) {
            $escapedId = [System.Uri]::EscapeDataString($id)
            return Invoke-AutotouchRequest -Method Post -Path "/leads/$escapedId/contact-channels" -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
        }
    }
}

function Find-AutotouchLeads {
    <#
    .SYNOPSIS
        Searches, filters, and paginates leads in Autotouch.

    .DESCRIPTION
        Calls POST /leads/query to search, filter, sort, and paginate lead records.

    .PARAMETER Search
        Free-text search string matching names, emails, companies, and related fields.

    .PARAMETER Filter
        Structured filter descriptor hashtable.

    .PARAMETER Sort
        Array of sort specification hashtables.

    .PARAMETER Limit
        Maximum number of leads to return per page. Defaults to 25.

    .PARAMETER Cursor
        Pagination cursor returned in a previous response's next_cursor field.

    .PARAMETER IncludeCount
        Include the total matching lead count in the response.

    .PARAMETER IncludeResearchData
        Include research column data in returned lead records.

    .PARAMETER VisibleColumns
        Specific visible column keys to return.

    .PARAMETER Extra
        Hashtable of additional top-level JSON fields to include in the query body.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Find-AutotouchLeads -Search 'acme.com' -Limit 25

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Autotouch batch leads query API contract.')]
    [CmdletBinding()]
    param(
        [string]$Search,
        [hashtable]$Filter,
        [object[]]$Sort,
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Limit = 25,
        [string]$Cursor,
        [switch]$IncludeCount,
        [switch]$IncludeResearchData,
        [string[]]$VisibleColumns,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    $pagination = @{
        limit = $Limit
    }
    if (-not [string]::IsNullOrWhiteSpace($Cursor)) {
        $pagination['cursor'] = $Cursor.Trim()
    }

    $body = @{
        pagination = $pagination
    }

    Add-AutotouchNonEmptyField -Target $body -Key 'search' -Value $Search

    if ($null -ne $Filter) {
        $body['filter'] = $Filter
    }

    if ($null -ne $Sort -and $Sort.Count -gt 0) {
        $body['sort'] = @($Sort)
    }

    if ($PSBoundParameters.ContainsKey('IncludeCount')) {
        $body['include_count'] = [bool]$IncludeCount
    }

    if ($PSBoundParameters.ContainsKey('IncludeResearchData')) {
        $body['include_research_data'] = [bool]$IncludeResearchData
    }

    if ($null -ne $VisibleColumns -and $VisibleColumns.Count -gt 0) {
        $body['visible_columns'] = [string[]]@($VisibleColumns)
    }

    Merge-AutotouchExtraField -Target $body -Extra $Extra

    return Invoke-AutotouchRequest -Method Post -Path '/leads/query' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
}

function Remove-AutotouchLeads {
    <#
    .SYNOPSIS
        Deletes one or more leads by ID.

    .DESCRIPTION
        Calls POST /leads/delete with the canonical selection payload
        {"selection":{"mode":"ids","ids":[...]}} to delete one or more leads.

    .PARAMETER LeadIds
        One or more lead identifiers to delete. Accepts pipeline input.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Remove-AutotouchLeads -LeadIds @('lead_123', 'lead_456')

    .EXAMPLE
        'lead_123', 'lead_456' | Remove-AutotouchLeads

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Autotouch batch lead deletion API contract.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id', 'Ids')]
        [ValidateNotNullOrEmpty()]
        [string[]]$LeadIds,

        [string]$ApiKey,
        [string]$BaseUrl
    )

    begin {
        $collected = New-Object 'System.Collections.Generic.List[string]'
    }

    process {
        foreach ($item in $LeadIds) {
            if (-not [string]::IsNullOrWhiteSpace($item)) {
                $collected.Add($item.Trim())
            }
        }
    }

    end {
        $ids = ConvertTo-AutotouchIdList -Values $collected.ToArray() -ParameterName 'LeadIds'
        $body = @{
            selection = @{
                mode = 'ids'
                ids  = [string[]]@($ids)
            }
        }

        if ($PSCmdlet.ShouldProcess(($ids -join ', '), 'Delete leads')) {
            return Invoke-AutotouchRequest -Method Post -Path '/leads/delete' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
        }
    }
}

function New-AutotouchCompany {
    <#
    .SYNOPSIS
        Creates a new company in Autotouch.

    .DESCRIPTION
        Calls POST /companies/ to create a new company record.
        EmployeeCount is always serialized as a JSON string per the Autotouch REST API contract.

    .PARAMETER Name
        Company name.

    .PARAMETER Domain
        Company website domain (for example, 'acme.com').

    .PARAMETER Industry
        Company industry.

    .PARAMETER EmployeeCount
        Company employee count as a string (for example, '120' or '51-200'). Numeric values are converted to strings.

    .PARAMETER Phone
        Company phone number.

    .PARAMETER LinkedInUrl
        Company LinkedIn page URL.

    .PARAMETER Location
        Company location summary string.

    .PARAMETER City
        Company city.

    .PARAMETER State
        Company state or region.

    .PARAMETER Country
        Company country.

    .PARAMETER ZipCode
        Company postal or ZIP code.

    .PARAMETER Timezone
        Company timezone.

    .PARAMETER CustomFields
        Hashtable of workspace custom fields to set on the company.

    .PARAMETER Extra
        Hashtable of additional top-level JSON fields to include in the request body.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        New-AutotouchCompany -Name 'Acme Corp' -Domain 'acme.com' -Industry 'Software' -EmployeeCount '120'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Name,
        [string]$Domain,
        [string]$Industry,
        [string]$EmployeeCount,
        [string]$Phone,
        [string]$LinkedInUrl,
        [string]$Location,
        [string]$City,
        [string]$State,
        [string]$Country,
        [string]$ZipCode,
        [string]$Timezone,
        [hashtable]$CustomFields,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    $body = @{}
    Add-AutotouchNonEmptyField -Target $body -Key 'name' -Value $Name
    Add-AutotouchNonEmptyField -Target $body -Key 'domain' -Value $Domain
    Add-AutotouchNonEmptyField -Target $body -Key 'industry' -Value $Industry
    Add-AutotouchNonEmptyField -Target $body -Key 'employee_count' -Value $EmployeeCount
    Add-AutotouchNonEmptyField -Target $body -Key 'phone' -Value $Phone
    Add-AutotouchNonEmptyField -Target $body -Key 'linkedin_url' -Value $LinkedInUrl
    Add-AutotouchNonEmptyField -Target $body -Key 'location' -Value $Location
    Add-AutotouchNonEmptyField -Target $body -Key 'city' -Value $City
    Add-AutotouchNonEmptyField -Target $body -Key 'state' -Value $State
    Add-AutotouchNonEmptyField -Target $body -Key 'country' -Value $Country
    Add-AutotouchNonEmptyField -Target $body -Key 'zip_code' -Value $ZipCode
    Add-AutotouchNonEmptyField -Target $body -Key 'timezone' -Value $Timezone

    if ($null -ne $CustomFields) {
        $body['custom_fields'] = $CustomFields
    }

    Merge-AutotouchExtraField -Target $body -Extra $Extra

    if ($body.ContainsKey('employee_count') -and $null -ne $body['employee_count']) {
        $body['employee_count'] = [string]$body['employee_count']
    }

    $targetLabel = if (-not [string]::IsNullOrWhiteSpace($Name)) { $Name } elseif (-not [string]::IsNullOrWhiteSpace($Domain)) { $Domain } else { 'Autotouch company' }
    if ($PSCmdlet.ShouldProcess($targetLabel, 'Create company')) {
        return Invoke-AutotouchRequest -Method Post -Path '/companies/' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
    }
}

function Get-AutotouchCompany {
    <#
    .SYNOPSIS
        Retrieves a single company by ID.

    .DESCRIPTION
        Calls GET /companies/{id} to retrieve a company record from Autotouch.

    .PARAMETER CompanyId
        The identifier of the company to retrieve.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Get-AutotouchCompany -CompanyId 'comp_123'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id')]
        [ValidateNotNullOrEmpty()]
        [string]$CompanyId,

        [string]$ApiKey,
        [string]$BaseUrl
    )

    process {
        $id = ConvertTo-AutotouchNonEmptyId -Value $CompanyId -ParameterName 'CompanyId'
        $escapedId = [System.Uri]::EscapeDataString($id)
        return Invoke-AutotouchRequest -Method Get -Path "/companies/$escapedId" -ApiKey $ApiKey -BaseUrl $BaseUrl
    }
}

function Update-AutotouchCompany {
    <#
    .SYNOPSIS
        Updates mutable fields on an existing company.

    .DESCRIPTION
        Calls PATCH /companies/{id} to update mutable company fields.
        Company domain is immutable and is omitted from this cmdlet.

    .PARAMETER CompanyId
        The identifier of the company to update.

    .PARAMETER Name
        Updated company name.

    .PARAMETER Industry
        Updated industry.

    .PARAMETER EmployeeCount
        Updated employee count as a string (for example, '150' or '51-200').

    .PARAMETER Phone
        Updated company phone number.

    .PARAMETER LinkedInUrl
        Updated company LinkedIn page URL.

    .PARAMETER Location
        Updated location summary string.

    .PARAMETER City
        Updated city.

    .PARAMETER State
        Updated state or region.

    .PARAMETER Country
        Updated country.

    .PARAMETER ZipCode
        Updated postal or ZIP code.

    .PARAMETER Timezone
        Updated timezone.

    .PARAMETER Extra
        Hashtable of additional mutable fields to include in the PATCH body.
        The immutable 'domain' key is rejected.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Update-AutotouchCompany -CompanyId 'comp_123' -Industry 'B2B SaaS' -EmployeeCount '150'

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id')]
        [ValidateNotNullOrEmpty()]
        [string]$CompanyId,

        [string]$Name,
        [string]$Industry,
        [string]$EmployeeCount,
        [string]$Phone,
        [string]$LinkedInUrl,
        [string]$Location,
        [string]$City,
        [string]$State,
        [string]$Country,
        [string]$ZipCode,
        [string]$Timezone,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    process {
        $id = ConvertTo-AutotouchNonEmptyId -Value $CompanyId -ParameterName 'CompanyId'

        $body = @{}
        Add-AutotouchNonEmptyField -Target $body -Key 'name' -Value $Name
        Add-AutotouchNonEmptyField -Target $body -Key 'industry' -Value $Industry
        Add-AutotouchNonEmptyField -Target $body -Key 'employee_count' -Value $EmployeeCount
        Add-AutotouchNonEmptyField -Target $body -Key 'phone' -Value $Phone
        Add-AutotouchNonEmptyField -Target $body -Key 'linkedin_url' -Value $LinkedInUrl
        Add-AutotouchNonEmptyField -Target $body -Key 'location' -Value $Location
        Add-AutotouchNonEmptyField -Target $body -Key 'city' -Value $City
        Add-AutotouchNonEmptyField -Target $body -Key 'state' -Value $State
        Add-AutotouchNonEmptyField -Target $body -Key 'country' -Value $Country
        Add-AutotouchNonEmptyField -Target $body -Key 'zip_code' -Value $ZipCode
        Add-AutotouchNonEmptyField -Target $body -Key 'timezone' -Value $Timezone

        Merge-AutotouchExtraField `
            -Target $body `
            -Extra $Extra `
            -DisallowedKeys @('domain') `
            -DisallowedMessage 'Company domain is immutable on PATCH /companies/{id}.'

        if ($body.ContainsKey('employee_count') -and $null -ne $body['employee_count']) {
            $body['employee_count'] = [string]$body['employee_count']
        }

        if ($PSCmdlet.ShouldProcess($id, 'Update company')) {
            $escapedId = [System.Uri]::EscapeDataString($id)
            return Invoke-AutotouchRequest -Method Patch -Path "/companies/$escapedId" -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
        }
    }
}

function Find-AutotouchCompanies {
    <#
    .SYNOPSIS
        Searches, filters, and paginates companies in Autotouch.

    .DESCRIPTION
        Calls POST /companies/query to search, filter, sort, and paginate company records.

    .PARAMETER Search
        Free-text search string.

    .PARAMETER QualifiedOnly
        Return only qualified companies when set.

    .PARAMETER Filter
        Structured filter descriptor hashtable.

    .PARAMETER Sort
        Field name to sort by.

    .PARAMETER Order
        Sort order ('asc' or 'desc').

    .PARAMETER Limit
        Maximum number of companies to return per page. Defaults to 25.

    .PARAMETER Offset
        Optional numeric offset for pagination.

    .PARAMETER Cursor
        Pagination cursor returned in a previous response's next_cursor field.

    .PARAMETER IncludeMemory
        Include company memory data in returned records.

    .PARAMETER Columns
        Specific column keys to return.

    .PARAMETER Extra
        Hashtable of additional top-level JSON fields to include in the query body.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Find-AutotouchCompanies -Search 'acme.com' -Limit 25

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Autotouch batch companies query API contract.')]
    [CmdletBinding()]
    param(
        [string]$Search,
        [switch]$QualifiedOnly,
        [hashtable]$Filter,
        [string]$Sort,
        [ValidateSet('asc', 'desc')]
        [string]$Order,
        [ValidateRange(1, [int]::MaxValue)]
        [int]$Limit = 25,
        [ValidateRange(0, [int]::MaxValue)]
        [int]$Offset,
        [string]$Cursor,
        [switch]$IncludeMemory,
        [string[]]$Columns,
        [hashtable]$Extra,
        [string]$ApiKey,
        [string]$BaseUrl
    )

    $body = @{
        qualified_only = [bool]$QualifiedOnly
        limit          = $Limit
    }

    Add-AutotouchNonEmptyField -Target $body -Key 'search' -Value $Search

    if ($null -ne $Filter) {
        $body['filter'] = $Filter
    }

    Add-AutotouchNonEmptyField -Target $body -Key 'sort' -Value $Sort
    Add-AutotouchNonEmptyField -Target $body -Key 'order' -Value $Order

    if ($PSBoundParameters.ContainsKey('Offset')) {
        $body['offset'] = $Offset
    }

    if (-not [string]::IsNullOrWhiteSpace($Cursor)) {
        $body['cursor'] = $Cursor.Trim()
    }

    if ($PSBoundParameters.ContainsKey('IncludeMemory')) {
        $body['include_memory'] = [bool]$IncludeMemory
    }

    if ($null -ne $Columns -and $Columns.Count -gt 0) {
        $body['columns'] = [string[]]@($Columns)
    }

    Merge-AutotouchExtraField -Target $body -Extra $Extra

    return Invoke-AutotouchRequest -Method Post -Path '/companies/query' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
}

function Remove-AutotouchCompanies {
    <#
    .SYNOPSIS
        Deletes one or more companies by ID.

    .DESCRIPTION
        Calls POST /companies/delete with the canonical selection payload
        {"selection":{"mode":"ids","ids":[...]}} to delete one or more companies.

    .PARAMETER CompanyIds
        One or more company identifiers to delete. Accepts pipeline input.

    .PARAMETER ApiKey
        Optional API key override for this request.

    .PARAMETER BaseUrl
        Optional API base URL override for this request.

    .EXAMPLE
        Remove-AutotouchCompanies -CompanyIds @('comp_123', 'comp_456')

    .EXAMPLE
        'comp_123', 'comp_456' | Remove-AutotouchCompanies

    .LINK
        https://www.autotouch.ai/docs/api
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Autotouch batch company deletion API contract.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('Id', 'Ids')]
        [ValidateNotNullOrEmpty()]
        [string[]]$CompanyIds,

        [string]$ApiKey,
        [string]$BaseUrl
    )

    begin {
        $collected = New-Object 'System.Collections.Generic.List[string]'
    }

    process {
        foreach ($item in $CompanyIds) {
            if (-not [string]::IsNullOrWhiteSpace($item)) {
                $collected.Add($item.Trim())
            }
        }
    }

    end {
        $ids = ConvertTo-AutotouchIdList -Values $collected.ToArray() -ParameterName 'CompanyIds'
        $body = @{
            selection = @{
                mode = 'ids'
                ids  = [string[]]@($ids)
            }
        }

        if ($PSCmdlet.ShouldProcess(($ids -join ', '), 'Delete companies')) {
            return Invoke-AutotouchRequest -Method Post -Path '/companies/delete' -Body $body -ApiKey $ApiKey -BaseUrl $BaseUrl
        }
    }
}

Export-ModuleMember -Function @(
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
