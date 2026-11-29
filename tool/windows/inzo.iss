; Inzo Windows installer (Inno Setup). Built by .github/workflows/build-windows.yml
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef ExeName
  #define ExeName "inzo.exe"
#endif
#ifndef Root
  #define Root "..\.."
#endif

[Setup]
AppId={{6B1E4C2A-9F3D-4A57-8E21-5C0D7A3B9E14}
AppName=Inzo
AppVersion={#AppVersion}
AppVerName=Inzo {#AppVersion}
AppPublisher=PEDICODE
AppPublisherURL=https://inzo.chat
AppSupportURL=https://inzo.chat/support
DefaultDirName={autopf}\Inzo
DefaultGroupName=Inzo
DisableProgramGroupPage=yes
; installs for this Windows user: no administrator prompt
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#Root}\out
OutputBaseFilename=Inzo-Setup-{#AppVersion}
SetupIconFile={#Root}\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#ExeName}
UninstallDisplayName=Inzo
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
; the wizard is in English (Inno Setup has no Persian); the steps are the usual Next → Install → Finish
WelcomeLabel2=This will install Inzo {#AppVersion} on your computer.%n%nInzo — all your shop's chats, orders and customers in one place.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#Root}\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Inzo"; Filename: "{app}\{#ExeName}"
Name: "{autodesktop}\Inzo"; Filename: "{app}\{#ExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#ExeName}"; Description: "{cm:LaunchProgram,Inzo}"; Flags: nowait postinstall skipifsilent
