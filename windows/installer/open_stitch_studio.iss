; Open Stitch Studio — Inno Setup 6 Windows Installer Script
; Outputs: dist\OpenStitchStudio-v0.7.0-setup.exe
;
; Compile from repo root with:
;   ISCC.exe windows\installer\open_stitch_studio.iss

#define MyAppName "Open Stitch Studio"
#define MyAppVersion "0.7.0"
#define MyAppPublisher "Open Stitch Studio"
#define MyAppURL "https://github.com/Diegomerck/open-stitch-studio"
#define MyAppExeName "open_stitch_studio.exe"
#define MyAppAssocName "Open Stitch Studio Project"
#define MyAppAssocExt ".ostitch"
#define MyAppAssocKey "OpenStitchStudio.Project"
#define ReleaseDir "..\..\build\windows\x64\runner\Release"
#define RustDll "..\..\rust\open_stitch_core\target\release\open_stitch_core.dll"

[Setup]
AppId={{B4A8D9E2-6F1C-4C3A-9D5E-2F7A1C8E0B42}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
LicenseFile=..\..\LICENSE
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
OutputDir=..\..\dist
OutputBaseFilename=OpenStitchStudio-v0.7.0-setup
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ChangesAssociations=yes
VersionInfoVersion=0.7.0.0
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[CustomMessages]
english.AssociateOstitch=Associate %1 project files ({#MyAppAssocExt}) with {#MyAppName}
spanish.AssociateOstitch=Asociar archivos de proyecto %1 ({#MyAppAssocExt}) con {#MyAppName}

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "associate_ostitch"; Description: "{cm:AssociateOstitch,{#MyAppName}}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; Full Flutter Windows release bundle (exe, flutter_windows.dll, plugins, data/)
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Excludes: "open_stitch_core.dll"; Flags: ignoreversion recursesubdirs createallsubdirs
; Explicit Rust native core library placed next to open_stitch_studio.exe
Source: "{#RustDll}"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autoprograms}\{#MyAppName}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Register .ostitch project file association under HKA (works for per-user and admin installs)
Root: HKA; Subkey: "Software\Classes\{#MyAppAssocExt}"; ValueType: string; ValueName: ""; ValueData: "{#MyAppAssocKey}"; Flags: uninsdeletevalue; Tasks: associate_ostitch
Root: HKA; Subkey: "Software\Classes\{#MyAppAssocExt}\OpenWithProgids"; ValueType: string; ValueName: "{#MyAppAssocKey}"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associate_ostitch
Root: HKA; Subkey: "Software\Classes\{#MyAppAssocKey}"; ValueType: string; ValueName: ""; ValueData: "{#MyAppAssocName}"; Flags: uninsdeletekey; Tasks: associate_ostitch
Root: HKA; Subkey: "Software\Classes\{#MyAppAssocKey}\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"; Tasks: associate_ostitch
Root: HKA; Subkey: "Software\Classes\{#MyAppAssocKey}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Tasks: associate_ostitch

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
