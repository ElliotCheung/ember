; The installer for Ember, built with Inno Setup 6 (jrsoftware.org).
;
;   ISCC.exe /DAppVersion=0.2.0 installer\ember.iss
;
; It copies the built app into Program Files, adds Start menu entries and an
; uninstaller, and nothing else: no driver, no service, no registry settings
; of its own, nothing that starts with Windows unless that box is ticked.
; The workflow in .github/workflows/windows.yml builds it, installs it and
; uninstalls it again on every push.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
; The folder with ember.exe in it, as `flutter build windows` leaves it.
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\dist\setup"
#endif
; windows/runner/main.cpp holds a mutex of this name while Ember or its
; widget runs, so setup and uninstall can ask for them to be closed first.
#define RunningMutex "EmberRunning-02463F36-DE8E-4766-969A-02174C173D6B"

[Setup]
AppId={{02463F36-DE8E-4766-969A-02174C173D6B}
AppName=Ember
AppVersion={#AppVersion}
AppVerName=Ember {#AppVersion}
AppPublisher=Ember, an independent project
VersionInfoVersion={#AppVersion}
VersionInfoDescription=Ember setup
DefaultDirName={autopf}\Ember
DefaultGroupName=Ember
DisableProgramGroupPage=yes
; Ember asks for administrator rights to reach the NUC's firmware, so its
; files belong where only an administrator can change them.
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
AppMutex={#RunningMutex}
CloseApplications=yes
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=Ember-{#AppVersion}-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
WizardStyle=modern
WizardSmallImageFile=mark.png
InfoBeforeFile=before.txt
UninstallDisplayName=Ember
UninstallDisplayIcon={app}\ember.exe
Compression=lzma2/max
SolidCompression=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Put a shortcut to Ember on the &desktop"; Flags: unchecked
Name: "widgetstartup"; Description: "Open the desktop &widget at sign-in, for everyone who uses this computer"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Excludes: "\README.md"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Ember"; Filename: "{app}\ember.exe"; WorkingDir: "{app}"
Name: "{group}\Ember desktop widget"; Filename: "{app}\ember.exe"; Parameters: "--widget"; WorkingDir: "{app}"
Name: "{autodesktop}\Ember"; Filename: "{app}\ember.exe"; WorkingDir: "{app}"; Tasks: desktopicon
Name: "{autostartup}\Ember desktop widget"; Filename: "{app}\ember.exe"; Parameters: "--widget"; WorkingDir: "{app}"; Tasks: widgetstartup

[Run]
Filename: "{app}\ember.exe"; Description: "Open Ember"; Flags: nowait postinstall skipifsilent
