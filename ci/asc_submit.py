"""Plotëson çka kërkon Apple para shqyrtimit: mosha, çmimi (falas), shtetet, kontakti, build-i.
MODE=prepare vetëm plotëson. MODE=submit edhe e dërgon për shqyrtim."""
import json
import os
import sys
import time
import urllib.error
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
KID, ISS = os.environ["KID"].strip(), os.environ["ISS"].strip()
KEY = open(os.path.expanduser(f"~/private_keys/AuthKey_{KID}.p8")).read()
BUNDLE, CONTACT_FROM = "com.besnikbegunca.fotolab", "com.besnikbegunca.pronari"
COUNTRIES = ["Kosovo", "Albania"]
failed = []

NOTES = """FotoLab KS is a photo printing service in Kosovo. Customers order PHYSICAL glossy prints, delivered to their address and paid in cash on delivery, so there is no in-app purchase.

HOW TO TEST (no account needed)
1. Tap "Zgjidh fotot" (Choose photos) and select photos.
2. Choose print sizes and copies, then tap "Vazhdo" (Continue).
3. Enter any name, phone and address, then tap "Dërgo porosinë" (Send order).
4. The status screen shows the order progress.

STAFF AREA
"Porositë e mia" (My orders) > "Hyrja e dyqanit" (Shop entrance) is only for our own staff, who prepare the orders. To see it without an account, tap "Shiko demon" (View demo). It opens the full staff area with sample orders.

Photos are used only for printing and are deleted from our server when the order is received or cancelled."""


def call(method, path, body=None):
    now = int(time.time())
    tok = jwt.encode({"iss": ISS, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, KEY, algorithm="ES256",
                     headers={"kid": KID, "typ": "JWT"})
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            t = r.read()
            return json.loads(t) if t else {}
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{method} {path.split('?')[0]} {e.code}: {e.read().decode()[:1500]}") from None


def step(name, fn):
    try:
        print(f"✓ {name}", fn() or "")
    except Exception as e:
        failed.append(name)
        print(f"::warning::{name}: {e}")


def app_of(bundle):
    return next(a for a in call("GET", f"/v1/apps?filter[bundleId]={bundle}")["data"] if a["attributes"]["bundleId"] == bundle)["id"]


app = app_of(BUNDLE)
ver = call("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5")["data"][0]
vid = ver["id"]
print("Versioni", ver["attributes"]["versionString"], ver["attributes"]["appStoreState"])
rel = lambda t, i: {"data": {"type": t, "id": i}}


def rights():
    call("PATCH", f"/v1/apps/{app}", {"data": {"type": "apps", "id": app, "attributes": {"contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}})


def age():
    info = [i for i in call("GET", f"/v1/apps/{app}/appInfos")["data"] if i["attributes"].get("state", i["attributes"].get("appStoreState")) != "READY_FOR_DISTRIBUTION"][0]["id"]
    d = call("GET", f"/v1/appInfos/{info}/ageRatingDeclaration")["data"]
    enums = {"alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons", "medicalOrTreatmentInformation",
             "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity", "horrorOrFearThemes", "matureOrSuggestiveThemes",
             "violenceCartoonOrFantasy", "violenceRealisticProlongedGraphicOrSadistic", "violenceRealistic"}
    skip = {"kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2", "koreaAgeRatingOverride", "developerAgeRatingInfoUrl", "gracRatingClassificationNumber"}
    print("  Pyetjet:", sorted(d["attributes"]))
    attrs = {k: ("NONE" if k in enums else False) for k in d["attributes"] if k not in skip}
    call("PATCH", f"/v1/ageRatingDeclarations/{d['id']}", {"data": {"type": "ageRatingDeclarations", "id": d["id"], "attributes": attrs}})


def price():
    p = call("GET", f"/v1/apps/{app}/appPricePoints?filter[territory]=USA&limit=5")["data"]
    free = next(x for x in p if float(x["attributes"]["customerPrice"]) == 0)["id"]
    call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {"app": rel("apps", app), "baseTerritory": rel("territories", "USA"),
                 "manualPrices": {"data": [{"type": "appPrices", "id": "${p}"}]}}},
        "included": [{"type": "appPrices", "id": "${p}", "attributes": {"startDate": None}, "relationships": {"appPricePoint": rel("appPricePoints", free)}}]})


def countries():
    codes = {"Kosovo": "XKS", "Albania": "ALB"}
    known = {t["id"] for t in call("GET", "/v1/territories?limit=200")["data"]}
    want = {codes[c] for c in COUNTRIES}
    assert want <= known, sorted(known)
    ids = sorted(known)  # Apple i kërkon të gjitha, me shenjën po ose jo
    call("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": False}, "relationships": {
            "app": rel("apps", app), "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": f"${{{i}}}"} for i in ids]}}},
        "included": [{"type": "territoryAvailabilities", "id": f"${{{i}}}", "attributes": {"available": i in want, "releaseDate": None, "preOrderEnabled": False},
                      "relationships": {"territory": rel("territories", i)}} for i in ids]})
    return ", ".join(COUNTRIES)


def contact():
    """Kontakti i shqyrtimit është i njëjtë si te Pronari. Nuk shkruhet në log."""
    src = None
    for v in call("GET", f"/v1/apps/{app_of(CONTACT_FROM)}/appStoreVersions?limit=5")["data"]:
        src = (call("GET", f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail").get("data") or {}).get("attributes")
        if src and src.get("contactPhone"):
            break
    assert src and src.get("contactPhone"), "Pronari s'ka kontakt të plotë"
    attrs = {k: src[k] for k in ("contactFirstName", "contactLastName", "contactPhone", "contactEmail")}
    attrs |= {"demoAccountRequired": False, "notes": NOTES}
    cur = call("GET", f"/v1/appStoreVersions/{vid}/appStoreReviewDetail").get("data")
    if cur:
        call("PATCH", f"/v1/appStoreReviewDetails/{cur['id']}", {"data": {"type": "appStoreReviewDetails", "id": cur["id"], "attributes": attrs}})
    else:
        call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs, "relationships": {"appStoreVersion": rel("appStoreVersions", vid)}}})


def build():
    want = os.environ.get("BUILD", "").strip()
    for _ in range(40):
        b = call("GET", f"/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=10")["data"]
        b = [x for x in b if not want or x["attributes"]["version"] == want]
        if b and b[0]["attributes"]["processingState"] == "VALID":
            call("PATCH", f"/v1/appStoreVersions/{vid}/relationships/build", rel("builds", b[0]["id"]))
            return "build " + b[0]["attributes"]["version"]
        time.sleep(30)
    raise RuntimeError("Build-i ende nuk është përpunuar")


def submit():
    s = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions", "attributes": {"platform": "IOS"}, "relationships": {"app": rel("apps", app)}}})["data"]["id"]
    call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": rel("reviewSubmissions", s), "appStoreVersion": rel("appStoreVersions", vid)}}})
    r = call("PATCH", f"/v1/reviewSubmissions/{s}", {"data": {"type": "reviewSubmissions", "id": s, "attributes": {"submitted": True}}})
    return r["data"]["attributes"]["state"]


if os.environ["MODE"] == "submit":
    step("Build-i", build)
    if not failed:
        step("Dërgimi për shqyrtim", submit)
else:
    step("Të drejtat e përmbajtjes", rights)
    step("Mosha", age)
    step("Çmimi: falas", price)
    step("Shtetet", countries)
    step("Kontakti dhe shënimet për Apple", contact)
if failed:
    sys.exit("Mbeten: " + ", ".join(failed))
