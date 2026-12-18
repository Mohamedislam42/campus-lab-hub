"""Load synthetic demo data. Safe to re-run: existing asset codes are skipped.

Usage: docker compose exec app python -m app.seed
"""

from datetime import date, timedelta

from sqlalchemy import select

from .db import Base, SessionLocal, engine
from .models import CalibrationLog, Equipment, EventType, Status

ITEMS = [
    ("OSC-001", "Digital Oscilloscope 100 MHz", "LAB-101", Status.CALIBRATED),
    ("OSC-002", "Digital Oscilloscope 200 MHz", "LAB-101", Status.DUE),
    ("DMM-001", "Bench Multimeter 6.5 digit", "LAB-101", Status.CALIBRATED),
    ("PSU-001", "Triple Output Power Supply", "LAB-102", Status.MAINTENANCE),
    ("BAL-001", "Analytical Balance 0.1 mg", "LAB-201", Status.CALIBRATED),
    ("PHM-001", "Bench pH Meter", "LAB-201", Status.DUE),
    ("CEN-001", "Refrigerated Centrifuge", "LAB-202", Status.OUT_OF_SERVICE),
    ("SPC-001", "UV-Vis Spectrophotometer", "LAB-202", Status.CALIBRATED),
]


def main() -> None:
    Base.metadata.create_all(engine)
    added = 0
    with SessionLocal() as db:
        existing = set(db.scalars(select(Equipment.asset_code)))
        for n, (code, name, room, status) in enumerate(ITEMS):
            if code in existing:
                continue
            calibrated = date.today() - timedelta(days=200 + 10 * n)
            item = Equipment(asset_code=code, name=name, lab_room=room, status=status)
            events = [(EventType.CALIBRATION, 0, "Synthetic record: annual calibration")]
            if status in (Status.MAINTENANCE, Status.OUT_OF_SERVICE):
                events.append((EventType.REPAIR, 150, "Synthetic record: sent for repair"))
            if status != Status.CALIBRATED:
                events.append((EventType.STATUS_CHANGE, 151, f"CALIBRATED -> {status.value}"))
            for event_type, days, notes in events:
                item.logs.append(
                    CalibrationLog(
                        event_type=event_type,
                        event_date=calibrated + timedelta(days=days),
                        performed_by="Demo Technician",
                        notes=notes,
                    )
                )
            db.add(item)
            added += 1
        db.commit()
    print(f"seed: {added} equipment added, {len(ITEMS) - added} already present")


if __name__ == "__main__":
    main()
