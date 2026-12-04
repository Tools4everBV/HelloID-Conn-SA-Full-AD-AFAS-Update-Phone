# variables configured in form:
$user = $form.gridUsers
$phoneMobile = $form.mobilePhone
$phoneFixed = $form.officePhone
$employeeID = $user.employeeID
$BaseUrl = $AFASBaseUrl
$ClientId = $AFASClientId
$ClientSecret = $AFASClientSecret
$getConnector = "T4E_HelloID_Target_Employees"
$updateConnector = "KnEmployee"

# Set debug logging
$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region global functions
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
#endregion global functions

#region AD
try {
    $actionMessage = "updating AD attributes for user [$($user.userPrincipalName)] with objectguid [$($user.ObjectGuid)]"

    if ([String]::IsNullOrEmpty($phoneMobile) -eq $true) {
        $phoneMobile = $null
    }
    if ([String]::IsNullOrEmpty($phoneFixed) -eq $true) {
        $phoneFixed = $null
    }

    Set-ADUser -Identity $user.ObjectGuid -MobilePhone $phoneMobile -OfficePhone $phoneFixed

    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "ActiveDirectory" # optional (free format text)
        Message           = "Successfully updated AD user [$($user.userPrincipalName)] for attributes [MobilePhone] from [$($user.mobile)] to [$phoneMobile] and [BusinessPhones] [$($user.telephoneNumber)] from to [$phoneFixed]" # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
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
        Message           = "Error $($actionMessage). Error Message: $auditMessage" # required (free format text)
        IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
    Write-Warning $warningMessage
    Write-Error $auditMessage

}
#endregion AD

#region AFAS
if (-not([string]::IsNullOrEmpty($employeeID))) {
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

        $actionMessage = "querying AFAS employee [$employeeID]"
        $splatQueryParams = @{
            Uri             = "$BaseUrl/connectors/$($getConnector)?filterfieldids=EmId&filtervalues=$([uri]::EscapeDataString($employeeID))&operatortypes=1"
            Headers         = $headers
            Method          = 'GET'
            ContentType     = 'application/json;charset=utf-8'
            UseBasicParsing = $true
            ErrorAction     = 'Stop'
            Verbose         = $false
        }
        $currentAccount = @((Invoke-RestMethod @splatQueryParams).rows)

        if ($currentAccount.Count -eq 0) {
            throw "No AFAS employee found with EmId [$employeeID]. The employee may not exist or is out of scope of GetConnector [$getConnector]"
        }
        elseif ($currentAccount.Count -gt 1) {
            throw "Multiple AFAS employees found with EmId [$employeeID]. GetConnector [$getConnector] must return a single row per employee"
        }
        $currentAccount = $currentAccount[0]

        if ([string]::IsNullOrWhiteSpace([string]$currentAccount.BcCo)) {
            throw "AFAS employee [$employeeID] is missing required person number [BcCo]. Verify the output of GetConnector [$getConnector]"
        }

        # Compare the mapped values with the current AFAS values. Only changed fields are sent. AFAS returns empty fields as null, which compares as an empty string.
        $propertiesChanged = [System.Collections.Generic.List[object]]::new()
        foreach ($fieldName in $afasFields.Keys) {
            $currentProperty = $currentAccount.PSObject.Properties[$fieldName]
            if ($null -eq $currentProperty) {
                throw "Field [$fieldName] is not available in GetConnector [$getConnector]. Add the field with the AFAS field code as field id"
            }
            if ([string]$currentProperty.Value -ne $afasFields[$fieldName]) {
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
                Uri             = "$BaseUrl/connectors/$updateConnector"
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
                TargetDisplayName = $user.userPrincipalName # optional (free format text)
                TargetIdentifier  = $user.ObjectGuid # optional (free format text)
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
                TargetDisplayName = $user.userPrincipalName # optional (free format text)
                TargetIdentifier  = $user.ObjectGuid # optional (free format text)
            }
            #send result back
            Write-Information -Tags "Audit" -MessageData $log
        }
    }
    catch {
        $ex = $PSItem
        if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
            $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
            $errorObj = Resolve-AFASProfitError -ErrorObject $ex
            $warningMessage = "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
            $auditMessage = "Error $($actionMessage). Error: $($errorObj.FriendlyMessage)"
        }
        else {
            $warningMessage = "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
            $auditMessage = "Error $($actionMessage). Error: $($ex.Exception.Message)"
        }
        $log = @{
            Action            = "UpdateAccount" # optional. ENUM (undefined = default)
            System            = "AFAS Employee" # optional (free format text)
            Message           = $auditMessage # required (free format text)
            IsError           = $true # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
            TargetDisplayName = $user.userPrincipalName # optional (free format text)
            TargetIdentifier  = $user.ObjectGuid # optional (free format text)
        }
        Write-Information -Tags "Audit" -MessageData $log
        Write-Warning $warningMessage
        Write-Error $auditMessage
    }
}
else {
    $Log = @{
        Action            = "UpdateAccount" # optional. ENUM (undefined = default)
        System            = "AFAS Employee" # optional (free format text)
        Message           = "Skipped update attribute [MbNr] and [TeNr] of AFAS employee [$($user.userPrincipalName)] to [$phoneMobile] and [$phoneFixed]: employeeID is empty" # required (free format text)
        IsError           = $false # optional. Elastic reporting purposes only. (default = $false. $true = Executed action returned an error)
        TargetDisplayName = $user.userPrincipalName # optional (free format text)
        TargetIdentifier  = $user.ObjectGuid # optional (free format text)
    }
    #send result back
    Write-Information -Tags "Audit" -MessageData $log
}
#endregion AFAS
