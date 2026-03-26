import boto3
import pandas as pd
import io
import traceback

s3 = boto3.client("s3")

BUCKET = "msform-bronze"
SOURCE_PREFIX = "IMU-Cares/"
TARGET_KEY = "parquet/latest-imu-cares-form.parquet"

# Define the exact column names you want
FIXED_COLUMNS = ["ResponderEmail", "EventName", "EventHours"]

def get_latest_xlsx(bucket, prefix):
    paginator = s3.get_paginator("list_objects_v2")
    pages = paginator.paginate(Bucket=bucket, Prefix=prefix)

    latest_file = None
    latest_modified = None

    for page in pages:
        if "Contents" in page:
            for obj in page["Contents"]:
                key = obj["Key"]
                if key.lower().endswith(".xlsx"):
                    if latest_modified is None or obj["LastModified"] > latest_modified:
                        latest_modified = obj["LastModified"]
                        latest_file = key
    return latest_file

def clean_dataframe(df):
    # Drop completely empty columns
    df = df.dropna(axis=1, how="all")
    # Convert object/mixed columns to string safely
    for col in df.columns:
        if isinstance(df[col], pd.Series) and df[col].dtype == "object":
            df[col] = df[col].astype(str)
    return df

def lambda_handler(event, context):
    try:
        # Find latest Excel file
        latest_key = get_latest_xlsx(BUCKET, SOURCE_PREFIX)
        if not latest_key:
            print("No .xlsx files found.")
            return {"statusCode": 404, "body": "No .xlsx files found."}

        source_path = f"s3://{BUCKET}/{latest_key}"
        destination_path = f"s3://{BUCKET}/{TARGET_KEY}"

        print(f"SOURCE FILE: {source_path}")
        print(f"DESTINATION FILE: {destination_path}")

        # Download Excel
        response = s3.get_object(Bucket=BUCKET, Key=latest_key)
        excel_data = response["Body"].read()

        # Read Excel WITHOUT using first row as header
        df = pd.read_excel(io.BytesIO(excel_data), header=None, skiprows=1, engine="openpyxl")

        # Assign fixed column names
        df.columns = FIXED_COLUMNS

        # Remove the first row (original Excel header)
        df = df.iloc[1:].reset_index(drop=True)

        # Clean dataframe
        df = clean_dataframe(df)

        # Convert to Parquet in memory
        buffer = io.BytesIO()
        df.to_parquet(buffer, index=False, engine="pyarrow")
        buffer.seek(0)

        # Upload to S3 (overwrite)
        s3.upload_fileobj(buffer, BUCKET, TARGET_KEY)

        print("SUCCESS: Parquet file written successfully.")
        print(f"OUTPUT LOCATION: {destination_path}")

        return {"statusCode": 200, "body": f"Successfully converted {source_path} to {destination_path}"}

    except Exception as e:
        print("ERROR OCCURRED")
        print(traceback.format_exc())
        return {"statusCode": 500, "body": str(e)}
