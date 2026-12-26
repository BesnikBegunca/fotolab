import importlib
import time

import pytest
from fastapi.testclient import TestClient

JPG = b"\xff\xd8\xff" + b"x" * 500


@pytest.fixture(params=["local", "s3"])
def c(request, tmp_path, monkeypatch):
    for k, v in {"DATA_DIR": str(tmp_path), "ADMIN_EMAIL": "dyqani@example.com",
                 "ADMIN_PASSWORD": "fjalekalim-prove", "SECRET_KEY": "s" * 40}.items():
        monkeypatch.setenv(k, v)
    monkeypatch.delenv("S3_BUCKET", raising=False)
    import main
    if request.param == "local":
        importlib.reload(main)
        with TestClient(main.app) as client:
            client.main = main
            yield client
        return
    from moto import mock_aws
    with mock_aws():
        for k, v in {"S3_BUCKET": "fotolab", "S3_KEY": "a", "S3_SECRET": "b", "S3_REGION": "us-east-1"}.items():
            monkeypatch.setenv(k, v)
        importlib.reload(main)
        import boto3
        boto3.client("s3", region_name="us-east-1", aws_access_key_id="a", aws_secret_access_key="b").create_bucket(Bucket="fotolab")
        with TestClient(main.app) as client:
            client.main = main
            yield client


def body(n=2, **kw):
    return {"name": "Klient Prove", "phone": "044 000 000", "city": "Prishtinë", "address": "Rruga 1",
            "photos": [{"content_type": "image/jpeg", "bytes": len(JPG), "size": "10x15", "copies": 2}] * n, **kw}


def auth(c):
    t = c.post("/admin/login", json={"email": "dyqani@example.com", "password": "fjalekalim-prove"}).json()["token"]
    return {"Authorization": "Bearer " + t}


def upload(c, o):
    for i, u in enumerate(o["uploads"]):
        if isinstance(c.main.store, c.main.LocalStore):
            assert c.put(u["url"], content=JPG).status_code == 200
        else:
            assert "content-length" in u["url"].lower()
            key = c.main.q("SELECT key FROM photos WHERE nr=? AND pos=?", o["nr"], i)[0]["key"]
            c.main.store.c.put_object(Bucket="fotolab", Key=key, Body=JPG)


def test_full_flow(c):
    a = auth(c)
    c.put("/admin/prices", headers=a, json={"sizes": {"10x15": 50, "13x18": 80, "20x25": 200, "A4": 250}, "delivery": 200})
    o = c.post("/orders", json=body()).json()
    assert o["nr"] == 1001 and o["total"] == 200 + 4 * 50
    h = {"X-Order-Token": o["token"]}
    assert c.post("/orders/1001/complete", headers=h).json()["detail"]["missing"] == [0, 1]
    assert c.get("/admin/orders", headers=a).json() == []
    upload(c, o)
    assert c.post("/orders/1001/complete", headers=h).json()["status"] == "new"
    assert c.post("/orders/1001/complete", headers=h).status_code == 200
    d = c.get("/admin/orders/1001", headers=a).json()
    assert d["sizes"] == {"10x15": 4} and len(d["photos"]) == 2 and d["phone"] == "044000000"
    if isinstance(c.main.store, c.main.LocalStore):
        assert c.get(d["photos"][0]["url"]).content == JPG
    for s in ("printing", "ready", "shipped"):
        c.patch("/admin/orders/1001", headers=a, json={"status": s})
        assert c.get("/orders/1001", headers=h).json()["status"] == s
    c.patch("/admin/orders/1001", headers=a, json={"status": "delivered"})
    d = c.get("/admin/orders/1001", headers=a).json()
    assert d["photos"] == [] and d["purged"]
    assert all(c.main.store.size(r["key"]) is None for r in c.main.q("SELECT key FROM photos"))
    assert c.patch("/admin/orders/1001", headers=a, json={"status": "new"}).status_code == 409


def test_access(c):
    o = c.post("/orders", json=body()).json()
    assert o["total"] is None
    assert c.get(f"/orders/{o['nr']}").status_code == 404
    assert c.get(f"/orders/{o['nr']}", headers={"X-Order-Token": "x"}).status_code == 404
    for h in ({}, {"Authorization": "Bearer a.b"}, {"Authorization": "Bearer "}):
        assert c.get("/admin/orders", headers=h).status_code == 401
        assert c.put("/admin/prices", headers=h, json={"sizes": {}}).status_code == 401
    assert c.get("/files/1001/x.jpg?sig=bad").status_code == 404


def test_login_limit(c):
    codes = [c.post("/admin/login", json={"email": "a", "password": "b"}).status_code for _ in range(9)]
    assert codes == [401] * 8 + [429]


def test_validation(c):
    assert c.post("/orders", json=body(0)).status_code == 422
    assert c.post("/orders", json=body(phone="abcdefgh")).status_code == 422
    big = body(1)
    big["photos"][0] = {**big["photos"][0], "bytes": 31 * 1024 * 1024}
    assert c.post("/orders", json=big).status_code == 422


def test_oversized_and_late_upload(c):
    if not isinstance(c.main.store, c.main.LocalStore):
        pytest.skip("S3 e kontrollon vetë")
    o = c.post("/orders", json=body(1)).json()
    assert c.put(o["uploads"][0]["url"], content=JPG + b"x").status_code == 413
    upload(c, o)
    c.post(f"/orders/{o['nr']}/complete", headers={"X-Order-Token": o["token"]})
    assert c.put(o["uploads"][0]["url"], content=JPG).status_code == 404


def test_sweep(c):
    m = c.main
    o = c.post("/orders", json=body()).json()
    upload(c, o)
    m.q("UPDATE orders SET created=?", time.time() - 2 * m.DAY)
    m.last_sweep = 0
    m.sweep()
    assert not m.q("SELECT 1 FROM orders") and not m.q("SELECT 1 FROM photos")
    assert c.post("/orders", json=body()).json()["nr"] == o["nr"] + 1


def test_pages(c):
    assert c.get("/health").json()["ok"]
    assert "Privatësia" in c.get("/privatesia").text
    assert "Ndihma" in c.get("/ndihma").text


def test_client_confirms_receipt(c):
    a = auth(c)
    o = c.post("/orders", json=body()).json()
    h = {"X-Order-Token": o["token"]}
    url = f"/orders/{o['nr']}/received"
    upload(c, o)
    c.post(f"/orders/{o['nr']}/complete", headers=h)
    assert c.post(url, headers=h).status_code == 409
    c.patch(f"/admin/orders/{o['nr']}", headers=a, json={"status": "shipped"})
    assert c.post(url).status_code == 404
    assert c.post(url, headers=h).json()["status"] == "delivered"
    assert c.post(url, headers=h).status_code == 200
    d = c.get(f"/admin/orders/{o['nr']}", headers=a).json()
    assert d["purged"] and d["photos"] == []


def test_demo_never_touches_real_orders(c):
    real = auth(c)
    o = c.post("/orders", json=body()).json()
    upload(c, o)
    c.post(f"/orders/{o['nr']}/complete", headers={"X-Order-Token": o["token"]})
    d = {"Authorization": "Bearer " + c.post("/admin/demo").json()["token"]}
    assert {x["name"] for x in c.get("/admin/orders", headers=d).json()} == {"Klient Demo"}
    assert c.get(f"/admin/orders/{o['nr']}", headers=d).status_code == 404
    assert c.patch(f"/admin/orders/{o['nr']}", headers=d, json={"status": "cancelled"}).status_code == 404
    c.put("/admin/prices", headers=d, json={"sizes": {"10x15": 1}, "delivery": 1})
    assert c.get("/prices").json()["delivery"] is None
    assert c.get("/admin/orders/1001", headers=real).json()["status"] == "new"
    p = c.get("/admin/orders/903", headers=d).json()["photos"][0]["url"]
    assert c.get(p).content[:2] == b"\xff\xd8"
    body64, sig = d["Authorization"][7:].split(".")
    import base64, json
    fake = base64.urlsafe_b64encode(json.dumps({**json.loads(base64.urlsafe_b64decode(body64)), "role": "owner"}).encode()).decode()
    assert c.get("/admin/orders", headers={"Authorization": f"Bearer {fake}.{sig}"}).status_code == 401
