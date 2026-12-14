"""campus-app HTTP API (FastAPI)."""

import html
import logging
import socket
import sys
import time
import uuid
from contextlib import asynccontextmanager

from fastapi import FastAPI, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, JSONResponse, Response
from prometheus_client import CONTENT_TYPE_LATEST, CollectorRegistry, Counter, Gauge, Histogram, generate_latest
from pydantic import BaseModel, Field
from sqlalchemy import select

from .analytics import Analytics
from .config import ConfigError, Settings, load_settings
from .db import Database, Route
from .logs import setup_logging
from .security import check_password
from .storage import make_storage

log = logging.getLogger("campus")
HOSTNAME = socket.gethostname()


class RouteIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    description: str = Field(default="", max_length=5000)


class RouteOut(RouteIn):
    id: int
    created_at: str
    attachment_name: str | None = None


class PasswordIn(BaseModel):
    password: str


def to_out(route: Route) -> RouteOut:
    return RouteOut(
        id=route.id,
        title=route.title,
        description=route.description,
        created_at=route.created_at.isoformat(),
        attachment_name=route.attachment_name,
    )


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or load_settings()
    setup_logging(settings.log_level, settings.log_format, settings.secrets)

    db = Database(settings.db_url)
    storage = make_storage(settings.storage_backend, settings.bucket)

    registry = CollectorRegistry()
    requests_total = Counter("http_requests_total", "HTTP requests", ["method", "route", "status"], registry=registry)
    latency = Histogram("http_request_duration_seconds", "Request latency", ["method", "route"], registry=registry)
    routes_total = Gauge("routes_total", "Routes stored in the database", registry=registry)
    db_up = Gauge("db_up", "1 if the database answers", registry=registry)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        db.create_schema()
        app.state.analytics = Analytics(settings.clickhouse_url, settings.app_owner)
        log.info("started", extra={"event": "startup"})
        log.info("db=%s storage=%s version=%s", settings.db_engine, settings.storage_backend, settings.app_version)
        yield
        db.engine.dispose()
        log.info("stopped", extra={"event": "shutdown"})

    app = FastAPI(title=settings.app_name, version=settings.app_version, lifespan=lifespan)

    @app.middleware("http")
    async def observe(request: Request, call_next):
        request_id = request.headers.get("x-request-id") or uuid.uuid4().hex[:16]
        start = time.perf_counter()
        status = 500
        try:
            response = await call_next(request)
            status = response.status_code
            response.headers["x-request-id"] = request_id
            return response
        finally:
            elapsed = time.perf_counter() - start
            route = getattr(request.scope.get("route"), "path", "unmatched")
            requests_total.labels(request.method, route, str(status)).inc()
            latency.labels(request.method, route).observe(elapsed)
            if route != "/metrics":
                log.info(
                    "request",
                    extra={
                        "request_id": request_id,
                        "method": request.method,
                        "path": request.url.path,
                        "status": status,
                        "duration_ms": round(elapsed * 1000, 1),
                    },
                )

    @app.get("/", response_class=HTMLResponse)
    def home():
        return (
            f"<!doctype html><title>{html.escape(settings.app_name)}</title>"
            f"<h1>{html.escape(settings.app_name)}</h1>"
            f"<p>Owner: <b>{html.escape(settings.app_owner)}</b></p>"
            f"<p>Version {html.escape(settings.app_version)} · served by {html.escape(HOSTNAME)}</p>"
        )

    @app.get("/info")
    def info():
        return {
            "app": settings.app_name,
            "owner": settings.app_owner,
            "version": settings.app_version,
            "git_sha": settings.git_sha,
            "hostname": HOSTNAME,
            "db_engine": settings.db_engine,
            "storage_backend": settings.storage_backend,
            "analytics": app.state.analytics.enabled,
        }

    @app.get("/healthz")
    def healthz():
        return {"status": "ok"}

    @app.get("/readyz")
    def readyz():
        checks = {"db": db.ping(), "storage": storage.check()}
        code = 200 if all(checks.values()) else 503
        return JSONResponse({"ready": code == 200, "checks": checks}, status_code=code)

    @app.get("/metrics")
    def metrics():
        up = db.ping()
        db_up.set(1 if up else 0)
        if up:
            routes_total.set(db.count_routes())
        return Response(generate_latest(registry), media_type=CONTENT_TYPE_LATEST)

    @app.get("/api/routes", response_model=list[RouteOut])
    def list_routes(limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0)):
        with db.session() as s:
            rows = s.scalars(select(Route).order_by(Route.id).limit(limit).offset(offset)).all()
            return [to_out(i) for i in rows]

    @app.post("/api/routes", response_model=RouteOut, status_code=201)
    def create_route(body: RouteIn):
        with db.session() as s:
            route = Route(title=body.title, description=body.description)
            s.add(route)
            s.commit()
            app.state.analytics.record("create", route.id)
            return to_out(route)

    def get_or_404(s, route_id: int) -> Route:
        route = s.get(Route, route_id)
        if not route:
            raise HTTPException(404, "route not found")
        return route

    @app.get("/api/routes/{route_id}", response_model=RouteOut)
    def get_route(route_id: int):
        with db.session() as s:
            return to_out(get_or_404(s, route_id))

    @app.put("/api/routes/{route_id}", response_model=RouteOut)
    def update_route(route_id: int, body: RouteIn):
        with db.session() as s:
            route = get_or_404(s, route_id)
            route.title, route.description = body.title, body.description
            s.commit()
            app.state.analytics.record("update", route.id)
            return to_out(route)

    @app.delete("/api/routes/{route_id}", status_code=204)
    def delete_route(route_id: int):
        with db.session() as s:
            s.delete(get_or_404(s, route_id))
            s.commit()
            app.state.analytics.record("delete", route_id)
        return Response(status_code=204)

    @app.post("/api/routes/{route_id}/attachment", response_model=RouteOut)
    async def upload(route_id: int, file: UploadFile):
        data = await file.read()
        if len(data) > 10 * 1024 * 1024:
            raise HTTPException(413, "file too large (max 10 MB)")
        with db.session() as s:
            route = get_or_404(s, route_id)
            key = f"routes/{route_id}/{uuid.uuid4().hex}"
            storage.put(key, data, file.content_type or "application/octet-stream")
            route.attachment_key, route.attachment_name = key, file.filename
            route.attachment_type = file.content_type
            s.commit()
            app.state.analytics.record("attach", route.id)
            return to_out(route)

    @app.get("/api/routes/{route_id}/attachment")
    def download(route_id: int):
        with db.session() as s:
            route = get_or_404(s, route_id)
            if not route.attachment_key:
                raise HTTPException(404, "no attachment")
            data = storage.get(route.attachment_key)
            headers = {"content-disposition": f'attachment; filename="{route.attachment_name}"'}
            return Response(data, media_type=route.attachment_type or "application/octet-stream", headers=headers)

    @app.post("/api/admin/check-password")
    def password_policy(body: PasswordIn):
        return check_password(body.password, settings.password_min_length, settings.password_require_symbol)

    return app


def _build() -> FastAPI:
    try:
        return create_app()
    except ConfigError as exc:
        print(f"CONFIG ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2) from None


app = _build() if "pytest" not in sys.modules else None
