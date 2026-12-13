{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKUserEd;

{$I MKB.Def}

{
     User file editor for the MK BBS (mktui, text mode).  MK (or RA,
     QUICK, SBBS) names the BBS config directory, as for mk.  Converted from
     the Object Professional MKUSERED.

        Edit      change the user          Next / Prior   next / previous user (Right / Left, Down / Up too)
        First     Home     Last   End      Search         find a name (Alt-L: again)
        Add       a new user               Delete         mark / unmark deleted
        GoTo      a user number            Validate       apply a template (1-9)
        Alt-C     the validation templates Q / Esc        leave

     The screen shows the user at the current position of the user file; Edit
     opens all the fields in one dialog, OK writes them back.
}

Uses
  
  MKString, MKFile, MKGlobT, MKCfgAbs, MKRCfgMK, MKCfgNew, MKRCfgRA, MKCfgQB, MKCfgSB,
  MKName, MKUserFm, CfgBox, MKUserTui, MKPwd;


Var

  BbsType: Word;

Begin
BbsType := DetectBbsType;
Config := Nil;
Case BbsType Of
  1: Config := NewMKConfig(True);
  2: Config := New(RARCfgObjPtr, Init);
  3: Config := New(QBCfgObjPtr, Init);
  4: Config := New(SBCfgObjPtr, Init);
  End;
If Config = Nil Then
  Begin
  WriteLn(StdErr, 'Fatal Error: Environment variable not found (MK, RA, QUICK or SBBS)');
  Halt(42);
  End;
Config^.Load;
If Config^.GetError <> 0 Then
  Begin
  WriteLn(StdErr, 'Unable to Load BBS Config Info');
  Halt(41);
  End;
If BbsType = 1 Then
  If ExtUsersFormat(Config^.FindBbsFile('extusers.bbs') + 'extusers.bbs') <> 0 Then
    Begin
    WriteLn(StdErr, 'extusers.bbs has the record of the older version: run  mkpwconv -x  once (it keeps the old file as extusers.bbs.old)');
    Halt(43);
    End;
PwdModeFromConfig;
LoadCfg;
NameSearch.Init;
NameSearch.SetBbsType(BbsType);
NameSearch.SetCreate(True);               {a BBS without users: the file is made when the first one is added}
NameSearch.GoToPosition(0);
LoadUser;

RunUserTui;

NameSearch.Done;
SaveCfg;
Dispose(Config, Done);
End.
