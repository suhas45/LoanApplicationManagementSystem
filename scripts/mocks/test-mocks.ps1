# Tests every Beeceptor mock rule from mocks/README.md (LAMS-006).
# Usage (from the repo root):  powershell -ExecutionPolicy Bypass -File scripts/mocks/test-mocks.ps1
#        add -Only Credit_Bureau (or KYC_Service, Payout_Service, SMS_Gateway, Core_Banking) to test one endpoint.
# Sends 13 requests in total (at most 3 per endpoint), well under the free plan's 50 per endpoint per day.
param([string]$Only)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$base = Get-Content (Join-Path $root 'mocks/endpoints.json') -Raw | ConvertFrom-Json

function New-KycEnvelope([string]$pan) {
    (Get-Content (Join-Path $root 'mocks/kyc/request.xml') -Raw) -replace 'AAAPS1001A', $pan
}

$json = 'application/json'
$cases = @(
    @{ Api = 'Credit_Bureau'; Name = 'Bureau success';         Url = "$($base.Credit_Bureau)/v1/credit-score"; Type = $json; Body = '{"pan":"AAAPS1001A","fullName":"Priya Sharma","dateOfBirth":"1990-04-12","correlationId":"t-01"}'; Status = 200; Expect = '"score":790' }
    @{ Api = 'Credit_Bureau'; Name = 'Bureau 503 (PAN ..9.)';  Url = "$($base.Credit_Bureau)/v1/credit-score"; Type = $json; Body = '{"pan":"AAAPS1009E","fullName":"Test","dateOfBirth":"1990-04-12","correlationId":"t-02"}'; Status = 503; Expect = 'SERVICE_UNAVAILABLE' }
    @{ Api = 'Credit_Bureau'; Name = 'Bureau refer (PAN ..8.)';Url = "$($base.Credit_Bureau)/v1/credit-score"; Type = $json; Body = '{"pan":"AAAPG1008F","fullName":"Test","dateOfBirth":"1990-04-12","correlationId":"t-03"}'; Status = 200; Expect = '"score":685' }
    @{ Api = 'KYC_Service'; Name = 'KYC verified';           Url = "$($base.KYC_Service)/kyc"; Type = 'text/xml'; SoapAction = 'verifyKyc'; Body = (New-KycEnvelope 'AAAPS1001A'); Status = 200; Expect = 'Verified' }
    @{ Api = 'KYC_Service'; Name = 'KYC rejected (PAN ..7.)';Url = "$($base.KYC_Service)/kyc"; Type = 'text/xml'; SoapAction = 'verifyKyc'; Body = (New-KycEnvelope 'AAAPS1007K'); Status = 200; Expect = 'NAME_MISMATCH' }
    @{ Api = 'KYC_Service'; Name = 'KYC fault (PAN ..6.)';   Url = "$($base.KYC_Service)/kyc"; Type = 'text/xml'; SoapAction = 'verifyKyc'; Body = (New-KycEnvelope 'AAAPS1006F'); Status = 500; Expect = 'temporarily unavailable' }
    @{ Api = 'Payout_Service'; Name = 'Payout success';         Url = "$($base.Payout_Service)/v1/payouts"; Type = $json; Body = '{"loanNumber":"LN-0001","amount":500000,"accountNumber":"123456781","ifsc":"HDFC0001234","beneficiaryName":"Priya Sharma","correlationId":"t-07"}'; Status = 200; Expect = 'UTR2026000001' }
    @{ Api = 'Payout_Service'; Name = 'Payout 503 (acct ..9)';  Url = "$($base.Payout_Service)/v1/payouts"; Type = $json; Body = '{"loanNumber":"LN-0002","amount":500000,"accountNumber":"123456789","ifsc":"HDFC0001234","beneficiaryName":"Test","correlationId":"t-08"}'; Status = 503; Expect = 'BANK_UNAVAILABLE' }
    @{ Api = 'Payout_Service'; Name = 'Payout 422 (acct ..8)';  Url = "$($base.Payout_Service)/v1/payouts"; Type = $json; Body = '{"loanNumber":"LN-0003","amount":500000,"accountNumber":"123456788","ifsc":"HDFC0001234","beneficiaryName":"Test","correlationId":"t-09"}'; Status = 422; Expect = 'INVALID_ACCOUNT' }
    @{ Api = 'SMS_Gateway'; Name = 'SMS accepted';           Url = "$($base.SMS_Gateway)/v1/messages"; Type = $json; Body = '{"messages":[{"to":"+919876543210","text":"EMI due on 05-Dec"}]}'; Status = 202; Expect = 'accepted' }
    @{ Api = 'SMS_Gateway'; Name = 'SMS 500 (to ..9)';       Url = "$($base.SMS_Gateway)/v1/messages"; Type = $json; Body = '{"messages":[{"to":"+919876543219","text":"EMI due on 05-Dec"}]}'; Status = 500; Expect = 'GATEWAY_ERROR' }
    @{ Api = 'Core_Banking'; Name = 'CBS posted';             Url = "$($base.Core_Banking)/v1/postings"; Type = $json; Body = '{"type":"DISBURSEMENT","reference":"DSB-0001","loanNumber":"LN-0001","amount":500000,"valueDate":"2026-11-27","correlationId":"t-12"}'; Status = 201; Expect = 'POSTED' }
    @{ Api = 'Core_Banking'; Name = 'CBS 503 (ref ..9)';      Url = "$($base.Core_Banking)/v1/postings"; Type = $json; Body = '{"type":"PAYMENT","reference":"PAY-0009","loanNumber":"LN-0001","amount":12000,"valueDate":"2026-11-27","correlationId":"t-13"}'; Status = 503; Expect = 'CBS_DOWN' }
)

if ($Only) { $cases = @($cases | Where-Object { $_.Api -eq $Only }) }
$failed = 0
foreach ($c in $cases) {
    $headers = @{ 'X-Correlation-Id' = 'lams-006-test' }
    if ($c.SoapAction) { $headers['SOAPAction'] = $c.SoapAction }
    try {
        $r = Invoke-WebRequest -Uri $c.Url -Method Post -ContentType $c.Type -Headers $headers -Body $c.Body -UseBasicParsing
        $status = [int]$r.StatusCode; $body = $r.Content
    } catch [System.Net.WebException] {
        if (-not $_.Exception.Response) { $status = 0; $body = $_.Exception.Message }
        else {
            $status = [int]$_.Exception.Response.StatusCode
            # PowerShell 5.1 has already read the error body by now; it is kept in ErrorDetails.
            $body = if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message }
                    else { (New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() }
        }
    }
    $ok = ($status -eq $c.Status) -and ($body -like "*$($c.Expect)*")
    if (-not $ok) { $failed++ }
    $mark = if ($ok) { 'PASS' } else { 'FAIL' }
    $short = ($body -replace '\s+', ' ')
    if ($short.Length -gt 90) { $short = $short.Substring(0, 90) + '...' }
    '{0}  {1,-24} expected {2}, got {3}  {4}' -f $mark, $c.Name, $c.Status, $status, $short
}
""
if ($failed) { "$failed of $($cases.Count) cases failed"; exit 1 } else { "All $($cases.Count) cases passed" }
