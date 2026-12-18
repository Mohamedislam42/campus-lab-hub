import enum
from datetime import date, datetime

from sqlalchemy import Date, DateTime, Enum, ForeignKey, String, Text, func
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .db import Base


class Status(str, enum.Enum):
    CALIBRATED = "CALIBRATED"
    DUE = "DUE"
    MAINTENANCE = "MAINTENANCE"
    OUT_OF_SERVICE = "OUT_OF_SERVICE"


class EventType(str, enum.Enum):
    CALIBRATION = "CALIBRATION"
    REPAIR = "REPAIR"
    STATUS_CHANGE = "STATUS_CHANGE"


class Equipment(Base):
    __tablename__ = "equipment"

    id: Mapped[int] = mapped_column(primary_key=True)
    asset_code: Mapped[str] = mapped_column(String(32), unique=True)
    name: Mapped[str] = mapped_column(String(200))
    lab_room: Mapped[str] = mapped_column(String(50), index=True)
    status: Mapped[Status] = mapped_column(Enum(Status, name="equipment_status"), index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )
    logs: Mapped[list["CalibrationLog"]] = relationship(
        back_populates="equipment",
        order_by="CalibrationLog.event_date.desc(), CalibrationLog.id.desc()",
    )


class CalibrationLog(Base):
    __tablename__ = "calibration_logs"

    id: Mapped[int] = mapped_column(primary_key=True)
    equipment_id: Mapped[int] = mapped_column(ForeignKey("equipment.id"), index=True)
    event_type: Mapped[EventType] = mapped_column(Enum(EventType, name="event_type"))
    event_date: Mapped[date] = mapped_column(Date)
    performed_by: Mapped[str] = mapped_column(String(100))
    notes: Mapped[str] = mapped_column(Text, default="")
    s3_key: Mapped[str | None] = mapped_column(String(512))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    equipment: Mapped[Equipment] = relationship(back_populates="logs")
