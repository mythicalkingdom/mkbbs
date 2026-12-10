{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKDraw8;

{$MODE OBJFPC}
{$H+}

{
     mkdraw8 [-c 16|256|24] [-f] [-o out.utf] file.utf      UTF-8 screens (.utf): 24 bit colour, sextants and octants (MKDRAW8-PLAN.md)

     Phase 1 (of MKDRAW8-PLAN.md): a viewer.  It shows the file on a UTF-8 terminal of at least 80 x 25 and ends on a key.  The editor comes in the next phases.
       -c  the colours of the terminal (16, 256 or 24 bit; the default is taken from COLORTERM and TERM)
       -f  go on although the locale does not say UTF-8
       -o  no terminal: read the file and write it again (the form mkdraw8 saves in) to out.utf
}

Uses SysUtils, MKU8Cell, MKU8File, MKU8Scr;

Const
  ScrW = U8DefW;
  ScrH = U8DefH;

Var
  G: TU8Grid;
  S: TU8Screen;
  Info: TU8LoadInfo;
  Name, OutName, Msg: String;
  Depth: Byte;
  Force: Boolean;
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


Begin
  Name := '';
  OutName := '';
  Force := False;
  Depth := 255;
  I := 1;
  While I <= ParamCount Do
    Begin
    If ParamStr(I) = '-f' Then
      Force := True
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
      Fail('unknown option ' + ParamStr(I) + '  (usage: mkdraw8 [-c 16|256|24] [-f] [-o out.utf] file.utf)', 2)
    Else
      Name := ParamStr(I);
    Inc(I);
    End;
  If Name = '' Then
    Fail('usage: mkdraw8 [-c 16|256|24] [-f] [-o out.utf] file.utf', 2);
  G := TU8Grid.Create(ScrW, ScrH);
  If Not U8LoadFile(G, Name, Info) Then
    Fail('cannot read ' + Name, 1);
  If OutName <> '' Then
    Begin
    If Not U8SaveFile(G, OutName, False) Then
      Fail('cannot write ' + OutName, 1);
    If Report <> '' Then
      WriteLn(StdErr, 'mkdraw8: ', Name, ':', Report);
    Halt(0);
    End;

  If (Not TerminalUtf8) And (Not Force) Then
    Fail('this terminal does not say UTF-8 (LANG, LC_ALL); use mkdraw for CP437 screens, or -f to go on', 1);
  If Not TerminalSize(TC, TR) Then
    Fail('not a terminal', 1);
  If (TC < ScrW) Or (TR < ScrH + 2) Then
    Fail('the terminal is ' + IntToStr(TC) + ' x ' + IntToStr(TR) + ' and must be at least ' + IntToStr(ScrW) + ' x ' + IntToStr(ScrH + 2), 1);
  If Depth = 255 Then
    Depth := TerminalDepth;
  S := TU8Screen.Create(TC, TR, Depth);
  If Not S.Open Then
    Fail('cannot use the terminal', 1);
  S.ShowGrid(G, 0, 0, 0, 0, G.W, G.H);
  Msg := ' ' + ExtractFileName(Name) + '   ' + IntToStr(G.W) + ' x ' + IntToStr(G.H) + '   ' + IntToStr(Info.RowsUsed) + ' rows' + Report + '   (any key ends)';
  S.PutText(0, G.H + 1, StringOfChar(' ', TC), 0, U8Index(7), 0);
  S.PutText(0, G.H + 1, Msg, U8Index(0), U8Index(7), 0);
  S.Flush;
  S.ReadByte(-1);
  S.Close;
  S.Free;
  G.Free;
End.
