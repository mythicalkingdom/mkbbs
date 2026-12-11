{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKQwkCfg;

{$I MKB.Def}

{
     MKQwkCfg - configuration of the offline mail door (config.mko), Free Vision, converted from MKQWKCFG.PAS.
     Run it in the directory of config.mko (or where the PATH finds it) with MK (or RA, QUICK, SBBS) set to the BBS
     configuration directory as for mk.  A new config.mko is made with defaults for this machine (zip, sz ... found in
     the PATH).  The conference settings (confs.mko) and the user records (users.mko) are in the "common path".
}

Uses
  
  MKString, MKCfgAbs, MKGlobT, MKQwkG, CfgQwk, MKQwkTui;


Var

  Chosen: Word;
  Loaded: Boolean;

Begin
WriteLn('MKQwkCfg - Offline Mail Door Configuration');
LoadBbsCfg;
If Config = Nil Then
  Begin
  WriteLn(StdErr, 'No configuration: set MK (or RA, QUICK, SBBS) to the BBS config directory');
  Halt(1);
  End;
QwkSetDefaults;
Loaded := LoadQwkCfg;
If Not Loaded Then
  WriteLn('No config.mko found: it is made with defaults')
Else
  QwkFixPaths;

Chosen := RunQwkTui;

If Chosen = 1 Then
  Begin
  If SaveQwkCfg Then
    WriteLn('config.mko saved')
  Else
    WriteLn('Error saving config.mko');
  End
Else
  WriteLn('Changes not saved');
End.
