"""FotoLab KS: serveri i porosive.

Baza (SQLite) mban vetëm porositë. Fotot shkojnë direkt nga telefoni në R2/S3,
kështu që nuk kalojnë nga Railway. Pa variablat S3_* ruhen në disk (për prova).
"""
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from collections import defaultdict, deque
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Literal

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import FileResponse, HTMLResponse
from pydantic import BaseModel, Field

SIZES = ("10x15", "13x18", "20x25", "A4")
TYPES = {"image/jpeg": "jpg", "image/png": "png"}
MAX_PHOTO = 30 * 1024 * 1024
DAY = 86400
Status = Literal["new", "printing", "ready", "shipped", "delivered", "cancelled"]


def env(name: str, default: str = "") -> str:
    return os.environ.get(name, default)


# ---------- Ruajtja e fotove ----------
class LocalStore:
    def __init__(self, root: Path):
        self.root = root
        root.mkdir(parents=True, exist_ok=True)

    def path(self, key: str) -> Path:
        return self.root / key.replace("/", "_")

    def put_url(self, key, ctype, size, base):
        return f"{base}/files/{key}?sig={sign('put:' + key)}"

    def get_url(self, key, base):
        return f"{base}/files/{key}?sig={sign('get:' + key)}"

    def size(self, key):
        p = self.path(key)
        return p.stat().st_size if p.exists() else None

    def delete(self, keys):
        for k in keys:
            self.path(k).unlink(missing_ok=True)


class S3Store:
    def __init__(self):
        import boto3
        from botocore.config import Config

        self.bucket = env("S3_BUCKET")
        self.c = boto3.client(
            "s3",
            endpoint_url=env("S3_ENDPOINT") or None,
            aws_access_key_id=env("S3_KEY"),
            aws_secret_access_key=env("S3_SECRET"),
            region_name=env("S3_REGION") or "auto",
            config=Config(signature_version="s3v4"),
        )

    def put_url(self, key, ctype, size, base):
        # Madhësia dhe lloji janë pjesë e nënshkrimit: s'mund të ngarkohet tjetër gjë.
        return self.c.generate_presigned_url(
            "put_object",
            Params={"Bucket": self.bucket, "Key": key, "ContentType": ctype, "ContentLength": size},
            ExpiresIn=6 * 3600,
        )

    def get_url(self, key, base):
        return self.c.generate_presigned_url(
            "get_object", Params={"Bucket": self.bucket, "Key": key}, ExpiresIn=6 * 3600
        )

    def size(self, key):
        from botocore.exceptions import ClientError

        try:
            return self.c.head_object(Bucket=self.bucket, Key=key)["ContentLength"]
        except ClientError as e:
            if e.response["ResponseMetadata"]["HTTPStatusCode"] == 404:
                return None
            raise

    def delete(self, keys):
        for k in keys:
            self.c.delete_object(Bucket=self.bucket, Key=k)


# ---------- Baza ----------
SCHEMA = """
CREATE TABLE IF NOT EXISTS orders(
  nr INTEGER PRIMARY KEY AUTOINCREMENT, token TEXT NOT NULL, status TEXT NOT NULL,
  name TEXT, phone TEXT, city TEXT, address TEXT,
  total INTEGER, created REAL NOT NULL, updated REAL NOT NULL, purged INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS photos(
  id TEXT PRIMARY KEY, nr INTEGER NOT NULL REFERENCES orders(nr), pos INTEGER NOT NULL,
  key TEXT NOT NULL, ctype TEXT NOT NULL, bytes INTEGER NOT NULL,
  size TEXT NOT NULL, copies INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS photos_nr ON photos(nr);
CREATE INDEX IF NOT EXISTS orders_status ON orders(status, nr);
CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY, v TEXT NOT NULL);
"""
lock = threading.RLock()
db: sqlite3.Connection
store: LocalStore | S3Store
SECRET = b""


def sign(text: str) -> str:
    return hmac.new(SECRET, text.encode(), hashlib.sha256).hexdigest()


def q(sql: str, *args) -> list[sqlite3.Row]:
    with lock:
        return db.execute(sql, args).fetchall()


@asynccontextmanager
async def lifespan(_: FastAPI):
    global db, store, SECRET
    data = Path(env("DATA_DIR", "./data"))
    data.mkdir(parents=True, exist_ok=True)
    if not env("ADMIN_EMAIL") or len(env("ADMIN_PASSWORD")) < 10:
        raise RuntimeError("Vendos ADMIN_EMAIL dhe ADMIN_PASSWORD (së paku 10 shenja).")
    if len(env("SECRET_KEY")) < 32:
        raise RuntimeError("Vendos SECRET_KEY (së paku 32 shenja).")
    if any("${{" in env(k) for k in ("ADMIN_PASSWORD", "SECRET_KEY", "S3_SECRET")):
        raise RuntimeError("Një variabël sekrete nuk u zëvendësua me vlerën e vërtetë.")
    SECRET = env("SECRET_KEY").encode()
    db = sqlite3.connect(data / "fotolab.db", check_same_thread=False, isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA journal_mode=WAL")
    db.executescript(SCHEMA)
    if not q("SELECT 1 FROM sqlite_sequence WHERE name='orders'"):
        db.execute("INSERT INTO sqlite_sequence(name, seq) VALUES('orders', 1000)")
    store = S3Store() if env("S3_BUCKET") else LocalStore(data / "photos")
    sweep()
    yield
    db.close()


app = FastAPI(title="FotoLab KS", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


def purge(nr: int):
    """Fshin fotot e porosisë nga hapësira. Porosia vetë mbetet."""
    store.delete([r["key"] for r in q("SELECT key FROM photos WHERE nr=?", nr)])
    q("UPDATE orders SET purged=1 WHERE nr=?", nr)


last_sweep = 0.0


def sweep():
    """Pastron ngarkimet e lëna përgjysmë dhe të dhënat personale të vjetra."""
    global last_sweep
    now = time.time()
    if now - last_sweep < 3600:
        return
    last_sweep = now
    for r in q("SELECT nr FROM orders WHERE status='uploading' AND created<?", now - DAY):
        purge(r["nr"])
        q("DELETE FROM photos WHERE nr=?", r["nr"])
        q("DELETE FROM orders WHERE nr=?", r["nr"])
    for r in q("SELECT nr FROM orders WHERE status IN ('delivered','cancelled') AND purged=0"):
        purge(r["nr"])
    q("UPDATE orders SET name='', phone='', address='' WHERE status IN ('delivered','cancelled') "
      "AND updated<? AND phone<>''", now - 180 * DAY)


# ---------- Kufizimi i kërkesave ----------
hits: dict[str, deque] = defaultdict(deque)


def client_ip(req: Request) -> str:
    return req.headers.get("x-real-ip") or (req.client.host if req.client else "?")


def limit(key: str, n: int, seconds: int):
    now = time.time()
    with lock:
        if len(hits) > 10000:
            hits.clear()
        d = hits[key]
        while d and d[0] < now - seconds:
            d.popleft()
        if len(d) >= n:
            raise HTTPException(429, "Shumë kërkesa. Provo përsëri pas pak.")
        d.append(now)


# ---------- Hyrja e dyqanit ----------
def make_token(role: str = "owner") -> str:
    body = base64.urlsafe_b64encode(json.dumps({"exp": time.time() + 30 * DAY, "role": role}).encode()).decode()
    return f"{body}.{sign('admin:' + env('ADMIN_PASSWORD') + body)}"


def admin(authorization: str = Header("")) -> bool:
    """Kontrollon sesionin. Kthen True kur është demo, që s'sheh kurrë porosi të vërteta."""
    body, _, sig = authorization.removeprefix("Bearer ").partition(".")
    good = sign("admin:" + env("ADMIN_PASSWORD") + body)
    if not sig or not hmac.compare_digest(sig.encode(), good.encode()):
        raise HTTPException(401, "Hyr përsëri.")
    data = json.loads(base64.urlsafe_b64decode(body))
    if data["exp"] < time.time():
        raise HTTPException(401, "Hyr përsëri.")
    return data.get("role", "owner") != "owner"


class Login(BaseModel):
    email: str
    password: str


@app.post("/admin/login")
def login(b: Login, req: Request):
    limit("login:" + client_ip(req), 8, 900)
    ok_mail = hmac.compare_digest(b.email.strip().lower().encode(), env("ADMIN_EMAIL").lower().encode())
    ok_pass = hmac.compare_digest(b.password.encode(), env("ADMIN_PASSWORD").encode())
    if not (ok_mail and ok_pass):
        raise HTTPException(401, "Email-i ose fjalëkalimi nuk është i saktë.")
    return {"token": make_token()}


# ---------- Demo: porosi të shpikura, pa bazën dhe pa fotot e klientëve ----------
DEMO = {
    903: ("new", [("10x15", 2), ("13x18", 1), ("A4", 1)]),
    902: ("printing", [("10x15", 1), ("10x15", 3)]),
    901: ("shipped", [("A4", 1)]),
}


def demo_view(nr: int, photos_from: str | None = None) -> dict:
    if nr not in DEMO:
        raise HTTPException(404, "Porosia nuk u gjet.")
    status, items = DEMO[nr]
    sizes: dict[str, int] = {}
    for s, n in items:
        sizes[s] = sizes.get(s, 0) + n
    d = {"nr": nr, "status": status, "name": "Klient Demo", "phone": "000000", "city": "Prishtinë", "address": "Adresa demo 1",
         "total": None, "created": time.time() - (904 - nr) * 7200, "purged": 0, "sizes": sizes}
    if photos_from is not None:
        d["photos"] = [{"id": f"demo{nr}x{i}", "size": s, "copies": n, "ext": "jpg", "url": f"{photos_from}/demo/{i % 3 + 1}.jpg"}
                       for i, (s, n) in enumerate(items)]
    return d


@app.post("/admin/demo")
def demo_login():
    return {"token": make_token("demo")}


@app.get("/demo/{n}.jpg")
def demo_photo(n: int):
    if n not in (1, 2, 3):
        raise HTTPException(404)
    return FileResponse(Path(__file__).parent / "demo" / f"{n}.jpg")


# ---------- Çmimet (në centë; null = ende pa çmim) ----------
Cents = int | None


class Prices(BaseModel):
    sizes: dict[Literal["10x15", "13x18", "20x25", "A4"], Cents]
    delivery: Cents = None


def get_prices() -> dict:
    r = q("SELECT v FROM settings WHERE k='prices'")
    return json.loads(r[0]["v"]) if r else {"sizes": {s: None for s in SIZES}, "delivery": None}


@app.get("/prices")
def prices():
    return get_prices()


@app.put("/admin/prices")
def set_prices(b: Prices, demo: bool = Depends(admin)):
    values = [*b.sizes.values(), b.delivery]
    if any(v is not None and not 0 <= v <= 100000 for v in values):
        raise HTTPException(422, "Çmim i pavlefshëm.")
    data = {"sizes": {s: b.sizes.get(s) for s in SIZES}, "delivery": b.delivery}
    if demo:
        return data
    q("INSERT INTO settings(k,v) VALUES('prices',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v", json.dumps(data))
    return data


# ---------- Porositë e klientit ----------
class PhotoIn(BaseModel):
    content_type: Literal["image/jpeg", "image/png"]
    bytes: int = Field(gt=0, le=MAX_PHOTO)
    size: Literal["10x15", "13x18", "20x25", "A4"]
    copies: int = Field(ge=1, le=99)


class OrderIn(BaseModel):
    name: str = Field(min_length=2, max_length=80)
    phone: str = Field(min_length=6, max_length=30)
    city: str = Field(min_length=2, max_length=60)
    address: str = Field(min_length=2, max_length=200)
    photos: list[PhotoIn] = Field(min_length=1, max_length=100)


def base_url(req: Request) -> str:
    return env("PUBLIC_URL").rstrip("/") or str(req.base_url).rstrip("/")


@app.post("/orders", status_code=201)
def create(b: OrderIn, req: Request):
    limit("order:" + client_ip(req), 20, 3600)
    phone = re.sub(r"[^\d+]", "", b.phone)
    if len(phone) < 6:
        raise HTTPException(422, "Shkruaj një numër telefoni të saktë.")
    sweep()
    p = get_prices()
    parts = [p["sizes"][x.size] for x in b.photos]
    total = None
    if p["delivery"] is not None and None not in parts:
        total = p["delivery"] + sum(c * x.copies for c, x in zip(parts, b.photos))
    token, now, uploads = secrets.token_urlsafe(24), time.time(), []
    with lock:
        db.execute("BEGIN")
        try:
            nr = db.execute(
                "INSERT INTO orders(token,status,name,phone,city,address,total,created,updated) VALUES(?,?,?,?,?,?,?,?,?)",
                (token, "uploading", b.name.strip(), phone, b.city.strip(), b.address.strip(), total, now, now),
            ).lastrowid
            for i, x in enumerate(b.photos):
                pid = secrets.token_hex(12)
                key = f"{nr}/{pid}.{TYPES[x.content_type]}"
                db.execute("INSERT INTO photos VALUES(?,?,?,?,?,?,?,?)",
                           (pid, nr, i, key, x.content_type, x.bytes, x.size, x.copies))
                uploads.append({"url": store.put_url(key, x.content_type, x.bytes, base_url(req)),
                                "content_type": x.content_type})
            db.execute("COMMIT")
        except BaseException:
            db.execute("ROLLBACK")
            raise
    return {"nr": nr, "token": token, "total": total, "uploads": uploads}


def own(nr: int, token: str) -> sqlite3.Row:
    r = q("SELECT * FROM orders WHERE nr=?", nr)
    if not r or not hmac.compare_digest(r[0]["token"].encode(), token.encode()):
        raise HTTPException(404, "Porosia nuk u gjet.")
    return r[0]


@app.post("/orders/{nr}/complete")
def complete(nr: int, x_order_token: str = Header("")):
    o = own(nr, x_order_token)
    if o["status"] == "uploading":
        missing = [r["pos"] for r in q("SELECT * FROM photos WHERE nr=? ORDER BY pos", nr)
                   if store.size(r["key"]) != r["bytes"]]
        if missing:
            raise HTTPException(409, {"missing": missing})
        q("UPDATE orders SET status='new', updated=? WHERE nr=? AND status='uploading'", time.time(), nr)
    return client_view(own(nr, x_order_token))


def client_view(o: sqlite3.Row) -> dict:
    n = q("SELECT COALESCE(SUM(copies),0) n FROM photos WHERE nr=?", o["nr"])[0]["n"]
    return {"nr": o["nr"], "status": o["status"], "total": o["total"], "count": n, "created": o["created"]}


@app.get("/orders/{nr}")
def read(nr: int, x_order_token: str = Header("")):
    return client_view(own(nr, x_order_token))


@app.post("/orders/{nr}/received")
def received(nr: int, x_order_token: str = Header("")):
    """Klienti konfirmon që i mori fotot. Vlen vetëm pasi porosia është dërguar."""
    o = own(nr, x_order_token)
    if o["status"] == "shipped":
        q("UPDATE orders SET status='delivered', updated=? WHERE nr=? AND status='shipped'", time.time(), nr)
        purge(nr)
    elif o["status"] != "delivered":
        raise HTTPException(409, "Porosia ende nuk është dërguar.")
    return client_view(own(nr, x_order_token))


# ---------- Porositë e dyqanit ----------
def admin_view(o: sqlite3.Row) -> dict:
    r = q("SELECT size, SUM(copies) n FROM photos WHERE nr=? GROUP BY size", o["nr"])
    keys = ("nr", "status", "name", "phone", "city", "address", "total", "created", "purged")
    return {**{k: o[k] for k in keys}, "sizes": {x["size"]: x["n"] for x in r}}


@app.get("/admin/orders")
def admin_list(demo: bool = Depends(admin)):
    if demo:
        return [demo_view(n) for n in DEMO]
    active = q("SELECT * FROM orders WHERE status IN ('new','printing','ready','shipped') ORDER BY nr DESC")
    old = q("SELECT * FROM orders WHERE status IN ('delivered','cancelled') ORDER BY nr DESC LIMIT 100")
    return [admin_view(o) for o in [*active, *old]]


def find(nr: int) -> sqlite3.Row:
    r = q("SELECT * FROM orders WHERE nr=? AND status<>'uploading'", nr)
    if not r:
        raise HTTPException(404, "Porosia nuk u gjet.")
    return r[0]


@app.get("/admin/orders/{nr}")
def admin_read(nr: int, req: Request, demo: bool = Depends(admin)):
    if demo:
        return demo_view(nr, base_url(req))
    o = find(nr)
    photos = [] if o["purged"] else [
        {"id": r["id"], "size": r["size"], "copies": r["copies"], "ext": TYPES[r["ctype"]],
         "url": store.get_url(r["key"], base_url(req))}
        for r in q("SELECT * FROM photos WHERE nr=? ORDER BY pos", nr)]
    return {**admin_view(o), "photos": photos}


class StatusIn(BaseModel):
    status: Status


@app.patch("/admin/orders/{nr}")
def admin_status(nr: int, b: StatusIn, demo: bool = Depends(admin)):
    if demo:
        return {**demo_view(nr), "status": b.status}
    o = find(nr)
    if o["purged"] and b.status not in ("delivered", "cancelled"):
        raise HTTPException(409, "Fotot e kësaj porosie janë fshirë.")
    q("UPDATE orders SET status=?, updated=? WHERE nr=?", b.status, time.time(), nr)
    if b.status in ("delivered", "cancelled") and not o["purged"]:
        purge(nr)
    return admin_view(find(nr))


# ---------- Skedarët lokalë (vetëm pa S3) ----------
def local(key: str, kind: str, sig: str) -> Path:
    if not isinstance(store, LocalStore) or not hmac.compare_digest(sig.encode(), sign(f"{kind}:{key}").encode()):
        raise HTTPException(404)
    return store.path(key)


@app.put("/files/{key:path}")
async def file_put(key: str, sig: str, req: Request):
    path = local(key, "put", sig)
    row = q("SELECT p.bytes FROM photos p JOIN orders o ON o.nr=p.nr WHERE p.key=? AND o.status='uploading'", key)
    if not row:
        raise HTTPException(404)
    data = bytearray()
    async for chunk in req.stream():
        data += chunk
        if len(data) > row[0]["bytes"]:
            raise HTTPException(413)
    path.write_bytes(data)
    return {"ok": True}


@app.get("/files/{key:path}")
def file_get(key: str, sig: str):
    path = local(key, "get", sig)
    if not path.exists():
        raise HTTPException(404)
    return FileResponse(path)


@app.get("/health")
def health():
    q("SELECT 1")
    return {"ok": True}


@app.get("/privatesia", response_class=HTMLResponse)
def privacy():
    import html

    mail = html.escape(env("CONTACT_EMAIL"))
    contact = f'<p>Për pyetje ose fshirje: <a href="mailto:{mail}">{mail}</a></p>' if mail else ""
    return f"""<!doctype html><html lang="sq"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Privatësia, FotoLab KS</title>
<body style="font:17px/1.6 system-ui;max-width:640px;margin:40px auto;padding:0 20px;color:#14213D">
<h1>Privatësia</h1>
<p>FotoLab KS mbledh vetëm fotot që zgjedh ti, emrin, telefonin dhe adresën, për ta printuar dhe dërguar porosinë.</p>
<p>Fotot fshihen kur porosia shënohet si e dorëzuar ose anulohet. Emri, telefoni dhe adresa fshihen 180 ditë më pas.</p>
<p>Nuk përdorim reklama dhe nuk i shesim të dhënat.</p>{contact}
</body></html>"""


@app.get("/ndihma", response_class=HTMLResponse)
def support():
    import html

    mail = html.escape(env("CONTACT_EMAIL"))
    contact = f'<p>Na shkruaj te <a href="mailto:{mail}">{mail}</a>.</p>' if mail else ""
    return f"""<!doctype html><html lang="sq"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Ndihma, FotoLab KS</title>
<body style="font:17px/1.6 system-ui;max-width:640px;margin:40px auto;padding:0 20px;color:#14213D">
<h1>Ndihma</h1>
<p>Zgjidh fotot, cakto madhësinë dhe shkruaj adresën. Statusin e sheh te "Porositë e mia" në aplikacion.</p>
<p>Për të ndryshuar ose anuluar një porosi, na trego numrin e porosisë.</p>{contact}
<p><a href="/privatesia">Privatësia</a></p>
</body></html>"""
