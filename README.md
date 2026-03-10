# Test-UiPathAuth.ps1

> Diagnostic script to validate authentication and access to **UiPath Cloud Orchestrator** — verify your PAT, tenant access, package listing, and optional package download in a single run.

---

## Requirements

- PowerShell 5.1+ or PowerShell Core 7+
- Network access to `account.uipath.com` and `cloud.uipath.com`
- A valid **Personal Access Token (PAT)** from UiPath Cloud
- Your **Account Logical Name** and **Tenant Name**

---

## Parameters

| Parameter | Required | Description |
|-----------|----------|-------------|
| `-PAT` | ✅ | Personal Access Token from UiPath Cloud Automation Cloud |
| `-Account` | ✅ | Account Logical Name (found in your Cloud portal URL) |
| `-Tenant` | ✅ | Tenant name |
| `-PackageId` | ❌ | Package ID to test download (optional) |
| `-PackageVersion` | ❌ | Package version to test download (optional) |
| `-FolderId` | ❌ | Modern Folder ID — adds `X-UIPATH-OrganizationUnitId` header |

---

## Usage

### Basic — auth + list packages & processes

```powershell
.\Test-UiPathAuth.ps1 -PAT "your-PAT" -Account "your-account" -Tenant "your-tenant"
```

### With package download test

```powershell
.\Test-UiPathAuth.ps1 -PAT "your-PAT" -Account "your-account" -Tenant "your-tenant" `
                      -PackageId "MyPackage" -PackageVersion "1.0.0"
```

### With Modern Folders

```powershell
.\Test-UiPathAuth.ps1 -PAT "your-PAT" -Account "your-account" -Tenant "your-tenant" `
                      -FolderId "12345"
```

### If execution policy is restricted

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\Test-UiPathAuth.ps1 -PAT "your-PAT" -Account "your-account" -Tenant "your-tenant"
```

---

## What it tests

| Step | Check |
|------|-------|
| **1/5** | Obtains OAuth2 Access Token using your PAT |
| **2/5** | Validates HTTP access to the Orchestrator tenant |
| **3/5** | Lists available packages (`OR.Packages.Read` scope) |
| **4/5** | Lists available processes |
| **5/5** | Downloads a specific package *(optional)* |

---

## HTTP Error Reference

| Code | Likely cause | Fix |
|------|-------------|-----|
| `401` | PAT invalid or expired | Regenerate PAT in UiPath Cloud portal |
| `403` | PAT valid but no permissions | Check PAT scopes: `OR.Packages`, `OR.Packages.Read` |
| `404` | Wrong Account or Tenant name | Verify exact names from your Cloud portal URL |
| `200` + empty list | Wrong folder or no packages | Try adding `-FolderId` for Modern Folders |

---

## PAT Scopes required

Make sure your PAT includes at minimum:

- `OR.Packages` — access package feed
- `OR.Packages.Read` — list packages
- `OR.Execution.Read` — list processes *(for step 4)*

---

## Notes

- The `client_id` used (`5v7PmPJL6FOGu6RB8I1Y4adLBhIwovQN`) is the **public UiPath Cloud app ID** — it is the same for all users.
- If using **Modern Folders**, always pass `-FolderId` to avoid empty results.
- Downloaded packages are saved as `.nupkg` files in the current directory.

---

## Related tools

- [UiPath CLI](https://docs.uipath.com/automation-ops/automation-cloud/latest/user-guide/uipath-cli) — `uipath orchestrator packages list`
- [UiPath Jenkins Plugin](https://plugins.jenkins.io/uipath-automation-package/)
- [UiPath Cloud REST API Docs](https://docs.uipath.com/orchestrator/reference)
