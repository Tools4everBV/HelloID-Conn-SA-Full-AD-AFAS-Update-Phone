#######################################################################
# Template: HelloID SA Powershell data source
# Name:     ad-afas-account-update-phone | AD-Get-Active-Users-DisplayName-Mail-Name-UserprincipalName
# Date:     04-12-2026
#######################################################################

# For basic information about powershell data sources see:
# https://docs.helloid.com/en/service-automation/dynamic-forms/data-sources/powershell-data-sources/add,-edit,-or-remove-a-powershell-data-source.html#add-a-powershell-data-source

# Service automation variables:
# https://docs.helloid.com/en/service-automation/service-automation-variables/service-automation-variable-reference.html

#region init

$VerbosePreference = "SilentlyContinue"
$InformationPreference = "Continue"
$WarningPreference = "Continue"

# global variables (Automation --> Variable library):
$searchOUs = $AdUsersSearchOu

# variables configured in form:
$searchValue = $dataSource.searchUser

# Properties to select from Active Directory
$propertiesToSelect = @(
    "SamAccountName",
    "DisplayName",
    "UserPrincipalName",
    "Mobile",
    "telephoneNumber",
    "EmployeeID",
    "ObjectGuid"
)

#endregion init

#region lookup
try {
    $actionMessage = "searching AD account(s) with the value entered [$searchValue]"

    if ([string]::IsNullOrEmpty($searchValue)) {
        return
    }

    if ($searchValue -eq "*") {
        $filter = "Name -like '*'"
    }
    else {
        $filter = "Name -like '*$searchValue*' -or DisplayName -like '*$searchValue*' -or userPrincipalName -like '*$searchValue*' -or mail -like '*$searchValue*'"
    }

    Write-Information "SearchQuery: $filter"
    Write-Information "SearchBase: $searchOUs"

    $ous = $searchOUs -split ';'
    $users = foreach ($item in $ous) {
        $getAdUsersSplatParams = @{
            Filter      = $filter
            Searchbase  = $item
            Properties  = $propertiesToSelect
            Verbose     = $false
            ErrorAction = "Stop"
        }
        Get-AdUser @getAdUsersSplatParams | Select-Object -Property $propertiesToSelect
    }

    $users = $users | Sort-Object -Property DisplayName
    Write-Information "Result count: $(@($users).Count)"

    # Send results to HelloID
    foreach ($user in $users) {
        Write-Output $user
    }
}
catch {
    $ex = $PSItem
    Write-Warning "Error at Line [$($ex.InvocationInfo.ScriptLineNumber)]: $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    Write-Error "Error $($actionMessage). Error: $($ex.Exception.Message)"
}
#endregion lookup

