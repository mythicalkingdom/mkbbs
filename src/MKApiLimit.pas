{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiLimit;   {What a token has used: the counters behind the limits of mkapitoken (API.md "Limits")}

{$mode objfpc}{$H+}

{
     apilimits/<token id>.cnt in the BBS directory (mode 600), two lines of name=value pairs:

         hour=2026113015 requests=12 actions=1
         day=20261130 posts=3 upload_files=1 upload_bytes=52341 download_bytes=0

     The numbers of the hour count from the start of the clock hour and the numbers of the day from midnight (local time); the first request in a new hour or day starts them at 0.  The file is locked while a
     request reads and writes it, so concurrent requests do not lose counts.
}

Interface

Type
  TUsage = Record
    HourKey, DayKey: String;
    Requests, Actions, Posts, UpFiles, UpBytes, DlBytes: Int64;
    End;

Function UsageOpen(Const BbsDir, TokenId: String; Var Fd: LongInt; Var U: TUsage): Boolean;
  {the counters of the token, locked (waits a moment); False: they cannot be had (the request goes on without limits: a full disk must not shut the API)}

Procedure UsageSave(Fd: LongInt; Const U: TUsage);
Procedure UsageClose(Fd: LongInt);

Function UsageRead(Const BbsDir, TokenId: String; Var U: TUsage): Boolean;
  {for mkapitoken usage: no lock, no change}

Function UsageValue(Const U: TUsage; Const LimitName: String): Int64;
Procedure UsageAdd(Var U: TUsage; Const LimitName: String; Delta: Int64);
Function SecondsToReset(Const LimitName: String): LongInt;
  {for Retry-After: seconds to the end of the clock hour (names that end in _hour) or of the day}

Implementation

Uses MKFile, SysUtils, Classes, BaseUnix, Unix;


Function HourNow: String;
  Begin
  Result := FormatDateTime('yyyymmddhh', Now);
  End;


Function DayNow: String;
  Begin
  Result := FormatDateTime('yyyymmdd', Now);
  End;


Procedure Parse(Const Raw: String; Var U: TUsage);
  Var
    L: TStringList;
    i, p: Integer;
    W: TStringList;

  Begin
  FillChar(U, SizeOf(U), 0);
  U.HourKey := '';
  U.DayKey := '';
  L := TStringList.Create;
  W := TStringList.Create;
  Try
    L.Text := Raw;
    For i := 0 To L.Count - 1 Do
      Begin
      W.Clear;
      W.Delimiter := ' ';
      W.StrictDelimiter := True;
      W.DelimitedText := Trim(L[i]);
      For p := 0 To W.Count - 1 Do
        Begin
        If W.Names[p] = 'hour' Then U.HourKey := W.ValueFromIndex[p]
        Else If W.Names[p] = 'requests' Then U.Requests := StrToInt64Def(W.ValueFromIndex[p], 0)
        Else If W.Names[p] = 'actions' Then U.Actions := StrToInt64Def(W.ValueFromIndex[p], 0)
        Else If W.Names[p] = 'day' Then U.DayKey := W.ValueFromIndex[p]
        Else If W.Names[p] = 'posts' Then U.Posts := StrToInt64Def(W.ValueFromIndex[p], 0)
        Else If W.Names[p] = 'upload_files' Then U.UpFiles := StrToInt64Def(W.ValueFromIndex[p], 0)
        Else If W.Names[p] = 'upload_bytes' Then U.UpBytes := StrToInt64Def(W.ValueFromIndex[p], 0)
        Else If W.Names[p] = 'download_bytes' Then U.DlBytes := StrToInt64Def(W.ValueFromIndex[p], 0);
        End;
      End;
  Finally
    L.Free;
    W.Free;
  End;
  If U.HourKey <> HourNow Then
    Begin
    U.HourKey := HourNow;
    U.Requests := 0;
    U.Actions := 0;
    End;
  If U.DayKey <> DayNow Then
    Begin
    U.DayKey := DayNow;
    U.Posts := 0;
    U.UpFiles := 0;
    U.UpBytes := 0;
    U.DlBytes := 0;
    End;
  End;


Function FileOf(Const BbsDir, TokenId: String): String;
  Begin
  Result := BbsDir + 'apilimits/' + TokenId + '.cnt';
  End;


Function UsageOpen(Const BbsDir, TokenId: String; Var Fd: LongInt; Var U: TUsage): Boolean;
  Var
    T, N: Integer;
    Raw: String;
    Size: Int64;

  Begin
  Result := False;
  mfForceDirs(BbsDir + 'apilimits');
  mfFpChmod(BbsDir + 'apilimits', &700);
  Fd := mfFpOpen(PChar(FileOf(BbsDir, TokenId)), O_RDWR Or O_CREAT, &600);
  If Fd < 0 Then
    Exit;
  T := 0;
  While fpFlock(Fd, LOCK_EX Or LOCK_NB) <> 0 Do
    Begin
    Inc(T);
    If T > 50 Then
      Begin
      fpClose(Fd);
      Fd := -1;
      Exit;
      End;
    Sleep(50);
    End;
  Size := fpLSeek(Fd, 0, SEEK_END);
  Raw := '';
  If Size > 0 Then
    Begin
    fpLSeek(Fd, 0, SEEK_SET);
    SetLength(Raw, Size);
    N := fpRead(Fd, Raw[1], Size);
    If N < 0 Then
      N := 0;
    SetLength(Raw, N);
    End;
  Parse(Raw, U);
  Result := True;
  End;


Procedure UsageSave(Fd: LongInt; Const U: TUsage);
  Var
    S: String;

  Begin
  S := 'hour=' + U.HourKey + ' requests=' + IntToStr(U.Requests) + ' actions=' + IntToStr(U.Actions) + #10 +
       'day=' + U.DayKey + ' posts=' + IntToStr(U.Posts) + ' upload_files=' + IntToStr(U.UpFiles) + ' upload_bytes=' + IntToStr(U.UpBytes) + ' download_bytes=' + IntToStr(U.DlBytes) + #10;
  fpFTruncate(Fd, 0);
  fpLSeek(Fd, 0, SEEK_SET);
  fpWrite(Fd, S[1], Length(S));
  End;


Procedure UsageClose(Fd: LongInt);
  Begin
  If Fd >= 0 Then
    Begin
    fpFlock(Fd, LOCK_UN);
    fpClose(Fd);
    End;
  End;


Function UsageRead(Const BbsDir, TokenId: String; Var U: TUsage): Boolean;
  Var
    F: TFileStream;
    Raw: String;

  Begin
  Raw := '';
  Result := mfFileExists(FileOf(BbsDir, TokenId));
  If Result Then
    Try
      F := mfOpenStream(FileOf(BbsDir, TokenId), fmOpenRead Or fmShareDenyNone);
      Try
        SetLength(Raw, F.Size);
        If F.Size > 0 Then
          F.ReadBuffer(Raw[1], F.Size);
      Finally
        F.Free;
      End;
    Except
      Raw := '';
    End;
  Parse(Raw, U);
  End;


Function UsageValue(Const U: TUsage; Const LimitName: String): Int64;
  Begin
  Result := 0;
  If LimitName = 'requests_hour' Then Result := U.Requests
  Else If LimitName = 'actions_hour' Then Result := U.Actions
  Else If LimitName = 'posts_day' Then Result := U.Posts
  Else If LimitName = 'upload_files_day' Then Result := U.UpFiles
  Else If LimitName = 'upload_bytes_day' Then Result := U.UpBytes
  Else If LimitName = 'download_bytes_day' Then Result := U.DlBytes;
  End;


Procedure UsageAdd(Var U: TUsage; Const LimitName: String; Delta: Int64);
  Begin
  If LimitName = 'requests_hour' Then Inc(U.Requests, Delta)
  Else If LimitName = 'actions_hour' Then Inc(U.Actions, Delta)
  Else If LimitName = 'posts_day' Then Inc(U.Posts, Delta)
  Else If LimitName = 'upload_files_day' Then Inc(U.UpFiles, Delta)
  Else If LimitName = 'upload_bytes_day' Then Inc(U.UpBytes, Delta)
  Else If LimitName = 'download_bytes_day' Then Inc(U.DlBytes, Delta);
  End;


Function SecondsToReset(Const LimitName: String): LongInt;
  Var
    T, E: TDateTime;
    Y, M, D, H, N, S, Ms: Word;

  Begin
  T := Now;
  DecodeDate(T, Y, M, D);
  DecodeTime(T, H, N, S, Ms);
  If Copy(LimitName, Length(LimitName) - 3, 4) = 'hour' Then
    E := EncodeDate(Y, M, D) + EncodeTime(H, 0, 0, 0) + 1 / 24
  Else
    E := EncodeDate(Y, M, D) + 1;
  Result := Round((E - T) * 86400);
  If Result < 1 Then
    Result := 1;
  End;


End.
