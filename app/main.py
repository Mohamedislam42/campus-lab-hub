import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import Depends, FastAPI, Request
from fastapi.responses import HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from sqlalchemy import text
from sqlalchemy.orm import Session

from . import agent, api, config, storage
from .db import Base, engine, get_db
from .models import Status

log = logging.getLogger("uvicorn.error")
HERE = Path(__file__).parent
templates = Jinja2Templates(HERE / "templates")


@asynccontextmanager
async def lifespan(_: FastAPI):
    Base.metadata.create_all(engine)
    yield


app = FastAPI(title="Campus Lab Equipment & Calibration Hub", lifespan=lifespan)
app.mount("/static", StaticFiles(directory=HERE / "static"), name="static")
app.include_router(api.router)
app.include_router(agent.router)


@app.middleware("http")
async def limit_request_size(request: Request, call_next):
    # 1 MB headroom for multipart framing; the exact 10 MB file limit is enforced in storage.validate
    length = request.headers.get("content-length", "")
    if length.isdigit() and int(length) > config.MAX_UPLOAD_BYTES + 1024 * 1024:
        return JSONResponse({"detail": "file exceeds 10 MB"}, status_code=413)
    return await call_next(request)


@app.exception_handler(storage.StorageError)
def on_storage_error(_: Request, exc: storage.StorageError):
    log.warning("storage: %s", exc)
    return JSONResponse({"detail": f"certificate storage unavailable ({exc})"}, status_code=503)


@app.exception_handler(storage.InvalidFile)
def on_invalid_file(_: Request, exc: storage.InvalidFile):
    return JSONResponse({"detail": str(exc)}, status_code=422)


@app.get("/health")
def health():
    """503 only when the DB is down; an S3 problem is reported as degraded with HTTP 200."""
    result = {"status": "ok", "db": "ok", "s3": "ok"}
    try:
        storage.check_bucket()
    except Exception as exc:
        log.warning("health: s3 degraded: %s", exc)
        result.update(status="degraded", s3="degraded")
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
    except Exception as exc:
        log.error("health: db down: %s", exc)
        result.update(status="down", db="down")
    return JSONResponse(result, status_code=503 if result["db"] == "down" else 200)


# ---------- HTML pages ----------


@app.get("/", response_class=HTMLResponse, include_in_schema=False)
def search_page(
    request: Request,
    asset_code: str = "",
    lab_room: str = "",
    status: str = "",
    db: Session = Depends(get_db),
):
    chosen = Status(status) if status in Status.__members__ else None
    context = {
        "items": api.search_equipment(db, asset_code.strip(), lab_room.strip(), chosen),
        "asset_code": asset_code,
        "lab_room": lab_room,
        "status": status,
        "statuses": list(Status),
    }
    return templates.TemplateResponse(request, "search.html", context)


@app.get("/ui/equipment/{equipment_id}", response_class=HTMLResponse, include_in_schema=False)
def detail_page(request: Request, equipment_id: int, db: Session = Depends(get_db)):
    item = api.get_equipment_or_404(db, equipment_id)
    return templates.TemplateResponse(
        request, "detail.html", {"item": item, "statuses": list(Status)}
    )


@app.get("/ui/staff", response_class=HTMLResponse, include_in_schema=False)
def staff_page(request: Request):
    return templates.TemplateResponse(request, "staff.html", {"statuses": list(Status)})


@app.get("/ui/agent", response_class=HTMLResponse, include_in_schema=False)
def agent_page(request: Request):
    return templates.TemplateResponse(request, "agent.html", {"model": config.GEMINI_MODEL})
