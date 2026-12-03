{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKBanList;   {Ban lists: addresses and nets (banip.lst, read by mklisten) and names (banname.lst, read by mk)}

{$MODE OBJFPC}
{$H+}

{
     A ban list is a text file the sysop can edit.  One entry a line; empty lines and lines that start with # or ; are comments.

         pattern  [until=DATE]  [# reason]

     pattern   in banip.lst an address or a net: 203.0.113.7, 203.0.113.0/24, 2001:db8::/32;  in banname.lst a name with * (anything) and ? (one character), any case:
               "fake sysop", *admin*, root.  A pattern with blanks is in quotes.  A name is matched as a whole, so a pattern for a part of a name has stars around it.
     until=    the entry holds until the end of that day: until=2027-01-31, or until a time of the day: until=2027-01-31T18:30.  Without it the entry holds until it is taken out.
     # reason  what the log says when the entry is used (and what mkban list shows).

     The lists are read again when the file changes.  Entries whose time is over are ignored (mkban purge takes them out of the file).
}

Interface

Type
  TBanEntry = Record
    Pattern: String;
    Until_: Int64;                      {UNIX seconds; 0 = no end}
    Reason: String;
    End;
  TBanList = Array Of TBanEntry;

Procedure BanLoad(Const FileName: String; Var L: TBanList);
  {the entries of the file (all of them, also those that are over); an empty list when the file is not there}

Function BanFileStamp(Const FileName: String): Int64;
  {the time of the file as a number that changes when the file does (0: not there)}

Function BanActive(Const E: TBanEntry): Boolean;

Function BanFindIp(Const L: TBanList; Const Addr: String; Var Idx: LongInt): Boolean;
  {Addr is inside an entry that is in force}

Function BanFindName(Const L: TBanList; Const Name: String; Var Idx: LongInt): Boolean;
  {the name fits an entry that is in force (the whole name, any case, * and ?)}

Function BanGlob(Const Pattern, S: String): Boolean;
  {* and ? against S, any case}

Function BanParseUntil(Const S: String; Var T: Int64): Boolean;
  {2027-01-31 (to the end of that day) or 2027-01-31T18:30, local time}

Function BanUntilText(T: Int64): String;

Function BanAdd(Const FileName, Pattern: String; Until_: Int64; Const Reason: String; Var Err: String): Boolean;
  {the entry is put at the end of the file (an entry with the same pattern is replaced); the file is replaced as a whole}

Function BanRemove(Const FileName, Pattern: String): Integer;
  {takes out the entries with this pattern (any case, an address in its other spelling too); the number taken out}

Function BanPurge(Const FileName: String): Integer;
  {takes out the entries that are over; the number}

Function BanLine(Const E: TBanEntry): String;

Function BanFileOfConfig(Const CfgFile: String): String;
  {the file of the address bans for the mklisten configuration CfgFile: its "banlist" (a relative name is in the folder of the configuration), else banip.lst in that folder}

Implementation

Uses MKFile, MKPlat, SysUtils, Classes, DateUtils, fpjson, jsonparser, MKNet;


Function BanFileStamp(Const FileName: String): Int64;
  Var
    St: TMKStat;

  Begin
  If mfFpStat(FileName, St) = 0 Then
    Result := Int64(St.st_mtime) * 4294967296 + (St.st_size And $FFFFFFFF)
  Else
    Result := 0;
  End;


Function BanParseUntil(Const S: String; Var T: Int64): Boolean;
  Var
    Y, M, D, H, N: Integer;
    DT: TDateTime;

  Begin
  Result := False;
  If (Length(S) <> 10) And (Length(S) <> 16) Then
    Exit;
  Y := StrToIntDef(Copy(S, 1, 4), -1);
  M := StrToIntDef(Copy(S, 6, 2), -1);
  D := StrToIntDef(Copy(S, 9, 2), -1);
  If (S[5] <> '-') Or (S[8] <> '-') Or Not TryEncodeDate(Y, M, D, DT) Then
    Exit;
  If Length(S) = 16 Then
    Begin
    H := StrToIntDef(Copy(S, 12, 2), -1);
    N := StrToIntDef(Copy(S, 15, 2), -1);
    If (S[11] <> 'T') Or (S[14] <> ':') Or (H < 0) Or (H > 23) Or (N < 0) Or (N > 59) Then
      Exit;
    DT := DT + EncodeTime(H, N, 0, 0);
    End
  Else
    DT := DT + EncodeTime(23, 59, 59, 0);
  T := DateTimeToUnix(DT, False);
  Result := True;
  End;


Function BanUntilText(T: Int64): String;
  Var
    DT: TDateTime;

  Begin
  If T = 0 Then
    Exit('');
  DT := UnixToDateTime(T, False);
  If Frac(DT) >= EncodeTime(23, 59, 59, 0) - 1 / 86400000 Then
    Result := FormatDateTime('yyyy-mm-dd', DT)
  Else
    Result := FormatDateTime('yyyy-mm-dd"T"hh:nn', DT);
  End;


Function ParseLine(Const Line: String; Var E: TBanEntry): Boolean;
  Var
    S, W, Rest: String;
    p, q: Integer;
    T: Int64;

  Begin
  Result := False;
  S := Trim(Line);
  If (S = '') Or (S[1] = '#') Or (S[1] = ';') Then
    Exit;
  E.Until_ := 0;
  E.Reason := '';
  If S[1] = '"' Then
    Begin
    q := Pos('"', Copy(S, 2, Length(S)));
    If q = 0 Then
      Exit;
    E.Pattern := Copy(S, 2, q - 1);
    Rest := Trim(Copy(S, q + 2, Length(S)));
    End
  Else
    Begin
    p := 1;
    While (p <= Length(S)) And (S[p] > ' ') And (S[p] <> '#') Do
      Inc(p);
    E.Pattern := Copy(S, 1, p - 1);
    Rest := Trim(Copy(S, p, Length(S)));
    End;
  If E.Pattern = '' Then
    Exit;
  While (Rest <> '') And (Rest[1] <> '#') Do
    Begin
    p := 1;
    While (p <= Length(Rest)) And (Rest[p] > ' ') Do
      Inc(p);
    W := Copy(Rest, 1, p - 1);
    If LowerCase(Copy(W, 1, 6)) = 'until=' Then
      Begin
      If BanParseUntil(Copy(W, 7, 20), T) Then
        E.Until_ := T
      Else
        Exit;                                      {a date that is no date: the line is not taken (the entry would hold for ever)}
      End;
    Rest := Trim(Copy(Rest, p, Length(Rest)));
    End;
  If (Rest <> '') And (Rest[1] = '#') Then
    E.Reason := Trim(Copy(Rest, 2, Length(Rest)));
  Result := True;
  End;


Procedure BanLoad(Const FileName: String; Var L: TBanList);
  Var
    Lines: TStringList;
    i: Integer;
    E: TBanEntry;

  Begin
  SetLength(L, 0);
  If Not mfFileExists(FileName) Then
    Exit;
  Lines := TStringList.Create;
  Try
    Try
      mfLoadList(Lines, FileName);
    Except
      Exit;
    End;
    For i := 0 To Lines.Count - 1 Do
      If ParseLine(Lines[i], E) Then
        Begin
        SetLength(L, Length(L) + 1);
        L[High(L)] := E;
        End;
  Finally
    Lines.Free;
  End;
  End;


Function BanActive(Const E: TBanEntry): Boolean;
  Begin
  Result := (E.Until_ = 0) Or (E.Until_ > DateTimeToUnix(Now, False));
  End;


Function BanFindIp(Const L: TBanList; Const Addr: String; Var Idx: LongInt): Boolean;
  Var
    i: Integer;

  Begin
  Result := False;
  For i := 0 To High(L) Do
    If BanActive(L[i]) And NetMatch(Addr, L[i].Pattern) Then
      Begin
      Idx := i;
      Exit(True);
      End;
  End;


Function GlobAt(Const P, S: String; pi, si: Integer): Boolean;
  Begin
  While pi <= Length(P) Do
    Begin
    If P[pi] = '*' Then
      Begin
      While (pi <= Length(P)) And (P[pi] = '*') Do
        Inc(pi);
      If pi > Length(P) Then
        Exit(True);
      While si <= Length(S) + 1 Do
        Begin
        If GlobAt(P, S, pi, si) Then
          Exit(True);
        Inc(si);
        End;
      Exit(False);
      End;
    If si > Length(S) Then
      Exit(False);
    If (P[pi] <> '?') And (P[pi] <> S[si]) Then
      Exit(False);
    Inc(pi);
    Inc(si);
    End;
  Result := si > Length(S);
  End;


Function BanGlob(Const Pattern, S: String): Boolean;
  Begin
  Result := GlobAt(UpperCase(Pattern), UpperCase(S), 1, 1);
  End;


Function BanFindName(Const L: TBanList; Const Name: String; Var Idx: LongInt): Boolean;
  Var
    i: Integer;

  Begin
  Result := False;
  For i := 0 To High(L) Do
    If BanActive(L[i]) And BanGlob(L[i].Pattern, Name) Then
      Begin
      Idx := i;
      Exit(True);
      End;
  End;


Function BanLine(Const E: TBanEntry): String;
  Begin
  If Pos(' ', E.Pattern) > 0 Then
    Result := '"' + E.Pattern + '"'
  Else
    Result := E.Pattern;
  If E.Until_ <> 0 Then
    Result := Result + '  until=' + BanUntilText(E.Until_);
  If E.Reason <> '' Then
    Result := Result + '  # ' + E.Reason;
  End;


Function SamePattern(Const A, B: String): Boolean;
  Begin
  Result := SameText(A, B);
  If (Not Result) And (NetFamily(Copy(A, 1, Pos('/', A + '/') - 1)) <> 0) And (NetFamily(Copy(B, 1, Pos('/', B + '/') - 1)) <> 0) Then
    Result := SameText(NetNormalise(Copy(A, 1, Pos('/', A + '/') - 1)) + Copy(A, Pos('/', A + '/'), 5), NetNormalise(Copy(B, 1, Pos('/', B + '/') - 1)) + Copy(B, Pos('/', B + '/'), 5));
  End;


Procedure Save(Const FileName: String; Lines: TStringList);
  Var
    Tmp: String;

  Begin
  Tmp := FileName + '.' + IntToStr(MKProcessID) + '.new';
  mfSaveList(Lines, Tmp);
  If Not mfRenameFile(Tmp, FileName) Then
    Begin
    mfDeleteFile(Tmp);
    Raise Exception.Create('cannot replace ' + FileName);
    End;
  End;


Function Rewrite_(Const FileName: String; Mode: Integer; Const Pattern: String; Var Count: Integer; Const NewLine: String): Boolean;
  {Mode 0: take out the lines of Pattern (and, with NewLine, put it at the end), 1: take out the lines that are over}
  Var
    Lines: TStringList;
    i: Integer;
    E: TBanEntry;
    Drop: Boolean;

  Begin
  Result := False;
  Count := 0;
  Lines := TStringList.Create;
  Try
    If mfFileExists(FileName) Then
      mfLoadList(Lines, FileName);
    i := 0;
    While i < Lines.Count Do
      Begin
      Drop := False;
      If ParseLine(Lines[i], E) Then
        Begin
        If Mode = 0 Then
          Drop := SamePattern(E.Pattern, Pattern)
        Else
          Drop := Not BanActive(E);
        End;
      If Drop Then
        Begin
        Lines.Delete(i);
        Inc(Count);
        End
      Else
        Inc(i);
      End;
    If NewLine <> '' Then
      Lines.Add(NewLine);
    If (Count > 0) Or (NewLine <> '') Then
      Save(FileName, Lines);
    Result := True;
  Finally
    Lines.Free;
  End;
  End;


Function BanAdd(Const FileName, Pattern: String; Until_: Int64; Const Reason: String; Var Err: String): Boolean;
  Var
    E: TBanEntry;
    N: Integer;

  Begin
  Result := False;
  Err := '';
  E.Pattern := Pattern;
  E.Until_ := Until_;
  E.Reason := Reason;
  Try
    Result := Rewrite_(FileName, 0, Pattern, N, BanLine(E));
  Except
    On X: Exception Do
      Err := X.Message;
  End;
  End;


Function BanRemove(Const FileName, Pattern: String): Integer;
  Var
    N: Integer;

  Begin
  Result := 0;
  Try
    If Rewrite_(FileName, 0, Pattern, N, '') Then
      Result := N;
  Except
    Result := 0;
  End;
  End;


Function BanPurge(Const FileName: String): Integer;
  Var
    N: Integer;

  Begin
  Result := 0;
  Try
    If Rewrite_(FileName, 1, '', N, '') Then
      Result := N;
  Except
    Result := 0;
  End;
  End;


Function BanFileOfConfig(Const CfgFile: String): String;
  Var
    Dir, Name: String;
    F: TStringList;
    D: TJSONData;

  Begin
  Dir := ExtractFilePath(mfExpand(CfgFile));
  Name := 'banip.lst';
  If mfFileExists(CfgFile) Then
    Begin
    F := TStringList.Create;
    Try
      Try
        mfLoadList(F, CfgFile);
        D := GetJSON(F.Text);
        Try
          If (D <> Nil) And (D.JSONType = jtObject) And (TJSONObject(D).Find('banlist') <> Nil) Then
            Name := TJSONObject(D).Get('banlist', Name);
        Finally
          D.Free;
        End;
      Except
        {a configuration that cannot be read: the default name}
      End;
    Finally
      F.Free;
    End;
    End;
  If (Name <> '') And (Name[1] = '/') Then
    Result := Name
  Else
    Result := Dir + Name;
  End;


End.
