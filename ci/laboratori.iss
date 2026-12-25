; Instaluesi i laboratorit për Windows (Inno Setup 6)
[Setup]
AppId={{8E0C6C1B-4B0B-4C7E-9E0E-6F1D5B1A7F42}
AppName=FotoLab KS Laboratori
AppVersion={#Version}
AppPublisher=FotoLab KS
DefaultDirName={autopf}\FotoLab KS
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=FotoLab-Laboratori-Setup
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\fotolab.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Files]
Source: "..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autodesktop}\FotoLab KS"; Filename: "{app}\fotolab.exe"
Name: "{autoprograms}\FotoLab KS"; Filename: "{app}\fotolab.exe"

[Run]
Filename: "{app}\fotolab.exe"; Description: "Hap FotoLab KS"; Flags: nowait postinstall skipifsilent
