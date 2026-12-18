"""Who is calling: per-user bearer tokens (MCP, agent, API clients) or the shared staff token (web UI).

Tokens are never stored: API_USERS holds "name:role:sha256(token)" entries, comma separated.
Roles: viewer (read-only) and technician (read + write).
"""

import hashlib
import logging
import secrets
from dataclasses import dataclass

from fastapi import Header, HTTPException

from . import config

log = logging.getLogger("uvicorn.error")
ROLES = ("viewer", "technician")


@dataclass(frozen=True)
class User:
    name: str
    role: str
    personal: bool  # True for a per-user bearer token, False for the shared staff token

    @property
    def can_write(self) -> bool:
        return self.role == "technician"


def parse_users(raw: str) -> dict[str, User]:
    users: dict[str, User] = {}
    for entry in filter(None, (e.strip() for e in raw.split(","))):
        try:
            name, role, digest = entry.split(":")
        except ValueError:
            log.error("API_USERS: skipping malformed entry")
            continue
        if role not in ROLES or len(digest) != 64:
            log.error("API_USERS: skipping entry for %s (bad role or hash)", name)
            continue
        users[digest.lower()] = User(name, role, personal=True)
    return users


USERS = parse_users(config.API_USERS)


def lookup_bearer(token: str) -> User | None:
    digest = hashlib.sha256(token.encode()).hexdigest()
    # constant-time compare against every entry so timing does not reveal a partial match
    found = None
    for known, user in USERS.items():
        if secrets.compare_digest(digest, known):
            found = user
    return found


def optional_user(
    authorization: str = Header(default=""), x_staff_token: str = Header(default="")
) -> User | None:
    scheme, _, token = authorization.partition(" ")
    if authorization:
        if scheme.lower() != "bearer" or not token.strip():
            raise HTTPException(401, "Authorization header must be: Bearer <token>",
                                headers={"WWW-Authenticate": "Bearer"})
        user = lookup_bearer(token.strip())
        if user is None:
            raise HTTPException(401, "invalid token", headers={"WWW-Authenticate": "Bearer"})
        return user
    if x_staff_token:
        if config.STAFF_TOKEN and secrets.compare_digest(
            x_staff_token.encode(), config.STAFF_TOKEN.encode()
        ):
            return User("staff", "technician", personal=False)
        raise HTTPException(401, "invalid X-Staff-Token")
    return None


def current_user(
    authorization: str = Header(default=""), x_staff_token: str = Header(default="")
) -> User:
    user = optional_user(authorization, x_staff_token)
    if user is None:
        raise HTTPException(401, "missing credentials: send Authorization: Bearer <token>",
                            headers={"WWW-Authenticate": "Bearer"})
    return user


def writer(
    authorization: str = Header(default=""), x_staff_token: str = Header(default="")
) -> User:
    user = current_user(authorization, x_staff_token)
    if not user.can_write:
        raise HTTPException(403, f"role '{user.role}' is read-only")
    return user
