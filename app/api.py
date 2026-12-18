import secrets
from datetime import date

from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, UploadFile
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from . import config, storage
from .db import get_db
from .models import CalibrationLog, Equipment, EventType, Status
from .schemas import (
    EquipmentCreate,
    EquipmentDetail,
    EquipmentOut,
    EquipmentUpdate,
    LogOut,
    LogUpdate,
    StatusUpdate,
)

router = APIRouter()


def require_staff(x_staff_token: str = Header(default="")) -> None:
    if not config.STAFF_TOKEN:
        raise HTTPException(503, "STAFF_TOKEN is not configured")
    if not secrets.compare_digest(x_staff_token.encode(), config.STAFF_TOKEN.encode()):
        raise HTTPException(401, "invalid or missing X-Staff-Token")


staff = [Depends(require_staff)]


def get_equipment_or_404(db: Session, equipment_id: int, lock: bool = False) -> Equipment:
    item = db.get(Equipment, equipment_id, with_for_update=lock)
    if item is None:
        raise HTTPException(404, "equipment not found")
    return item


def get_log_or_404(db: Session, log_id: int) -> CalibrationLog:
    log = db.get(CalibrationLog, log_id)
    if log is None:
        raise HTTPException(404, "log not found")
    return log


def get_key_or_404(db: Session, log_id: int) -> str:
    key = get_log_or_404(db, log_id).s3_key
    if not key:
        raise HTTPException(404, "this log has no certificate")
    return key


def search_equipment(db: Session, asset_code: str, lab_room: str, status: Status | None):
    query = select(Equipment).order_by(Equipment.asset_code)
    if asset_code:
        query = query.where(Equipment.asset_code.icontains(asset_code, autoescape=True))
    if lab_room:
        query = query.where(Equipment.lab_room.icontains(lab_room, autoescape=True))
    if status:
        query = query.where(Equipment.status == status)
    return db.scalars(query).all()


def read_file(file: UploadFile) -> tuple[bytes, str]:
    body = file.file.read(config.MAX_UPLOAD_BYTES + 1)
    return body, storage.validate(file.filename or "", body)


# ---------- viewer endpoints (no login) ----------


@router.get("/equipment", response_model=list[EquipmentOut])
def list_equipment(
    asset_code: str = "",
    lab_room: str = "",
    status: Status | None = None,
    db: Session = Depends(get_db),
):
    return search_equipment(db, asset_code, lab_room, status)


@router.get("/equipment/{equipment_id}", response_model=EquipmentDetail)
def get_equipment(equipment_id: int, db: Session = Depends(get_db)):
    return get_equipment_or_404(db, equipment_id)


@router.get("/logs/{log_id}/certificate")
def get_certificate(log_id: int, version_id: str | None = None, db: Session = Depends(get_db)):
    key = get_key_or_404(db, log_id)
    return {"url": storage.presign(key, version_id), "expires_in": config.PRESIGN_EXPIRY}


@router.get("/logs/{log_id}/certificate/versions")
def get_certificate_versions(log_id: int, db: Session = Depends(get_db)):
    key = get_key_or_404(db, log_id)
    return {"key": key, "versions": storage.list_versions(key)}


# ---------- staff endpoints (X-Staff-Token) ----------


@router.post("/equipment", response_model=EquipmentOut, status_code=201, dependencies=staff)
def create_equipment(data: EquipmentCreate, db: Session = Depends(get_db)):
    item = Equipment(**data.model_dump())
    db.add(item)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "asset_code already exists")
    db.refresh(item)
    return item


@router.patch("/equipment/{equipment_id}", response_model=EquipmentOut, dependencies=staff)
def update_equipment(equipment_id: int, data: EquipmentUpdate, db: Session = Depends(get_db)):
    item = get_equipment_or_404(db, equipment_id)
    for field, value in data.model_dump(exclude_none=True).items():
        setattr(item, field, value)
    db.commit()
    db.refresh(item)
    return item


@router.post("/equipment/{equipment_id}/status", response_model=EquipmentDetail, dependencies=staff)
def update_status(equipment_id: int, data: StatusUpdate, db: Session = Depends(get_db)):
    item = get_equipment_or_404(db, equipment_id, lock=True)
    if item.status == data.status:
        raise HTTPException(409, f"status is already {data.status.value}")
    change = f"{item.status.value} -> {data.status.value}"
    item.status = data.status
    db.add(
        CalibrationLog(
            equipment_id=item.id,
            event_type=EventType.STATUS_CHANGE,
            event_date=date.today(),
            performed_by=data.performed_by,
            notes=f"{change}: {data.notes}" if data.notes else change,
        )
    )
    db.commit()
    db.refresh(item)
    return item


@router.post(
    "/equipment/{equipment_id}/logs", response_model=LogOut, status_code=201, dependencies=staff
)
def create_log(
    equipment_id: int,
    event_type: EventType = Form(),
    event_date: date = Form(),
    performed_by: str = Form(min_length=1, max_length=100),
    notes: str = Form("", max_length=2000),
    file: UploadFile | None = File(None),
    db: Session = Depends(get_db),
):
    if event_type == EventType.STATUS_CHANGE:
        raise HTTPException(422, "use POST /equipment/{id}/status to change status")
    item = get_equipment_or_404(db, equipment_id)
    key = None
    if file is not None and file.filename:
        body, _ = read_file(file)
        key = storage.new_key(item.asset_code, file.filename)
        storage.upload(key, body)  # upload first: metadata is saved only if S3 accepted the file
    log = CalibrationLog(
        equipment_id=item.id,
        event_type=event_type,
        event_date=event_date,
        performed_by=performed_by,
        notes=notes,
        s3_key=key,
    )
    db.add(log)
    db.commit()
    db.refresh(log)
    return log


@router.patch("/logs/{log_id}", response_model=LogOut, dependencies=staff)
def update_log(log_id: int, data: LogUpdate, db: Session = Depends(get_db)):
    log = get_log_or_404(db, log_id)
    if log.event_type == EventType.STATUS_CHANGE:
        raise HTTPException(409, "STATUS_CHANGE entries cannot be edited")
    for field, value in data.model_dump(exclude_none=True).items():
        setattr(log, field, value)
    db.commit()
    return log


@router.put("/logs/{log_id}/certificate", response_model=LogOut, dependencies=staff)
def put_certificate(log_id: int, file: UploadFile = File(), db: Session = Depends(get_db)):
    """Re-upload to the log's existing key (new S3 version), or attach a first certificate."""
    log = get_log_or_404(db, log_id)
    if log.event_type == EventType.STATUS_CHANGE:
        raise HTTPException(409, "STATUS_CHANGE entries cannot have a certificate")
    body, ext = read_file(file)
    key = log.s3_key or storage.new_key(log.equipment.asset_code, file.filename)
    if not key.lower().endswith(ext):
        raise HTTPException(422, "replacement must have the same file type as the original")
    storage.upload(key, body)
    log.s3_key = key
    db.commit()
    return log
