"""S3 access. Credentials come only from boto3's default chain (instance profile on EC2)."""

import re
import threading
import uuid
from pathlib import PurePosixPath

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

from . import config

# extension -> (content type, magic bytes)
ALLOWED = {
    ".pdf": ("application/pdf", b"%PDF-"),
    ".png": ("image/png", b"\x89PNG\r\n\x1a\n"),
    ".jpg": ("image/jpeg", b"\xff\xd8\xff"),
    ".jpeg": ("image/jpeg", b"\xff\xd8\xff"),
}


class StorageError(Exception):
    """S3 is unavailable, unconfigured or refused the request."""


class InvalidFile(Exception):
    """The uploaded file is not an acceptable certificate."""


_client = None
_lock = threading.Lock()


def _s3():
    global _client
    if not config.S3_BUCKET:
        raise StorageError("S3_BUCKET is not set")
    with _lock:
        if _client is None:
            session = boto3.Session(region_name=config.AWS_REGION)
            # Only cache a client that has credentials, so a late instance profile still works.
            if session.get_credentials() is None:
                raise StorageError("no AWS credentials")
            _client = session.client(
                "s3",
                config=Config(
                    signature_version="s3v4",
                    s3={"addressing_style": "virtual"},
                    connect_timeout=3,
                    read_timeout=10,
                    retries={"total_max_attempts": 2},
                ),
            )
        return _client


def _call(method: str, **kwargs):
    try:
        return getattr(_s3(), method)(**kwargs)
    except ClientError as exc:
        raise StorageError(f"S3 error: {exc.response['Error']['Code']}") from exc
    except BotoCoreError as exc:
        raise StorageError(f"S3 error: {type(exc).__name__}") from exc


def validate(filename: str, body: bytes) -> str:
    """Return the file's extension, or raise InvalidFile."""
    ext = PurePosixPath(filename).suffix.lower()
    if ext not in ALLOWED:
        raise InvalidFile("only PDF, JPG and PNG files are accepted")
    if len(body) > config.MAX_UPLOAD_BYTES:
        raise InvalidFile("file exceeds 10 MB")
    if not body.startswith(ALLOWED[ext][1]):
        raise InvalidFile("file content does not match its extension")
    return ext


def new_key(asset_code: str, filename: str) -> str:
    base = re.split(r"[\\/]", filename)[-1]
    safe = re.sub(r"[^A-Za-z0-9._-]", "_", base)[-100:]
    return f"certificates/{asset_code}/{uuid.uuid4()}_{safe}"


def check_bucket() -> None:
    _call("head_bucket", Bucket=config.S3_BUCKET)


def upload(key: str, body: bytes) -> None:
    content_type = ALLOWED[PurePosixPath(key).suffix.lower()][0]
    _call("put_object", Bucket=config.S3_BUCKET, Key=key, Body=body, ContentType=content_type)


def presign(key: str, version_id: str | None = None) -> str:
    params = {"Bucket": config.S3_BUCKET, "Key": key}
    if version_id:
        params["VersionId"] = version_id
    return _call(
        "generate_presigned_url",
        ClientMethod="get_object",
        Params=params,
        ExpiresIn=config.PRESIGN_EXPIRY,
    )


def list_versions(key: str) -> list[dict]:
    page = _call("list_object_versions", Bucket=config.S3_BUCKET, Prefix=key)
    return [
        {
            "version_id": v["VersionId"],
            "is_latest": v["IsLatest"],
            "last_modified": v["LastModified"].isoformat(),
            "size": v["Size"],
        }
        for v in page.get("Versions", [])
        if v["Key"] == key
    ]
