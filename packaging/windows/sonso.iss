; Inno Setup script for the Windows installer. Build with:
;   iscc /DAppVersion=0.15.0 packaging\windows\sonso.iss
; Installs for the current user only (no administrator rights needed).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{6F0B7C3A-4D5E-4B7A-9A1E-5C0D5A7E2B11}
AppName=Sonso
AppVersion={#AppVersion}
AppPublisher=BANAANGA
AppPublisherURL=https://github.com/BANAANGA/sonso
DefaultDirName={autopf}\Sonso
DefaultGroupName=Sonso
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=sonso-{#AppVersion}-windows-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sonso.exe
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
WizardStyle=modern

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Sonso"; Filename: "{app}\sonso.exe"
Name: "{autodesktop}\Sonso"; Filename: "{app}\sonso.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Run]
; Also runs after a silent update, so Sonso comes back by itself.
Filename: "{app}\sonso.exe"; Description: "Start Sonso"; Flags: nowait postinstall
