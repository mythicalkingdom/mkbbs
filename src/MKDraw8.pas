{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKDraw8;

{$MODE OBJFPC}
{$H+}

{
     mkdraw8 [-c 16|256|24] [-f] [-v] [file.utf]      editor for UTF-8 screens (.utf): 24 bit colour, any Unicode character (MKDRAW8-PLAN.md)
     mkdraw8 -o out.utf file.utf                        read a file and write it again in the form mkdraw8 saves in (no terminal)

     The screen is 80 x 23 cells; the terminal needs UTF-8 and at least 80 x 25.  Esc (or F10) opens the menu of all commands, F1 the keys.
       -c  the colours of the terminal (16, 256 or 24 bit; the default is taken from COLORTERM and TERM)
       -f  go on although the terminal is not known to show UTF-8
       -v  only look: show the file and end on a key
       -o  no terminal: read the file and write it to out.utf
     The settings (pen colours, recent characters) are kept in ~/.config/mkdraw8 (MKU8Conf).
}

Uses SysUtils, MKFile, TuiCell, MKU8File, TuiScreen, TuiKeys, TuiTerm, MKU8Edit, MKU8Conf;

Const
  ScrW = 80;
  ScrH = 23;
  Usage = 'usage: mkdraw8 [-c 16|256|24] [-f] [-v] [file.utf]   or   mkdraw8 -o out.utf file.utf';

Var
  G: TTuiGrid;
  S: TTuiScreen;
  Ed: TU8Editor;
  Info: TU8LoadInfo;
  Name, OutName, Msg: String;
  Depth: Byte;
  Force, View: Boolean;
  I, TC, TR: Integer;


Procedure Fail(Const M: String; Code: Integer);
  Begin
  WriteLn(StdErr, 'mkdraw8: ', M);
  Halt(Code);
  End;


Function Report: String;
  Begin
  Report := '';
  If Info.Ignored > 0 Then
    Report := Report + '  ' + IntToStr(Info.Ignored) + ' sequences ignored';
  If Info.BadUtf8 > 0 Then
    Report := Report + '  ' + IntToStr(Info.BadUtf8) + ' invalid UTF-8';
  If Info.Cut > 0 Then
    Report := Report + '  ' + IntToStr(Info.Cut) + ' characters below row ' + IntToStr(ScrH) + ' cut';
  End;


Procedure NotUtf8(Const Why: String);
  Begin
  S.Close;
  Fail(Why + '; use mkdraw for CP437 screens, or -f to go on', 1);
  End;


Begin
  Name := '';
  OutName := '';
  Force := False;
  View := False;
  Depth := 255;
  I := 1;
  While I <= ParamCount Do
    Begin
    If ParamStr(I) = '-f' Then
      Force := True
    Else If ParamStr(I) = '-v' Then
      View := True
    Else If (ParamStr(I) = '-o') And (I < ParamCount) Then
      Begin
      Inc(I);
      OutName := ParamStr(I);
      End
    Else If (ParamStr(I) = '-c') And (I < ParamCount) Then
      Begin
      Inc(I);
      If ParamStr(I) = '16' Then Depth := 0
      Else If ParamStr(I) = '256' Then Depth := 1
      Else If (ParamStr(I) = '24') Or (ParamStr(I) = '24bit') Then Depth := 2
      Else Fail('-c takes 16, 256 or 24', 2);
      End
    Else If (Copy(ParamStr(I), 1, 1) = '-') And (ParamStr(I) <> '-') Then
      Fail('unknown option ' + ParamStr(I) + '  (' + Usage + ')', 2)
    Else
      Name := ParamStr(I);
    Inc(I);
    End;
  If ((OutName <> '') Or View) And (Name = '') Then
    Fail(Usage, 2);
  G := TTuiGrid.Create(ScrW, ScrH);
  FillChar(Info, SizeOf(Info), 0);
  If OutName <> '' Then
    Begin
    If Not U8LoadFile(G, Name, Info) Then
      Fail('cannot read ' + Name, 1);
    If Not U8SaveFile(G, OutName, False) Then
      Fail('cannot write ' + OutName, 1);
    If Report <> '' Then
      WriteLn(StdErr, 'mkdraw8: ', Name, ':', Report);
    Halt(0);
    End;
  If View Then
    Begin
    If Not U8LoadFile(G, Name, Info) Then
      Fail('cannot read ' + Name, 1);
    End
  Else If (Name <> '') And (Not mfFileExists(Name)) And (Pos('.', ExtractFileName(Name)) = 0) And mfFileExists(Name + '.utf') Then
    Name := Name + '.utf';

  If (Not TuiTermUtf8) And (Not Force) And TuiTermLocaleSet Then
    Fail('this terminal does not say UTF-8 (LANG, LC_ALL); use mkdraw for CP437 screens, or -f to go on', 1);
  If Not TuiTermSize(TC, TR) Then
    Fail('not a terminal', 1);
  If (TC < ScrW) Or (TR < ScrH + 2) Then
    Fail('the terminal is ' + IntToStr(TC) + ' x ' + IntToStr(TR) + ' and must be at least ' + IntToStr(ScrW) + ' x ' + IntToStr(ScrH + 2), 1);
  If Depth = 255 Then
    Depth := TuiTermDepth;
  S := TTuiScreen.Create(TC, TR, Depth);
  S.Mouse := Not View;
  If Not S.Open Then
    Fail('cannot use the terminal', 1);
  If (Not TuiTermUtf8) And (Not Force) Then
    Case TuiProbeUtf8 Of                                {the locale says nothing: ask the terminal}
      2: ;
      1: NotUtf8('this terminal shows CP437, not UTF-8');
    Else
      NotUtf8('cannot tell whether this terminal shows UTF-8');
    End;

  If View Then
    Begin
    S.ShowGrid(G, 0, 0, 0, 0, G.W, G.H);
    Msg := ' ' + ExtractFileName(Name) + '   ' + IntToStr(G.W) + ' x ' + IntToStr(G.H) + '   ' + IntToStr(Info.RowsUsed) + ' rows' + Report + '   (any key ends)';
    S.PutText(0, G.H + 1, StringOfChar(' ', TC), 0, TuiIndex(7), 0);
    S.PutText(0, G.H + 1, Msg, TuiIndex(0), TuiIndex(7), 0);
    S.Flush;
    TuiReadRaw(-1);
    End
  Else
    Begin
    Ed := TU8Editor.Create(G, S);
    LoadSettings(Ed);
    If Name <> '' Then
      Begin
      If mfFileExists(Name) Then
        Ed.OpenFile(Name)
      Else
        Begin
        Ed.Name := Name;
        Ed.Msg := 'new file';
        End;
      End;
    Ed.Run;
    SaveSettings(Ed);
    Ed.Free;
    End;
  S.Close;
  S.Free;
  G.Free;
End.
