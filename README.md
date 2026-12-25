# FotoLab KS

- `app/`: një projekt Flutter. Në iPhone hapet aplikacioni i klientit (dhe hyrja e dyqanit), në Windows hapet laboratori.
- `server/`: FastAPI me SQLite për Railway. Fotot shkojnë direkt nga telefoni në një Bucket.

## Provoje në kompjuterin tënd

Serveri (pa Bucket, fotot ruhen në disk):

```powershell
cd server
pip install -r requirements.txt
$env:ADMIN_EMAIL="..."; $env:ADMIN_PASSWORD="..."; $env:SECRET_KEY="..."
uvicorn main:app --port 8000
```

`ADMIN_PASSWORD` duhet së paku 10 shenja, `SECRET_KEY` së paku 32.

Laboratori (duhet Flutter dhe Visual Studio me "Desktop development with C++"):

```powershell
cd app
flutter create --platforms=ios,windows --org com.besnikbegunca --project-name fotolab .
dart run tool/setup.dart
flutter pub get
dart run flutter_launcher_icons
flutter run -d windows --dart-define=API=http://localhost:8000
```

## Railway

1. Shërbim i ri nga ky repo, Root Directory: `server`.
2. Shto një Volume te `/data`. Aty ruhet baza.
3. Vendos variablat nga `server/.env.example`. `PUBLIC_URL` është adresa që të jep Railway.
4. Vetëm një kopje (replica) e shërbimit, sepse baza është SQLite.

Pa `S3_BUCKET` fotot do të ruheshin në Volume të Railway. Për përdorim real vendos një Bucket.

## Hapësira e fotove

Serveri punon me çdo hapësirë të tipit S3. Në Railway krijo një Bucket në të njëjtin projekt dhe lidhi
`S3_ENDPOINT`, `S3_BUCKET`, `S3_REGION`, `S3_KEY`, `S3_SECRET` me variablat e tij. Cloudflare R2 punon njësoj.

## Printeri

Në Windows shtoje printerin nga një herë për secilën madhësi (p.sh. "Foto 10x15", "Foto A4") dhe te
"Printing preferences" e secilit cakto madhësinë e letrës, llojin glossy dhe borderless.
Pastaj te laboratori hap **Printeri** dhe lidhe secilën madhësi me printerin e vet.

## Ndërtimi në GitHub

`.github/workflows/build.yml` teston serverin dhe aplikacionin, ndërton laboratorin për Windows (shkarkohet te Actions)
dhe kontrollon që iOS ndërtohet. `ios-testflight.yml` e nënshkruan dhe e dërgon në TestFlight. Kërkon sekretet
`APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`.
