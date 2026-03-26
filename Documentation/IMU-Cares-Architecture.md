# IMU Cares AWS Architecture

This document describes the current IMU Cares ingestion and transformation flow observed from AWS on 2026-03-26 in `ap-southeast-1`.

## Components

1. Amazon AppFlow flow: `IMU-Cares`
2. Source connector: SharePoint via custom connector profile `Sharepoint-IT-Admin`
3. Destination bucket: `s3://msform-bronze`
4. Landing prefix: `IMU-Cares/`
5. Lambda function: `imucares-latest`
6. Curated output object: `s3://msform-bronze/parquet/latest-imu-cares-form.parquet`

## What Runs

1. AppFlow `IMU-Cares` is configured with a scheduled trigger.
2. The schedule expression is `cron(0 0 ? * 2 *)` with timezone `Asia/Kuala_Lumpur`.
3. The flow source is a SharePoint drive item exposed through a custom connector.
4. AppFlow writes the extracted file into S3 under `msform-bronze/IMU-Cares/...`.
5. S3 bucket `msform-bronze` has an event notification for `s3:ObjectCreated:Put`.
6. The notification filters for keys with prefix `IMU-Cares` and suffix `.xlsx`.
7. When a new Excel file arrives, S3 invokes Lambda `imucares-latest`.
8. The Lambda scans `s3://msform-bronze/IMU-Cares/` for the most recently modified `.xlsx`.
9. The Lambda reads the Excel file, forces columns to `ResponderEmail`, `EventName`, `EventHours`, removes the first data row after import, and writes a Parquet file to `s3://msform-bronze/parquet/latest-imu-cares-form.parquet`.

## Process Flow

```mermaid
flowchart TD
    A[Scheduled Amazon AppFlow\nIMU-Cares] --> B[Custom Connector\nSharePoint source]
    B --> C[S3 landing bucket\nmsform-bronze]
    C --> D[Prefix IMU-Cares/*.xlsx]
    D --> E[S3 ObjectCreated:Put notification]
    E --> F[AWS Lambda\nimucares-latest]
    F --> G[Read latest XLSX under IMU-Cares/]
    G --> H[Transform with pandas]
    H --> I[Write Parquet output]
    I --> J[s3://msform-bronze/parquet/latest-imu-cares-form.parquet]
```

## AppFlow Details

- Flow name: `IMU-Cares`
- Description: `Flow to collect IMU Cares form submission. Collection to run every Monday`
- Region: `ap-southeast-1`
- Source type: `CustomConnector`
- Source profile: `Sharepoint-IT-Admin`
- Destination type: `S3`
- Destination bucket: `msform-bronze`
- Destination file type configured in AppFlow: `JSON`
- Aggregation: `SingleFile`
- Prefix type: `FILENAME`
- Prefix hierarchy: `EXECUTION_ID`
- Most recent recorded execution: `2026-03-25 16:01:29 +08:00`
- Most recent execution status: `Successful`

## Lambda Details

- Function name: `imucares-latest`
- Runtime: `python3.13`
- Handler: `lambda_function.lambda_handler`
- Memory: `512 MB`
- Timeout: `183 seconds`
- Architecture: `arm64`
- Layer: `AWSSDKPandas-Python313-Arm64:7`
- Log group: `/aws/lambda/imucares-latest`

## Data Handling Logic In Lambda

1. List all objects under `IMU-Cares/`.
2. Keep only files whose key ends with `.xlsx`.
3. Pick the object with the newest `LastModified` timestamp.
4. Download that object.
5. Read the spreadsheet with `pandas.read_excel(..., header=None, skiprows=1, engine="openpyxl")`.
6. Force exactly three output columns:
   `ResponderEmail`, `EventName`, `EventHours`
7. Drop the first row after load using `df.iloc[1:]`.
8. Drop fully empty columns and cast object columns to string.
9. Write the transformed dataset to Parquet.
10. Upload the Parquet file back to S3, overwriting the same target key each run.

## Observations And Risks

- The AppFlow API returned `flowStatus: Draft` on 2026-03-26, but execution records show successful runs through 2026-03-25. That is an observed mismatch and should be verified in the console before making operational assumptions.
- AppFlow is configured to write `JSON`, while the downstream Lambda reacts only to `.xlsx` object creation. The object listing shows `.xlsx` files present under `IMU-Cares/`, so the effective delivered artifact is currently Excel. This is another point worth validating in the AppFlow console.
- The Lambda always overwrites a single Parquet object: `parquet/latest-imu-cares-form.parquet`. This gives a latest-state dataset, not a historical partitioned dataset.
- The Lambda chooses the newest `.xlsx` across the whole `IMU-Cares/` prefix, not strictly the file that triggered the event. If multiple files are uploaded close together, the processed file may differ from the event object.
- The transformation assumes the Excel layout always maps cleanly to exactly three columns after the skipped rows.

## Evidence Files

- `aws-imu-cares/imucares-latest-lambda_function.py`
- `aws-imu-cares/imucares-latest-get-function.json`
- `aws-imu-cares/imu-cares-appflow-describe-flow.json`
- `aws-imu-cares/imu-cares-appflow-execution-records.json`
- `aws-imu-cares/msform-bronze-s3-notification.json`
- `aws-imu-cares/imucares-latest-lambda-policy.json`
