import asyncio
import hashlib
import os
import secrets
import time
from contextlib import asynccontextmanager
from dataclasses import dataclass

from fastapi import Depends, FastAPI, HTTPException, Request

from .live import LiveCoach

MAX_FRAME_BYTES = 2 * 1024 * 1024
MAX_SESSIONS = 64
SESSION_TTL = 15 * 60
MIN_FRAME_INTERVAL = 0.5


@dataclass
class Session:
    last_activity: float
    last_attempt: float | None = None
    last_digest: bytes | None = None
    frames_received: int = 0
    duplicate_frames: int = 0
    last_frame_at: float | None = None
    last_frame_bytes: int | None = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    token = os.environ.get("TFT_API_TOKEN", "").strip()
    if not token:
        raise RuntimeError("Set TFT_API_TOKEN before starting the backend.")
    app.state.token = token.encode()
    app.state.sessions = {}
    coach = LiveCoach(os.environ.get("TFT_RTSP_URL", "").strip())
    app.state.live_coach = coach
    app.state.android_session = None
    app.state.android_coach = None
    app.state.android_task = None
    tasks = [asyncio.create_task(coach.ingest()), asyncio.create_task(coach.analyze())] if coach.source else []
    try:
        yield
    finally:
        if app.state.android_task is not None:
            tasks.append(app.state.android_task)
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


app = FastAPI(title="WusDev TFT Coach", version="0.1.0", lifespan=lifespan)


async def require_token(request: Request) -> None:
    scheme, _, received = request.headers.get("authorization", "").partition(" ")
    if scheme.lower() != "bearer" or not secrets.compare_digest(received.encode(), request.app.state.token):
        raise HTTPException(401, "Invalid API token", headers={"WWW-Authenticate": "Bearer"})


def active_sessions(request: Request) -> dict[str, Session]:
    sessions = request.app.state.sessions
    now = time.monotonic()
    for session_id, session in list(sessions.items()):
        if now - session.last_activity >= SESSION_TTL:
            del sessions[session_id]
    return sessions


def require_session(request: Request) -> Session:
    session = active_sessions(request).get(request.headers.get("x-session-id", ""))
    if session is None:
        raise HTTPException(404, "Session missing or expired")
    return session


@app.get("/health")
async def health():
    return {"status": "ok", "phase": 1}


@app.post("/api/session", status_code=201, dependencies=[Depends(require_token)])
async def create_session(request: Request):
    sessions = active_sessions(request)
    if len(sessions) >= MAX_SESSIONS:
        raise HTTPException(429, "Session limit reached")
    session_id = secrets.token_urlsafe(24)
    sessions[session_id] = Session(last_activity=time.monotonic())
    return {"session_id": session_id, "expires_after_seconds": SESSION_TTL}


@app.post("/api/frame", dependencies=[Depends(require_token)])
async def receive_frame(request: Request):
    session = require_session(request)
    if request.headers.get("content-type", "").split(";", 1)[0].strip().lower() != "image/jpeg":
        raise HTTPException(415, "Expected image/jpeg")

    now = time.monotonic()
    if session.last_attempt is not None and now - session.last_attempt < MIN_FRAME_INTERVAL:
        raise HTTPException(429, "Frame rate exceeded", headers={"Retry-After": "1"})
    session.last_attempt = now
    session.last_activity = now

    body = bytearray()
    async for chunk in request.stream():
        if len(body) + len(chunk) > MAX_FRAME_BYTES:
            raise HTTPException(413, "Frame too large")
        body.extend(chunk)
    if not body.startswith(b"\xff\xd8\xff") or not body.endswith(b"\xff\xd9"):
        raise HTTPException(422, "Invalid JPEG markers")

    if request.headers.get("x-tft-source") == "android":
        offer_android_frame(request, bytes(body))
    digest = hashlib.sha256(body).digest()
    duplicate = digest == session.last_digest
    session.last_activity = time.monotonic()
    session.last_frame_at = time.time()
    session.last_frame_bytes = len(body)
    if duplicate:
        session.duplicate_frames += 1
    else:
        session.frames_received += 1
        session.last_digest = digest
    return {"accepted": True, "duplicate": duplicate}


def offer_android_frame(request: Request, frame: bytes):
    state = request.app.state
    if state.live_coach.source:
        raise HTTPException(409, "RTSP mode is active")
    session_id = request.headers["x-session-id"]
    coach = state.android_coach
    if state.android_session != session_id:
        if coach is not None and time.monotonic() - coach.last_frame < 12:
            raise HTTPException(409, "Another Android capture is active")
        if state.android_task is not None:
            state.android_task.cancel()
        coach = LiveCoach()
        state.android_coach = coach
        state.android_session = session_id
        state.android_task = asyncio.create_task(coach.analyze())
    coach.offer_frame(frame, jpeg=True)


@app.get("/api/status", dependencies=[Depends(require_token)])
async def status(request: Request):
    if request.headers.get("x-session-id"):
        sessions = [require_session(request)]
    else:
        sessions = list(active_sessions(request).values())
    latest = max((session for session in sessions if session.last_frame_at is not None),
                 key=lambda session: session.last_frame_at, default=None)
    return {
        "phase": 1,
        "sessions": len(sessions),
        "frames_received": sum(session.frames_received for session in sessions),
        "duplicate_frames": sum(session.duplicate_frames for session in sessions),
        "last_frame_at": latest.last_frame_at if latest else None,
        "last_frame_bytes": latest.last_frame_bytes if latest else None,
    }


@app.get("/api/advice", dependencies=[Depends(require_token)])
async def advice(request: Request):
    require_session(request)
    state = request.app.state
    if state.android_session == request.headers.get("x-session-id"):
        return {"phase": 1, **state.android_coach.snapshot()}
    return {"phase": 1, "status": "Chờ ảnh từ Android", "advice": None, "summary": None}


@app.get("/api/live/advice", dependencies=[Depends(require_token)])
async def live_advice(request: Request):
    return request.app.state.live_coach.snapshot()
