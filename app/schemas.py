from datetime import date, datetime

from pydantic import BaseModel, ConfigDict, Field

from .models import EventType, Status


class EquipmentCreate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    asset_code: str = Field(pattern=r"^[A-Z0-9][A-Z0-9-]{1,31}$")
    name: str = Field(min_length=1, max_length=200)
    lab_room: str = Field(min_length=1, max_length=50)
    status: Status = Status.DUE


class EquipmentUpdate(BaseModel):
    """asset_code is immutable (part of S3 keys); status changes go through /status."""

    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    name: str | None = Field(None, min_length=1, max_length=200)
    lab_room: str | None = Field(None, min_length=1, max_length=50)


class StatusUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    status: Status
    performed_by: str | None = Field(None, min_length=1, max_length=100)
    notes: str = Field("", max_length=2000)


class LogUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    event_date: date | None = None
    performed_by: str | None = Field(None, min_length=1, max_length=100)
    notes: str | None = Field(None, max_length=2000)


class LogOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    equipment_id: int
    event_type: EventType
    event_date: date
    performed_by: str
    notes: str
    s3_key: str | None
    created_at: datetime


class EquipmentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    asset_code: str
    name: str
    lab_room: str
    status: Status
    created_at: datetime
    updated_at: datetime


class EquipmentDetail(EquipmentOut):
    logs: list[LogOut]
