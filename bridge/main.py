import hmac
import os
import sqlite3
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Literal

from fastapi import Depends, FastAPI, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, ConfigDict, Field

TOKEN = os.environ.get("UTBOT_BRIDGE_TOKEN", "")
if len(TOKEN) < 32:
    raise RuntimeError("Set UTBOT_BRIDGE_TOKEN to a random secret of at least 32 characters")
DB_PATH = Path(os.environ.get("UTBOT_DB_PATH", "./events.sqlite3"))
DB_PATH.parent.mkdir(parents=True, exist_ok=True)
bearer = HTTPBearer(auto_error=False)


class IncomingEvent(BaseModel):
    model_config = ConfigDict(extra="forbid")

    event_type: Literal["signal_buy", "signal_sell", "order_open", "order_close", "blocked"]
    message: str = Field(max_length=500)
    price: float | None = Field(default=None, gt=0)
    pnl: float | None = Field(default=None, ge=-1_000_000, le=1_000_000)
    demo_guard: bool


@asynccontextmanager
async def lifespan(_: FastAPI):
    with sqlite3.connect(DB_PATH) as db:
        db.execute(
            """CREATE TABLE IF NOT EXISTS events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                created_at TEXT NOT NULL,
                event_type TEXT NOT NULL,
                message TEXT NOT NULL,
                price REAL,
                pnl REAL,
                demo_guard INTEGER NOT NULL CHECK(demo_guard IN (0, 1))
            )"""
        )
    yield


app = FastAPI(title="UT Bot demo event bridge", docs_url=None, redoc_url=None, lifespan=lifespan)


def require_token(credentials: HTTPAuthorizationCredentials | None = Depends(bearer)) -> None:
    if credentials is None or credentials.scheme.lower() != "bearer" or not hmac.compare_digest(credentials.credentials, TOKEN):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid bearer token")


@app.get("/v1/status", dependencies=[Depends(require_token)])
def get_status():
    with sqlite3.connect(DB_PATH) as db:
        db.row_factory = sqlite3.Row
        rows = db.execute(
            "SELECT created_at, event_type, message, price, pnl, demo_guard FROM events ORDER BY id DESC LIMIT 50"
        ).fetchall()
    return {"events": [dict(row) for row in rows]}


@app.post("/v1/events", status_code=status.HTTP_202_ACCEPTED, dependencies=[Depends(require_token)])
def post_event(event: IncomingEvent):
    created_at = datetime.now(timezone.utc).isoformat()
    with sqlite3.connect(DB_PATH) as db:
        db.execute(
            "INSERT INTO events(created_at, event_type, message, price, pnl, demo_guard) VALUES (?, ?, ?, ?, ?, ?)",
            (created_at, event.event_type, event.message, event.price, event.pnl, int(event.demo_guard)),
        )
        db.execute("DELETE FROM events WHERE id NOT IN (SELECT id FROM events ORDER BY id DESC LIMIT 500)")
    return {"accepted": True, "created_at": created_at}
