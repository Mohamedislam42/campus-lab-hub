# R6 — Image/runtime quality improvements: measured comparison

Measured on 2026-12-17, Windows 11 + Docker Desktop (engine 29.10.2), local build.
All figures below are **measured**, not estimated.

## The two improvements in `Dockerfile`

1. **Multi-stage build on a slim base.** Dependencies are installed into a virtualenv in a
   `builder` stage; only that virtualenv and `app/` are copied into a `python:3.12-slim`
   runtime stage. Build tools and pip caches never reach the final image.
2. **Non-root execution.** The runtime stage creates `appuser` (UID 10001, no shell, no home)
   and switches to it with `USER appuser`.

Dependency caching also applies: `requirements.txt` is copied and installed before `app/`, so
code-only changes reuse the dependency layer.

## Baseline used for comparison

A single-stage image on the full `python:3.12` base, running as root (not part of the project):

```dockerfile
FROM python:3.12
WORKDIR /srv
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY app ./app
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

## Results

| Measurement | Baseline (single-stage, `python:3.12`, root) | Project image (multi-stage, slim, non-root) |
|---|---|---|
| Image size (`docker image inspect -f '{{.Size}}'`) | 1,820,164,156 bytes (1.82 GB) | 336,364,839 bytes (336 MB) — **81.5 % smaller** |
| Runtime user (`docker image inspect -f '{{.Config.User}}'`) | root (empty) | `appuser` |
| Cold build, no cache | 349 s | 158 s |
| Rebuild after a code-only change (deps layer cached) | — | 3 s |

Note: cold build times include base-image downloads over the same connection and vary with
network speed; the image sizes and runtime user are exact.

## Commands to reproduce

```bash
docker compose build
docker build -f Dockerfile.singlestage -t campus-lab-hub-app:baseline .
docker image ls campus-lab-hub-app
docker image inspect -f '{{.Config.User}}' campus-lab-hub-app:latest
```
