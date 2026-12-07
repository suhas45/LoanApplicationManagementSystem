# LAMS-016: load the 7 demo borrowers (data/Account.json + data/Contact.json) into an org.
#
#   powershell -File scripts/load-borrowers.ps1 Lams
#
# Record type Ids differ per org and `sf data import tree` can't look them up by name, so this script
# reads the two Account record type Ids, writes copies of the files with the placeholders
# RT_INDIVIDUAL_BORROWER / RT_BUSINESS_BORROWER replaced into data/.tmp/ (git-ignored), and imports those.
# Import tree only inserts: a second run fails on the unique PAN, which guards against double loads.
param([Parameter(Mandatory = $true)][string]$TargetOrg)
# No $ErrorActionPreference = 'Stop': in Windows PowerShell 5.1 any stderr line from sf (e.g. "update available")
# would then abort the script. Results are checked explicitly instead.
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'data'
$tmp = Join-Path $src '.tmp'

$soql = "SELECT Id, DeveloperName FROM RecordType WHERE SobjectType = 'Account' AND DeveloperName IN ('Individual_Borrower', 'Business_Borrower')"
$rts = (sf data query --query $soql --target-org $TargetOrg --json 2>$null | Out-String | ConvertFrom-Json).result.records
$ids = @{}
foreach ($r in $rts) { $ids[$r.DeveloperName] = $r.Id }
if (-not $ids['Individual_Borrower'] -or -not $ids['Business_Borrower']) {
    throw "Account record types Individual_Borrower and Business_Borrower not found in $TargetOrg (deploy LAMS-094 first)."
}
Write-Host "Individual_Borrower = $($ids['Individual_Borrower']), Business_Borrower = $($ids['Business_Borrower'])"

# Guard against a second load. Import tree inserts the Accounts first, so if the Contacts then fail on the
# PAN duplicate rule, the org is left with empty Accounts (seen on LAMS-016). Check the PANs before inserting anything.
$pans = ([IO.File]::ReadAllText((Join-Path $src 'Contact.json')) | ConvertFrom-Json).records | ForEach-Object { "'" + $_.PAN__c + "'" }
$existing = (sf data query --query "SELECT COUNT() FROM Contact WHERE PAN__c IN ($($pans -join ','))" --target-org $TargetOrg --json 2>$null | Out-String | ConvertFrom-Json).result.totalSize
if ($existing -gt 0) {
    throw "$existing demo borrower(s) already in $TargetOrg. Nothing loaded. To reload, delete the demo Accounts first (deleting an Account deletes its Contacts)."
}

New-Item -ItemType Directory -Force $tmp | Out-Null
# UTF-8 without BOM: Windows PowerShell's -Encoding utf8 would add one.
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($f in 'Account.json', 'Contact.json', 'borrowers-plan.json') {
    $text = [IO.File]::ReadAllText((Join-Path $src $f))
    $text = $text.Replace('RT_INDIVIDUAL_BORROWER', $ids['Individual_Borrower']).Replace('RT_BUSINESS_BORROWER', $ids['Business_Borrower'])
    [IO.File]::WriteAllText((Join-Path $tmp $f), $text, $utf8)
}

sf data import tree --plan (Join-Path $tmp 'borrowers-plan.json') --target-org $TargetOrg
if ($LASTEXITCODE -ne 0) { throw "Import failed (exit $LASTEXITCODE). Already loaded? Import tree only inserts; delete the borrowers first." }
