"""Plotëson faqen e App Store për FotoLab KS përmes App Store Connect API:
versioni, përshkrimi, kategoria, linket dhe screenshot-et (nga app/screenshots/*.png).

Përdor: KID, ISS (mjedisi) dhe ~/private_keys/AuthKey_<KID>.p8.
"""
import glob
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt
from PIL import Image

BUNDLE = "com.besnikbegunca.fotolab"
VERSION = os.environ.get("VERSION", "1.0.0")
SERVER = "https://server-production-7998f5e7.up.railway.app"
API = "https://api.appstoreconnect.apple.com"
KID, ISS = os.environ["KID"].strip(), os.environ["ISS"].strip()
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{KID}.p8")).read()

DESCRIPTION = """FotoLab KS i printon fotot e tua në letër glossy dhe t'i sjell në shtëpi.

SI PUNON
• Zgjidh fotot nga telefoni.
• Cakto madhësinë: 10x15, 13x18, 20x25 ose A4, pa korniza të bardha.
• Shkruaj adresën dhe dërgo porosinë. Paguan kur t'i marrësh fotot.
• Shiko statusin e porosisë te "Porositë e mia".

Nuk duhet llogari dhe as fjalëkalim. Nëse një foto është e vogël për madhësinë që zgjodhe, aplikacioni të paralajmëron. Fotot fshihen nga sistemi pasi të dorëzohet porosia.

IN ENGLISH
Order glossy prints of your photos in Kosovo. Pick photos, choose a size from 10x15 up to A4, enter your address and pay on delivery. No account needed."""

KEYWORDS = "foto,printim,fotografi,glossy,kosove,album,kujtime,photo,print,prints,kosovo"
PROMO = "Nga telefoni, në dorën tënde: fotot e tua në letër glossy, nga 10x15 deri në A4."


def token():
    now = int(time.time())
    return jwt.encode({"iss": ISS, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      KEY, algorithm="ES256", headers={"kid": KID, "typ": "JWT"})


def call(method, path, body=None, raw=None, headers=None, url=None):
    h = {"Authorization": f"Bearer {token()}"} if url is None else {}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        h["Content-Type"] = "application/json"
    if raw is not None:
        data = raw
    h.update(headers or {})
    req = urllib.request.Request(url or API + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req) as r:
            txt = r.read()
            return json.loads(txt) if txt else {}
    except urllib.error.HTTPError as e:
        msg = e.read().decode()[:800]
        raise RuntimeError(f"{method} {path or url} → {e.code}: {msg}")


def step(name, fn):
    try:
        fn()
        print(f"✓ {name}")
    except Exception as e:  # vazhdo me hapat e tjerë, por shëno gabimin
        print(f"::warning::{name}: {e}")


app = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}")["data"][0]
app_id = app["id"]
print("App:", app_id)

versions = call("GET", f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10")["data"]
editable = [v for v in versions if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")]
if editable:
    ver = editable[0]
else:
    ver = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": VERSION},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
ver_id = ver["id"]
print("Versioni:", ver["attributes"]["versionString"], ver["attributes"]["appStoreState"])

step("Numri i versionit dhe copyright", lambda: call("PATCH", f"/v1/appStoreVersions/{ver_id}", {"data": {
    "type": "appStoreVersions", "id": ver_id,
    "attributes": {"versionString": VERSION, "copyright": f"{time.gmtime().tm_year} Besnik Begunca"}}}))

locs = call("GET", f"/v1/appStoreVersions/{ver_id}/appStoreVersionLocalizations")["data"]
loc = locs[0]
loc_id = loc["id"]
print("Gjuha:", loc["attributes"]["locale"])

step("Përshkrimi, fjalët kyçe, linket", lambda: call("PATCH", f"/v1/appStoreVersionLocalizations/{loc_id}", {"data": {
    "type": "appStoreVersionLocalizations", "id": loc_id,
    "attributes": {"description": DESCRIPTION, "keywords": KEYWORDS, "promotionalText": PROMO,
                   "supportUrl": f"{SERVER}/ndihma", "marketingUrl": f"{SERVER}/ndihma"}}}))


def app_info():
    infos = call("GET", f"/v1/apps/{app_id}/appInfos")["data"]
    info = [i for i in infos if i["attributes"].get("appStoreState") != "READY_FOR_SALE"][0]
    call("PATCH", f"/v1/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
        "primaryCategory": {"data": {"type": "appCategories", "id": "PHOTO_AND_VIDEO"}},
        "secondaryCategory": {"data": {"type": "appCategories", "id": "SHOPPING"}}}}})
    for il in call("GET", f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"]:
        call("PATCH", f"/v1/appInfoLocalizations/{il['id']}", {"data": {"type": "appInfoLocalizations", "id": il["id"],
            "attributes": {"subtitle": "Fotot e tua në letër glossy", "privacyPolicyUrl": f"{SERVER}/privatesia"}}})


step("Kategoria (Photo & Video), subtitle, Privacy Policy URL", app_info)


def screenshots():
    files = sorted(glob.glob("app/screenshots/*.png"))
    if not files:
        raise RuntimeError("s'ka screenshot-e")
    sets = call("GET", f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")["data"]
    sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
    if sset is None:
        sset = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
            "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}}}})["data"]
    for old in call("GET", f"/v1/appScreenshotSets/{sset['id']}/appScreenshots")["data"]:
        call("DELETE", f"/v1/appScreenshots/{old['id']}")
    for f in files:
        # 6.9" (pranon 1290×2796): përshtat madhësinë.
        im = Image.open(f).convert("RGB")
        w = 1290
        h = round(im.height * w / im.width)
        im = im.resize((w, h), Image.LANCZOS)
        if h >= 2796:
            top = (h - 2796) // 2
            im = im.crop((0, top, w, top + 2796))
        else:
            canvas = Image.new("RGB", (w, 2796), (255, 255, 255))
            canvas.paste(im, (0, (2796 - h) // 2))
            im = canvas
        out = f.replace(".png", "_1290.png")
        im.save(out)
        data = open(out, "rb").read()
        name = os.path.basename(out)
        shot = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
            "attributes": {"fileName": name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sset["id"]}}}}})["data"]
        for op in shot["attributes"]["uploadOperations"]:
            part = data[op["offset"]: op["offset"] + op["length"]]
            hdrs = {hh["name"]: hh["value"] for hh in op.get("requestHeaders", [])}
            call(op["method"], None, raw=part, headers=hdrs, url=op["url"])
        call("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print("  ↑", name)


step("Screenshot-et (iPhone 6.9\")", screenshots)
print("Gati.")
