; Inno Setup script for the readr Windows installer.
;
; Built in CI (see .github/workflows/build.yml), once per architecture:
;   ISCC /DAppVersion=1.0.42 /DArch=x64   /DBuildDir=<Release dir> /O<out dir> readr.iss
;   ISCC /DAppVersion=1.0.42 /DArch=arm64 /DBuildDir=<Release dir> /O<out dir> readr.iss
;
; Installs per user (no admin prompt) into %LOCALAPPDATA%\Programs\readr with a
; Start menu shortcut. The library in %APPDATA%\app.readr is left untouched on
; update and uninstall.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef Arch
  #define Arch "x64"
#endif
#ifndef BuildDir
  #error BuildDir must point at the flutter build output (runner\Release)
#endif

#if Arch == "arm64"
  #define ArchAllowed "arm64"
#else
  ; Also installs on Windows on ARM, which runs x64 apps emulated.
  #define ArchAllowed "x64compatible"
#endif

[Setup]
; Never change the AppId: it is how updates find the existing installation.
AppId={{B7A60C3B-80D2-4CD1-A3E6-78D61DE4D99B}
AppName=readr
AppVersion={#AppVersion}
AppVerName=readr {#AppVersion}
AppPublisher=readr
AppPublisherURL=https://github.com/johnnyjack123/readr
AppSupportURL=https://github.com/johnnyjack123/readr/issues
AppUpdatesURL=https://github.com/johnnyjack123/readr/releases
VersionInfoVersion={#AppVersion}.0
DefaultDirName={autopf}\readr
DefaultGroupName=readr
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed={#ArchAllowed}
ArchitecturesInstallIn64BitMode={#ArchAllowed}
OutputBaseFilename=readr-{#AppVersion}-windows-{#Arch}-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\readr.exe
UninstallDisplayName=readr
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Closes a running readr before files are replaced and restarts it afterwards.
CloseApplications=yes
RestartApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Old engine and plugin files from a previous version are replaced wholesale.
Type: filesandordirs; Name: "{app}\data"

[Icons]
Name: "{autoprograms}\readr"; Filename: "{app}\readr.exe"
Name: "{autodesktop}\readr"; Filename: "{app}\readr.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\readr.exe"; Description: "{cm:LaunchProgram,readr}"; Flags: nowait postinstall skipifsilent
