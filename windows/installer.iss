[Setup]
AppName=Modern Technology ERP
#define AppRelease "1.0.3"
AppVersion={#AppRelease}
DefaultDirName={autopf}\ModernTechERP
DefaultGroupName=Modern Technology ERP
OutputDir=..\dist
OutputBaseFilename=ModernTechERP_Setup_{#AppRelease}
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\modern_tech_erp.exe

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Modern Technology ERP"; Filename: "{app}\modern_tech_erp.exe"
Name: "{autodesktop}\Modern Technology ERP"; Filename: "{app}\modern_tech_erp.exe"

[Run]
Filename: "{app}\modern_tech_erp.exe"; Description: "Launch Modern Technology ERP"; Flags: nowait postinstall skipifsilent
