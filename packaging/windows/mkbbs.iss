; SPDX-License-Identifier: GPL-3.0-or-later
; The Windows installer of MK (Inno Setup 6).  Made by tools/mkwininstall.sh, which gives the defines:
;   /DSrc=<repository>   /DBin=<folder with the .exe files>   /DVersion=<version>   /DOutDirX=<folder for the setup program>
; Silent install (all the questions have a command line form):
;   mkbbs-setup.exe /VERYSILENT /BBSDIR=C:\mkbbs\bbs /BBSNAME="My BBS" /SYSOP="Sysop Name" /SYSOPPW=secret1 [/TASKS="firewall"] [/DIR=...]
; What it does: the programs go to {app}\bin, the language files, games and hub scripts to {app}\share\mkbbs, the documents to {app}\doc.  The BBS itself is
; made by mksetup in the BBS folder (default C:\mkbbs\bbs) when that folder has no configuration; an existing BBS is never touched, and the uninstaller never removes it.

#ifndef Version
  #define Version "0.0"
#endif
#ifndef OutDirX
  #define OutDirX "."
#endif

[Setup]
AppId={{6F0E7C1A-3B52-4D8E-9A37-4D4B42A0C511}
AppName=MK BBS
AppVersion={#Version}
AppPublisher=Mark May
AppPublisherURL=https://github.com/mythicalkingdom/mkbbs
DefaultDirName={autopf}\MK BBS
DefaultGroupName=MK BBS
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDirX}
OutputBaseFilename=mkbbs-setup-{#Version}
Compression=lzma2
SolidCompression=yes
LicenseFile={#Src}\LICENSE
WizardStyle=modern
UninstallDisplayName=MK BBS
ChangesEnvironment=no

[Tasks]
Name: "firewall"; Description: "Let callers in through the Windows firewall (Telnet port 2323 to mklisten; needs an administrator install)"; Flags: unchecked; Check: IsAdminInstallMode

[Files]
Source: "{#Bin}\*.exe"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "{#Src}\lang\*.lc"; DestDir: "{app}\share\mkbbs\lang"; Flags: ignoreversion
Source: "{#Src}\games\cowsandbulls.pas"; DestDir: "{app}\share\mkbbs\games"; Flags: ignoreversion
Source: "{#Src}\games\wordguess*"; DestDir: "{app}\share\mkbbs\games"; Flags: ignoreversion
Source: "{#Src}\games\doctor.bas"; DestDir: "{app}\share\mkbbs\games"; Flags: ignoreversion
Source: "{#Src}\hubs\*.scr"; DestDir: "{app}\share\mkbbs\hubs"; Flags: ignoreversion
Source: "{#Src}\mklisten.example.json"; DestDir: "{app}\share\mkbbs"; Flags: ignoreversion
Source: "{#Src}\contrib\mkdraw\codes.mkd"; DestDir: "{app}\share\mkdraw"; Flags: ignoreversion
Source: "{#Src}\*.md"; DestDir: "{app}\doc"; Flags: ignoreversion

[Icons]
Name: "{group}\Start the BBS (mklisten)"; Filename: "{app}\bin\mklisten.exe"; Parameters: "-c ""{code:BbsDir}\mklisten.json"""; WorkingDir: "{code:BbsDir}"; Check: BbsExists
Name: "{group}\Check the BBS (mkcheck)"; Filename: "{cmd}"; Parameters: "/K ""{app}\bin\mkcheck.exe"" -c ""{code:BbsDir}"""; WorkingDir: "{code:BbsDir}"; Check: BbsExists
Name: "{group}\Configure the BBS (mkconfig)"; Filename: "{app}\bin\mkconfig.exe"; Parameters: "-c ""{code:BbsDir}"""; WorkingDir: "{code:BbsDir}"; Check: BbsExists
Name: "{group}\BBS folder"; Filename: "{code:BbsDir}"; Check: BbsExists
Name: "{group}\Documents"; Filename: "{app}\doc"
Name: "{group}\Uninstall MK BBS"; Filename: "{uninstallexe}"

[Run]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""MK BBS (mklisten)"" dir=in action=allow program=""{app}\bin\mklisten.exe"" protocol=TCP"; Flags: runhidden; Tasks: firewall

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""MK BBS (mklisten)"""; Flags: runhidden; RunOnceId: "FirewallRule"

[Code]
Var
  BbsPage: TInputDirWizardPage;
  InfoPage: TInputQueryWizardPage;
  MadeBbs: Boolean;

Function BbsDirParam: String;
  Begin
  Result := ExpandConstant('{param:BBSDIR|' + ExpandConstant('{sd}') + '\mkbbs\bbs}');
  End;

Procedure InitializeWizard;
  Begin
  BbsPage := CreateInputDirPage(wpSelectDir, 'The BBS folder', 'Where is the BBS to be kept?',
    'The configuration, the users, the messages and the files of the BBS go in this folder.  Keep the path short (about 30 characters): the BBS stores some paths in fixed-size fields.  ' +
    'It must be a folder the person who runs the BBS can write to (not Program Files).  A folder that already holds a BBS is left as it is.', False, '');
  BbsPage.Add('');
  BbsPage.Values[0] := BbsDirParam;
  InfoPage := CreateInputQueryPage(BbsPage.ID, 'The new BBS', 'Names and the sysop password',
    'These are used when the BBS is made (they are not asked again when the folder already holds a BBS).  The password is for the sysop account, 4 to 15 characters.');
  InfoPage.Add('Name of the BBS:', False);
  InfoPage.Add('Name of the sysop:', False);
  InfoPage.Add('Sysop password:', True);
  InfoPage.Values[0] := ExpandConstant('{param:BBSNAME|My BBS}');
  InfoPage.Values[1] := ExpandConstant('{param:SYSOP|Sysop}');
  InfoPage.Values[2] := ExpandConstant('{param:SYSOPPW|}');
  End;

Function BbsDir(Param: String): String;
  Begin
  If BbsPage <> Nil Then
    Result := RemoveBackslash(BbsPage.Values[0])
  Else
    Result := RemoveBackslash(BbsDirParam);
  End;

Function BbsExists: Boolean;
  Begin
  Result := FileExists(BbsDir('') + '\config.mk') Or FileExists(BbsDir('') + '\bbsconfig.json');
  End;

Function ShouldSkipPage(PageID: Integer): Boolean;
  Begin
  Result := False;
  If (BbsPage <> Nil) And (PageID = InfoPage.ID) Then
    Result := BbsExists;                  { an existing BBS: nothing to ask }
  End;

Function NextButtonClick(CurPageID: Integer): Boolean;
  Var
    P: String;
  Begin
  Result := True;
  If CurPageID = BbsPage.ID Then
    Begin
    P := BbsDir('');
    If (Length(P) < 4) Or (Pos('"', P) > 0) Then
      Begin
      MsgBox('Give a folder with a drive letter, for example C:\mkbbs\bbs.', mbError, MB_OK);
      Result := False;
      End
    Else If Length(P) > 40 Then
      Begin
      MsgBox('The folder name is too long (40 characters at most): the BBS keeps some paths in 50 characters.', mbError, MB_OK);
      Result := False;
      End
    Else If Pos(LowerCase(ExpandConstant('{commonpf}')), LowerCase(P)) = 1 Then
      Begin
      MsgBox('Choose a folder outside Program Files: the BBS has to write there.', mbError, MB_OK);
      Result := False;
      End;
    End
  Else If CurPageID = InfoPage.ID Then
    Begin
    If (Pos('"', InfoPage.Values[0]) > 0) Or (Pos('"', InfoPage.Values[1]) > 0) Or (Trim(InfoPage.Values[0]) = '') Or (Trim(InfoPage.Values[1]) = '') Then
      Begin
      MsgBox('Give a name for the BBS and for the sysop (no quotation marks).', mbError, MB_OK);
      Result := False;
      End
    Else If (Length(InfoPage.Values[2]) < 4) Or (Length(InfoPage.Values[2]) > 15) Or (Pos('"', InfoPage.Values[2]) > 0) Then
      Begin
      MsgBox('The sysop password must be 4 to 15 characters (no quotation marks).', mbError, MB_OK);
      Result := False;
      End;
    End;
End;

Procedure MakeBbs;
  Var
    Dir, Args, Log, Cmd, Said: String;
    Rc: Integer;
    Lines: TArrayOfString;
    i: Integer;
  Begin
  Dir := BbsDir('');
  If BbsExists Then
    Exit;
  Log := ExpandConstant('{tmp}\mksetup.log');
  Args := '-d "' + Dir + '" -L "' + ExpandConstant('{app}\share\mkbbs\lang') + '" -n "' + InfoPage.Values[0] + '" -s "' + InfoPage.Values[1] + '" -y';
  If (Length(InfoPage.Values[2]) >= 4) And (Length(InfoPage.Values[2]) <= 15) Then
    Args := Args + ' -u -p "' + InfoPage.Values[2] + '"';    { a silent install without a good /SYSOPPW makes no sysop account }
  Cmd := '/C ""' + ExpandConstant('{app}\bin\mksetup.exe') + '" ' + Args + ' > "' + Log + '" 2>&1"';
  Exec(ExpandConstant('{cmd}'), Cmd, '', SW_HIDE, ewWaitUntilTerminated, Rc);
  MadeBbs := (Rc = 0) And BbsExists;
  If Not MadeBbs Then
    Begin
    If Not WizardSilent Then
      Begin
      If LoadStringsFromFile(Log, Lines) Then
        Begin
        Said := '';
        For i := 0 To GetArrayLength(Lines) - 1 Do
          Said := Said + Lines[i] + #13#10;
        End;
      MsgBox('The BBS could not be made in ' + Dir + ' (mksetup ended with ' + IntToStr(Rc) + ').'#13#10#13#10 + Said, mbError, MB_OK);
      End;
    End
  Else If Not WizardSilent Then
    Begin
    Said := '';
    If LoadStringsFromFile(Log, Lines) Then
      For i := 0 To GetArrayLength(Lines) - 1 Do
        If Pos('Sysop monitor:', Lines[i]) = 1 Then
          Said := Lines[i];
    MsgBox('The BBS was made in ' + Dir + '.'#13#10#13#10 + Said + #13#10#13#10 +
           'The monitor password is shown only now: write it down (the configuration keeps a hash).'#13#10'Start the BBS from the Start menu: MK BBS > Start the BBS.', mbInformation, MB_OK);
    End;
  If WizardSilent Then
    FileCopy(Log, Dir + '\mksetup.log', False);
  End;

Procedure CurStepChanged(CurStep: TSetupStep);
  Begin
  If CurStep = ssPostInstall Then
    MakeBbs;
  End;
