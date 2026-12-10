{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Conf;   {mkdraw8: the settings file (MKDRAW8-PLAN.md, phase 6), on mktui's TTuiConf}

{$MODE OBJFPC}
{$H+}

{
     ~/.config/mkdraw8 ($XDG_CONFIG_HOME/mkdraw8; %APPDATA%\mkdraw8 on Windows; MKDRAW8_CONFIG names another file): lines of key=value.
       penfg=, penbg=   default | i:N (palette index) | rgb:RRGGBB
       penflags=N       the bold / underline bits of the pen
       fillch=HEX       the character Alt-F fills with
       recent=HEX,HEX   the characters of the picker, the last one first
       cursor=N         how the cursor shows (Alt-G)
       picdir=PATH      the folder of the last imported picture
       line=N           the line style (0 off .. 4 rounded) is not kept: lines start off
       theme.<role>=    a colour of the dialogs (TuiTheme: "fg bg flags", e.g. theme.selected=i:15 i:4 b)
     Unknown lines are ignored (and kept when the file is written); a file that cannot be read gives the defaults.
}

Interface

Uses MKU8Edit;

Function SettingsPath: String;
Procedure LoadSettings(Ed: TU8Editor);
Procedure SaveSettings(Ed: TU8Editor);

Implementation

Uses SysUtils, TuiCell, TuiChars, TuiConf;

Function SettingsPath: String;
  Begin
  SettingsPath := TuiSettingsPath('mkdraw8', 'MKDRAW8_CONFIG');
  End;


Procedure LoadSettings(Ed: TU8Editor);
  Var
    Cf: TTuiConf;
    C: TTuiColour;
    U: LongWord;
  Begin
  Cf := TTuiConf.CreateAt(SettingsPath);
  Try
    If Not Cf.Load Then
      Exit;
    If TuiParseColour(Cf.Get('penfg', ''), C) Then Ed.PenFg := C;
    If TuiParseColour(Cf.Get('penbg', ''), C) Then Ed.PenBg := C;
    If Cf.Has('penflags') Then Ed.PenFl := Cf.GetInt('penflags', 0) And (cfBold Or cfUnderline);
    If Cf.Has('cursor') Then Ed.CursorStyle := Cf.GetInt('cursor', 4) Mod 5;
    If Cf.Has('picdir') Then Ed.PicDir := Cf.Get('picdir', '');
    If TuiParseCodePoint(Cf.Get('fillch', ''), U) Then Ed.FillCh := U;
    If Cf.Has('recent') Then Ed.Recent.FromText(Cf.Get('recent', ''));
    Cf.LoadTheme;
  Finally
    Cf.Free;
  End;
  End;


Procedure SaveSettings(Ed: TU8Editor);
  Var
    Cf: TTuiConf;
  Begin
  If SettingsPath = '' Then
    Exit;
  Cf := TTuiConf.CreateAt(SettingsPath);
  Try
    Cf.Load;                                              {the lines of other versions, and of the user, are kept}
    Cf.SetValue('penfg', TuiColourText(Ed.PenFg));
    Cf.SetValue('penbg', TuiColourText(Ed.PenBg));
    Cf.SetInt('penflags', Ed.PenFl);
    Cf.SetInt('cursor', Ed.CursorStyle);
    If Ed.PicDir <> '' Then
      Cf.SetValue('picdir', Ed.PicDir);
    If Ed.FillCh <> 0 Then
      Cf.SetValue('fillch', IntToHex(Ed.FillCh, 4));
    If Ed.Recent.Count > 0 Then
      Cf.SetValue('recent', Ed.Recent.ToText);
    Cf.Save;
  Finally
    Cf.Free;
  End;
  End;


End.
