param(
    [string]$OutputRoot = "C:\Users\dzahinadildzahrin\OneDrive - International Medical University\Desktop\Project\IMU Cares\Documentation\exported",
    [string]$LambdaName = "imucares-latest",
    [string]$FlowName = "IMU-Cares",
    [string]$Region = "ap-southeast-1"
)

$ErrorActionPreference = "Stop"

function Ensure-Directory {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path | Out-Null
    }
}

Ensure-Directory -Path $OutputRoot

$rawDir = Join-Path $OutputRoot "raw"
$lambdaDir = Join-Path $OutputRoot "lambda"
$flowDir = Join-Path $OutputRoot "appflow"

Ensure-Directory -Path $rawDir
Ensure-Directory -Path $lambdaDir
Ensure-Directory -Path $flowDir

Write-Host "Exporting Lambda configuration..."
$lambdaConfigPath = Join-Path $rawDir "lambda-get-function-configuration.json"
aws lambda get-function-configuration `
    --function-name $LambdaName `
    --region $Region `
    --output json | Set-Content -LiteralPath $lambdaConfigPath

Write-Host "Exporting Lambda metadata..."
$lambdaGetFunctionPath = Join-Path $rawDir "lambda-get-function.json"
$lambdaGetFunction = aws lambda get-function `
    --function-name $LambdaName `
    --region $Region `
    --output json
$lambdaGetFunction | Set-Content -LiteralPath $lambdaGetFunctionPath

Write-Host "Exporting Lambda resource policy..."
$lambdaPolicyPath = Join-Path $rawDir "lambda-get-policy.json"
try {
    aws lambda get-policy `
        --function-name $LambdaName `
        --region $Region `
        --output json | Set-Content -LiteralPath $lambdaPolicyPath
} catch {
    $_ | Out-String | Set-Content -LiteralPath (Join-Path $rawDir "lambda-get-policy.error.txt")
}

Write-Host "Exporting AppFlow description..."
$appFlowPath = Join-Path $rawDir "appflow-describe-flow.json"
aws appflow describe-flow `
    --flow-name $FlowName `
    --region $Region `
    --output json | Set-Content -LiteralPath $appFlowPath

Write-Host "Exporting AppFlow execution history..."
$appFlowExecPath = Join-Path $rawDir "appflow-list-flow-executions.json"
try {
    aws appflow list-flow-executions `
        --flow-name $FlowName `
        --max-results 20 `
        --region $Region `
        --output json | Set-Content -LiteralPath $appFlowExecPath
} catch {
    $_ | Out-String | Set-Content -LiteralPath (Join-Path $rawDir "appflow-list-flow-executions.error.txt")
}

Write-Host "Downloading Lambda deployment package..."
$lambdaLocation = (Get-Content -LiteralPath $lambdaGetFunctionPath -Raw | ConvertFrom-Json).Code.Location
$zipPath = Join-Path $lambdaDir "$LambdaName.zip"
Invoke-WebRequest -Uri $lambdaLocation -OutFile $zipPath

$extractPath = Join-Path $lambdaDir "source"
if (Test-Path -LiteralPath $extractPath) {
    Remove-Item -LiteralPath $extractPath -Recurse -Force
}
Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath

Write-Host "Export complete."
Write-Host "Raw files: $rawDir"
Write-Host "Lambda package: $zipPath"
Write-Host "Lambda source: $extractPath"
