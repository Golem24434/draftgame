[Setup]
AppId=AnimatedV
AppName=AnimatedV
AppVersion=0.1.0
DefaultDirName={localappdata}\Programs\AnimatedV
DefaultGroupName=AnimatedV
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\export
OutputBaseFilename=AnimatedV-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\AnimatedV.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "..\export\windows\AnimatedV.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\export\windows\Godot-License.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\addons\edgeflux_fx\LICENSE"; DestDir: "{app}"; DestName: "Edgeflux-License.txt"; Flags: ignoreversion

[Icons]
Name: "{group}\AnimatedV"; Filename: "{app}\AnimatedV.exe"

[Run]
Filename: "{app}\AnimatedV.exe"; Description: "{cm:LaunchProgram,AnimatedV}"; Flags: nowait postinstall skipifsilent
