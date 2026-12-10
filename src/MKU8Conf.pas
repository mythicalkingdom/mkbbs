{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Conf;   {mkdraw8: the settings file (MKDRAW8-PLAN.md, phase 6)}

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
     Unknown lines are ignored; a file that cannot be read gives the defaults.
}

Interface

Uses MKU8Edit;

Function SettingsPath: String;
Procedure LoadSettings(Ed: TU8Editor);
Procedure SaveSettings(Ed: TU8Editor);

Implementation

Uses SysUtils, Classes, MKFile, MKU8Cell, MKU8Chars;

Function SettingsPath: String;
  Var
    D: String;
  Begin
  D := GetEnvironmentVariable('MKDRAW8_CONFIG');
  If D <> '' Then
    Begin
    SettingsPath := D;
    Exit;
    End;
  {$IFDEF MSWINDOWS}
  D := GetEnvironmentVariable('APPDATA');
  If D = '' Then
    Begin
    SettingsPath := '';
    Exit;
    End;
  SettingsPath := IncludeTrailingPathDelimiter(D) + 'mkdraw8';
  {$ELSE}
  D := GetEnvironmentVariable('XDG_CONFIG_HOME');
  If D = '' Then
    Begin
    D := GetEnvironmentVariable('HOME');
    If D = '' Then
      Begin
      SettingsPath := '';
      Exit;
      End;
    D := IncludeTrailingPathDelimiter(D) + '.config';
    End;
  SettingsPath := IncludeTrailingPathDelimiter(D) + 'mkdraw8';
  {$ENDIF}
  End;


Function ColourText(C: TU8Colour): String;
  Begin
  Case U8Kind(C) Of
    ckIndex: ColourText := 'i:' + IntToStr(C And $FF);
    ckRgb: ColourText := 'rgb:' + IntToHex(C And $FFFFFF, 6);
  Else
    ColourText := 'default';
  End;
  End;


Function ParseColour(Const T: String; Var C: TU8Colour): Boolean;
  Var
    N: Integer;
  Begin
  ParseColour := False;
  If T = 'default' Then
    C := 0
  Else If Copy(T, 1, 2) = 'i:' Then
    Begin
    N := StrToIntDef(Copy(T, 3, 9), -1);
    If (N < 0) Or (N > 255) Then Exit;
    C := U8Index(N);
    End
  Else If (Copy(T, 1, 4) = 'rgb:') And (Length(T) = 10) Then
    Begin
    N := StrToIntDef('$' + Copy(T, 5, 6), -1);
    If N < 0 Then Exit;
    C := U8Rgb((N Shr 16) And $FF, (N Shr 8) And $FF, N And $FF);
    End
  Else
    Exit;
  ParseColour := True;
  End;


Procedure LoadSettings(Ed: TU8Editor);
  Var
    L, R: TStringList;
    P, I, J: Integer;
    K, V, T: String;
    C: TU8Colour;
    U: LongWord;
  Begin
  P := 0;
  K := SettingsPath;
  If (K = '') Or (Not mfFileExists(K)) Then
    Exit;
  L := TStringList.Create;
  Try
    Try
      mfLoadList(L, K);
    Except
      Exit;
    End;
    For I := 0 To L.Count - 1 Do
      Begin
      P := Pos('=', L[I]);
      If P < 2 Then
        Continue;
      K := LowerCase(Trim(Copy(L[I], 1, P - 1)));
      V := Trim(Copy(L[I], P + 1, 2000));
      If K = 'penfg' Then
        Begin If ParseColour(V, C) Then Ed.PenFg := C; End
      Else If K = 'penbg' Then
        Begin If ParseColour(V, C) Then Ed.PenBg := C; End
      Else If K = 'penflags' Then
        Ed.PenFl := StrToIntDef(V, 0) And (cfBold Or cfUnderline)
      Else If K = 'cursor' Then
        Ed.CursorStyle := StrToIntDef(V, 4) Mod 5
      Else If K = 'picdir' Then
        Ed.PicDir := V
      Else If K = 'fillch' Then
        Begin If ParseCodePoint(V, U) Then Ed.FillCh := U; End
      Else If K = 'recent' Then
        Begin
        R := TStringList.Create;
        Try
          R.CommaText := V;
          RecentN := 0;
          For J := R.Count - 1 Downto 0 Do                 {the list is written with the last one first: put the oldest in first}
            If ParseCodePoint(R[J], U) Then
              RememberChar(U);
        Finally
          R.Free;
        End;
        End;
      End;
  Finally
    L.Free;
  End;
  End;


Procedure SaveSettings(Ed: TU8Editor);
  Var
    L: TStringList;
    I: Integer;
    T, D: String;
  Begin
  T := SettingsPath;
  If T = '' Then
    Exit;
  D := ExtractFileDir(T);
  If (D <> '') And (Not mfDirExists(D)) Then
    Try
      mfMkDir(D);
    Except
      Exit;
    End;
  L := TStringList.Create;
  Try
    L.Add('penfg=' + ColourText(Ed.PenFg));
    L.Add('penbg=' + ColourText(Ed.PenBg));
    L.Add('penflags=' + IntToStr(Ed.PenFl));
    L.Add('cursor=' + IntToStr(Ed.CursorStyle));
    If Ed.PicDir <> '' Then
      L.Add('picdir=' + Ed.PicDir);
    If Ed.FillCh <> 0 Then
      L.Add('fillch=' + IntToHex(Ed.FillCh, 4));
    If RecentN > 0 Then
      Begin
      T := '';
      For I := 0 To RecentN - 1 Do
        Begin
        If T <> '' Then T := T + ',';
        T := T + IntToHex(Recent[I], 4);
        End;
      L.Add('recent=' + T);
      End;
    Try
      mfSaveList(L, SettingsPath);
    Except
    End;
  Finally
    L.Free;
  End;
  End;


End.
