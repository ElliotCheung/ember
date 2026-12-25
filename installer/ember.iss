; The installer for Ember, built with Inno Setup 6 (jrsoftware.org).
;
;   ISCC.exe /DAppVersion=0.3.4 installer\ember.iss
;
; It copies the built app into Program Files, adds Start menu entries and an
; uninstaller, and nothing else: no driver, no service, no registry settings
; of its own, nothing that starts with Windows unless that box is ticked.
; The one thing Ember itself can add later is the USB screen's start at
; sign-in, when that is switched on in Ember: the uninstaller takes that
; away again, and both setup and uninstall close the screen's unseen
; program first (the [Code] section at the end).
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

[Code]
// `ember.exe --screen` keeps the USB screen up to date. Its window is never
// shown, so nobody can be asked to close it: setup and uninstall ask it
// themselves, and it leaves the screen dark on its way out. The window's
// class and title are the ones in windows/runner/main.cpp.

function FindWindowW(ClassName, WindowName: String): HWND;
  external 'FindWindowW@user32.dll stdcall';
function GetWindowThreadProcessId(Wnd: HWND; var ProcessId: Cardinal): Cardinal;
  external 'GetWindowThreadProcessId@user32.dll stdcall';
function OpenProcess(Access: Cardinal; InheritHandle: Integer; ProcessId: Cardinal): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function TerminateProcess(Process: THandle; ExitCode: Cardinal): Integer;
  external 'TerminateProcess@kernel32.dll stdcall';
function WaitForSingleObject(Handle: THandle; Milliseconds: Cardinal): Cardinal;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(Handle: THandle): Integer;
  external 'CloseHandle@kernel32.dll stdcall';

function ScreenWindow: HWND;
begin
  Result := FindWindowW('FLUTTER_RUNNER_WIN32_WINDOW', 'Ember screen');
end;

// True once no screen program is left in this session.
function CloseScreenProgram: Boolean;
var
  Wnd: HWND;
  ProcessId: Cardinal;
  Process: THandle;
  Tries: Integer;
begin
  Wnd := ScreenWindow;
  if Wnd = 0 then
  begin
    Result := True;
    Exit;
  end;
  ProcessId := 0;
  GetWindowThreadProcessId(Wnd, ProcessId);
  // WM_CLOSE: it darkens the screen, lets go of it and ends.
  PostMessage(Wnd, 16, 0, 0);
  for Tries := 1 to 40 do
  begin
    Sleep(250);
    if ScreenWindow = 0 then Break;
  end;
  if (ScreenWindow <> 0) and (ProcessId <> 0) then
  begin
    // It did not answer in ten seconds. PROCESS_TERMINATE or SYNCHRONIZE.
    Process := OpenProcess($00100001, 0, ProcessId);
    if Process <> 0 then
    begin
      TerminateProcess(Process, 1);
      WaitForSingleObject(Process, 5000);
      CloseHandle(Process);
    end;
  end;
  // The window goes a moment before the process lets go of its files.
  Sleep(500);
  Result := ScreenWindow = 0;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if not CloseScreenProgram then
    Result := 'Ember is still drawing the USB screen and could not be closed. ' +
      'Switch the USB screen off in Ember, then run this setup again.';
end;

function InitializeUninstall: Boolean;
begin
  CloseScreenProgram;
  Result := True;
end;

// Ember adds one value of its own to Windows when the USB screen is switched
// on: its start at sign-in, under the Run key of the person who switched it
// on (native/ember_hw.cpp, ember_screen_startup). Setup never writes it, and
// the uninstaller takes it away for the person who uninstalls.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
    RegDeleteValue(HKEY_CURRENT_USER,
      'Software\Microsoft\Windows\CurrentVersion\Run', 'Ember USB screen');
end;
