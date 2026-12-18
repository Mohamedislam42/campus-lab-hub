import os

from sqlalchemy import URL

DATABASE_URL = os.getenv("DATABASE_URL") or URL.create(
    "postgresql+psycopg",
    username=os.getenv("POSTGRES_USER", "labhub"),
    password=os.getenv("POSTGRES_PASSWORD", ""),
    host=os.getenv("DB_HOST", "db"),
    port=int(os.getenv("DB_PORT", "5432")),
    database=os.getenv("POSTGRES_DB", "labhub"),
)
STAFF_TOKEN = os.getenv("STAFF_TOKEN", "")
S3_BUCKET = os.getenv("S3_BUCKET", "")
AWS_REGION = os.getenv("AWS_REGION", "us-east-1")
PRESIGN_EXPIRY = int(os.getenv("PRESIGN_EXPIRY", "300"))
MAX_UPLOAD_BYTES = 10 * 1024 * 1024
