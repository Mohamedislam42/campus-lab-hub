"""Local development only: make a bearer token and its API_USERS entry.

    python scripts/local-token.py alice technician

Prints the token (give it to the client) and the line to add to API_USERS (only the hash is stored).
On EC2 use scripts/11-tokens.sh instead: tokens are created on the server and never printed.
"""
import hashlib
import secrets
import sys

name, role = (sys.argv[1:3] + ["dev", "technician"][len(sys.argv) - 1:])[:2]
if role not in ("viewer", "technician"):
    sys.exit("role must be viewer or technician")
token = "clh_" + secrets.token_hex(24)
print(f"token:     {token}")
print(f"API_USERS: {name}:{role}:{hashlib.sha256(token.encode()).hexdigest()}")
