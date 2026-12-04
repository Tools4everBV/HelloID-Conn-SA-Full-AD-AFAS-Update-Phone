# Change Log

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com), and this project adheres to [Semantic Versioning](https://semver.org).

## [4.0.0] - 2026-11-26

> [!IMPORTANT]
> Import the new GetConnector(s) in AFAS Profit and give the App Connector access before updating the task script. See the README for the required GetConnector(s).

### Added
- Added validation of the employee number: a value with a comma or semicolon is rejected, because AFAS uses these characters to separate filter values.
- Added a check on an empty `access_token` in the OAuth token response.

### Changed
- Changed the AFAS GetConnector to `T4E_HelloID_Target_Employees` of [HelloID-Conn-Prov-Target-AFAS-Profit-Employees](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Employees) (breaking: replaces `T4E_HelloID_Users_v2`). The employee is queried on `EmId` and the field ids are equal to the AFAS field codes.
- Changed the AFAS update to only send changed fields and to clear a field with an empty string when the new value is empty.
- Changed AFAS error handling: the task fails with a clear message when no employee or multiple employees are found, or when the person number (`BcCo`) or a mapped field is missing in the GetConnector.
- Changed TLS configuration to enable TLS 1.2 instead of forcing TLS 1.0, 1.1 and 1.2.

### Fixed
- The audit log showed the AD mobile number as the previous AFAS value `MbNr`.

## [3.0.0] - 2026-09-29

### Changed
- Changed authentication to OAuth client credentials (breaking: `AFASToken` global variable replaced by `AFASClientId` and `AFASClientSecret`)

## [2.0.0] - 2026-03-10

### Added

- Added AFAS request header `IntegrationId` to task logic.

### Changed

- Changed AD lookup filtering:
  - Search by `Name`, `DisplayName`, `UserPrincipalName`, and `mail`
  - Use semicolon-separated OU values in `ADusersSearchOU`
- Changed dynamic form grid and dependencies to use the current property set (`Mobile`, `telephoneNumber`, `ObjectGuid`).
- Changed delegated form task to use `$form.gridUsers` object values directly and update AD by `ObjectGuid`.
- Changed AFAS/AD logging and error-handling flow to the current standardized pattern.
- Changed datasource naming to the current standardized pattern
- Updated default sample values in all-in-one setup for `AFASBaseUrl` and `ADusersSearchOU`.
- Updated README with detailed permission assignment documentation

### Removed

- User details grid in multistep form

## [1.0.0] - 15-05-2023

Initial release