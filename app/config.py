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
# Per-user bearer tokens, stored as hashes: "name:role:sha256hex,..." (see scripts/11-tokens.sh)
API_USERS = os.getenv("API_USERS", "")
# AI agent (bonus): MCP endpoint inside the Docker network, and the Gemini model
MCP_URL = os.getenv("MCP_URL", "http://mcp:8001/mcp")
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "")
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
AGENT_MAX_STEPS = int(os.getenv("AGENT_MAX_STEPS", "8"))
S3_BUCKET = os.getenv("S3_BUCKET", "")
AWS_REGION = os.getenv("AWS_REGION", "us-east-1")
PRESIGN_EXPIRY = int(os.getenv("PRESIGN_EXPIRY", "300"))
MAX_UPLOAD_BYTES = 10 * 1024 * 1024
