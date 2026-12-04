#######################################################################
# Template: HelloID SA Delegated form task
# Name:     AD AFAS Account - Update phone
# Date:     04-12-2026
#######################################################################

# For basic information about delegated form tasks see:
# https://docs.helloid.com/en/service-automation/delegated-forms/delegated-form-powershell-scripts/add-a-powershell-script-to-a-delegated-form.html

# Service automation variables:
# https://docs.helloid.com/en/service-automation/service-automation-variables/service-automation-variable-reference.html

#region init

$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

# global variables (Automation --> Variable library):
# AFAS
$BaseUrl = $AFASBaseUrl
$ClientId = $AFASClientId
$ClientSecret = $AFASClientSecret
$getConnectorEmployees = "T4E_HelloID_Target_Employees"
$updateConnectorEmployees = "KnEmployee"

# variables configured in form:
$adObjectGuid = $form.gridUsers.ObjectGuid
$displayName = $form.gridUsers.DisplayName
$userPrincipalName = $form.gridUsers.UserPrincipalName
$employeeID = $form.gridUsers.EmployeeID

$currentPhoneMobile = $form.gridUsers.Mobile
$phoneMobile = $form.mobilePhone

$currentPhoneFixed = $form.gridUsers.telephoneNumber
$phoneFixed = $form.officePhone

#endregion init

#region AD
try {
    $actionMessage = "updating AD user"

    # An empty value clears the attribute
    if ([string]::IsNullOrEmpty($phoneMobile)) {
        $phoneMobile = $null
    }
    if ([string]::IsNullOrEmpty($phoneFixed)) {
        $phoneFixed = $null
    }

    Set-ADUser -Identity $adObjectGuid -MobilePhone $phoneMobile -OfficePhone $phoneFixed -ErrorAction Stop

    $changedAttributes = @(
        "[mobile] from [$currentPhoneMobile] to [$phoneMobile]"
        "[telephoneNumber] from [$currentPhoneFixed] to [$phoneFixed]"
    )
    $auditMessage = "Successfully updated AD user [$userPrincipalName] attributes $($changedAttributes -join ' and ')"
    Write-Information $auditMessage
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "ActiveDirectory" # optional (free format text)
        Message           = $auditMessage # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $displayName # optional (free format text)
        TargetIdentifier  = $([string]$adObjectGuid) # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
}
catch {
    $ex = $PSItem
    $auditMessage = "Error $($actionMessage). Error: $($ex.Exception.Message)"
    $warningMessage = "Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "ActiveDirectory" # optional (free format text)
        Message           = $auditMessage # required (free format text)
        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $displayName # optional (free format text)
        TargetIdentifier  = $([string]$adObjectGuid) # optional (free format text)
    }
    Write-Information -Tags "Audit" -MessageData $log
    Write-Warning $warningMessage
    Write-Error $auditMessage
}
#endregion AD

#region AFAS functions
function Resolve-AFASProfitError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($null -ne $errorDetailsObject.externalMessage) {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject.externalMessage
            }
            else {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = "[$($httpErrorObj.ErrorDetails)]"
        }
        Write-Output $httpErrorObj
    }
}

function Write-AFASErrorLog {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject,

        [Parameter(Mandatory)]
        [string]
        $System,

        [Parameter(Mandatory)]
        [string]
        $ActionMessage
    )
    if ($($ErrorObject.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-AFASProfitError -ErrorObject $ErrorObject
        $warningMessage = "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
        $auditMessage = "Error $($ActionMessage). Error: $($errorObj.FriendlyMessage)"
    }
    else {
        $warningMessage = "Error at Line '$($ErrorObject.InvocationInfo.ScriptLineNumber)': $($ErrorObject.InvocationInfo.Line). Error: $($ErrorObject.Exception.Message)"
        $auditMessage = "Error $($ActionMessage). Error: $($ErrorObject.Exception.Message)"
    }
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = $System # optional (free format text)
        Message           = $auditMessage # required (free format text)
        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $displayName # optional (free format text)
        TargetIdentifier  = $([string]$employeeID) # optional (free format text)
    }
    Write-Information -Tags "Audit" -MessageData $Log
    Write-Warning $warningMessage
    Write-Error $auditMessage
}
#endregion AFAS functions

#region AFAS
if ([string]::IsNullOrEmpty($employeeID)) {
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "AFAS Employee" # optional (free format text)
        Message           = "Skipped update attributes [MbNr]/[TeNr] of AFAS employee [$displayName]: employeeID is empty" # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $displayName # optional (free format text)
        TargetIdentifier  = $([string]$employeeID) # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
}
else {
    #region AFAS authentication
    $headers = $null
    try {
        $actionMessage = "validating AFAS employee number [$employeeID]"
        if ($employeeID -match '[,;]') {
            throw "Employee number [$employeeID] contains a comma or semicolon, which cannot be used in AFAS filter values"
        }

        $actionMessage = "retrieving AFAS OAuth access token"
        $splatTokenParams = @{
            Uri             = "$BaseUrl/oauth/token"
            Method          = 'POST'
            Body            = @{
                grant_type    = 'client_credentials'
                client_id     = $ClientId
                client_secret = $ClientSecret
            }
            ContentType     = 'application/x-www-form-urlencoded'
            UseBasicParsing = $true
            ErrorAction     = 'Stop'
            Verbose         = $false
        }
        $tokenResponse = Invoke-RestMethod @splatTokenParams

        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.access_token)) {
            throw 'OAuth token endpoint did not return an access_token.'
        }
        if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.token_type) -or ([String]$tokenResponse.token_type).ToLowerInvariant() -ne 'bearer') {
            throw "OAuth token endpoint returned an unexpected token_type [$($tokenResponse.token_type)]. Expected [Bearer]."
        }

        $headers = @{
            Authorization = "$($tokenResponse.token_type) $($tokenResponse.access_token)"
            IntegrationId = '45963_140664' # Fixed value - Tools4ever Partner Integration ID
        }
    }
    catch {
        Write-AFASErrorLog -ErrorObject $PSItem -System "AFAS" -ActionMessage $actionMessage
    }
    #endregion AFAS authentication

    if ($null -ne $headers) {
        #region AFAS Employee
        try {
            #Change mapping here
            # The field ids of the GetConnector are equal to the AFAS field codes, so each field is compared with the GetConnector field with the same name.
            # An empty value clears the field in AFAS. AFAS clears text fields with an empty string, not with JSON null.
            $afasFields = [ordered]@{
                # Telefoonnr. werk
                'TeNr' = [string]$phoneFixed
                # Mobiel werk
                'MbNr' = [string]$phoneMobile
            }

            $actionMessage = "querying AFAS employee [$employeeID]"
            $splatQueryParams = @{
                Uri             = "$BaseUrl/connectors/$($getConnectorEmployees)?filterfieldids=EmId&filtervalues=$([uri]::EscapeDataString($employeeID))&operatortypes=1"
                Headers         = $headers
                Method          = 'GET'
                ContentType     = 'application/json;charset=utf-8'
                UseBasicParsing = $true
                ErrorAction     = 'Stop'
                Verbose         = $false
            }
            $currentAccount = @((Invoke-RestMethod @splatQueryParams).rows)

            if ($currentAccount.Count -eq 0) {
                throw "No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnectorEmployees]"
            }
            elseif ($currentAccount.Count -gt 1) {
                throw "Multiple AFAS employees found with EmId [$employeeID]. GetConnector [$getConnectorEmployees] must return a single row per employee"
            }
            $currentAccount = $currentAccount[0]

            if ([string]::IsNullOrWhiteSpace([string]$currentAccount.BcCo)) {
                throw "AFAS employee [$employeeID] is missing required person number [BcCo]. Verify the output of GetConnector [$getConnectorEmployees]"
            }

            # Compare the mapped values with the current AFAS values. Only changed fields are sent; the comparison is case-sensitive, so a change of only the casing is sent too. AFAS returns empty fields as null, which compares as an empty string.
            $propertiesChanged = [System.Collections.Generic.List[object]]::new()
            foreach ($fieldName in $afasFields.Keys) {
                $currentProperty = $currentAccount.PSObject.Properties[$fieldName]
                if ($null -eq $currentProperty) {
                    throw "Field [$fieldName] is not available in GetConnector [$getConnectorEmployees]. Add the field with the AFAS field code as field id"
                }
                if ([string]$currentProperty.Value -cne $afasFields[$fieldName]) {
                    $propertiesChanged.Add([PSCustomObject]@{
                            Name     = $fieldName
                            OldValue = [string]$currentProperty.Value
                            Value    = $afasFields[$fieldName]
                        })
                }
            }

            if ($propertiesChanged.Count -gt 0) {
                $actionMessage = "updating AFAS employee [$employeeID]"
                Write-Information "Account property(s) required to update: [$($propertiesChanged.Name -join ',')]"

                $personFields = [ordered]@{
                    # Zoek op BcCo (Persoons-ID)
                    'MatchPer' = 0
                    # Nummer
                    'BcCo'     = $currentAccount.BcCo
                }
                foreach ($property in $propertiesChanged) {
                    $personFields[$property.Name] = $property.Value
                }

                $updateAccount = [PSCustomObject]@{
                    'AfasEmployee' = @{
                        'Element' = [ordered]@{
                            '@EmId'   = $currentAccount.EmId
                            'Objects' = @(
                                @{
                                    'KnPerson' = @{
                                        'Element' = @{
                                            'Fields' = $personFields
                                        }
                                    }
                                }
                            )
                        }
                    }
                }

                $body = ($updateAccount | ConvertTo-Json -Depth 10)
                $splatUpdateParams = @{
                    Uri             = "$BaseUrl/connectors/$updateConnectorEmployees"
                    Headers         = $headers
                    Method          = 'PUT'
                    Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))
                    ContentType     = 'application/json;charset=utf-8'
                    UseBasicParsing = $true
                    ErrorAction     = 'Stop'
                    Verbose         = $false
                }
                $null = Invoke-RestMethod @splatUpdateParams

                $Log = @{
                    Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                    System            = "AFAS Employee" # optional (free format text)
                    Message           = "Successfully updated AFAS employee [$employeeID] attributes $(($propertiesChanged | ForEach-Object { "[$($_.Name)] from [$($_.OldValue)] to [$($_.Value)]" }) -join ' and ')" # required (free format text)
                    IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                    TargetDisplayName = $displayName # optional (free format text)
                    TargetIdentifier  = $([string]$employeeID) # optional (free format text)
                }
                #send result back
                Write-Information -Tags "Audit" -MessageData $log
            }
            else {
                $Log = @{
                    Action            = "UpdateAccount" # optional. ENUM (undefined = default)
                    System            = "AFAS Employee" # optional (free format text)
                    Message           = "Successfully checked AFAS employee [$employeeID] attributes $(($afasFields.Keys | ForEach-Object { "[$_] [$($afasFields[$_])]" }) -join ' and '), no changes needed" # required (free format text)
                    IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
                    TargetDisplayName = $displayName # optional (free format text)
                    TargetIdentifier  = $([string]$employeeID) # optional (free format text)
                }
                #send result back
                Write-Information -Tags "Audit" -MessageData $log
            }
        }
        catch {
            Write-AFASErrorLog -ErrorObject $PSItem -System "AFAS Employee" -ActionMessage $actionMessage
        }
        #endregion AFAS Employee
    }
}
#endregion AFAS

