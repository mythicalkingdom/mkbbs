{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiDupe;   {Dupe check of the messages that the JSON API posts: the same message (area, sender, recipient, subject, text) within 15 days is not posted again}

{$mode objfpc}{$H+}

{
     apidupe.dat in the BBS directory (mode 600): one line for each message that was posted, "<32 hex digits of the SHA-256 of the message> <area> <number> <UNIX seconds>".  The key is made of the area, the sender, the
     recipient, the subject, whether it is private and the text (blanks at the ends of the lines do not count, the case of the names does not).  A message that has the key of a line that is not older than
     DupeDays is a duplicate: the API says so and gives the number of the message that is there.  The file is locked from the check to the line that is added, so two requests with the same message at the same
     time are not both posted.  Lines older than DupeDays are taken out when a line is added.
}

Interface

Uses Classes;

Const
  DupeDays = 15;

Function DupeKey(Area: Integer; Const From_, To_, Subj: String; Priv: Boolean; Body: TStrings): String;

Function DupeLock(Const FileName: String): LongInt;
  {the file is made and locked (waits at most a few seconds); -1 when it could not be}

Function DupeFind(Fd: LongInt; Const Key: String; Area: Integer): LongInt;
  {the number of the message with this key in the area that was posted within DupeDays; 0 = none}

Procedure DupeAdd(Fd: LongInt; Const Key: String; Area: Integer; Number: LongInt);

Procedure DupeUnlock(Fd: LongInt);

Implementation

Uses MKFile, SysUtils, BaseUnix, Unix, MKPwd;


Function DupeKey(Area: Integer; Const From_, To_, Subj: String; Priv: Boolean; Body: TStrings): String;
  Var
    S: String;
    i: Integer;
    D: Sha256Digest;

  Begin
  S := IntToStr(Area) + #10 + UpperCase(Trim(From_)) + #10 + UpperCase(Trim(To_)) + #10 + Trim(Subj) + #10 + Chr(48 + Ord(Priv)) + #10;
  For i := 0 To Body.Count - 1 Do
    S := S + TrimRight(Body[i]) + #10;
  Sha256Buf(@S[1], Length(S), D);
  Result := '';
  For i := 0 To 15 Do
    Result := Result + LowerCase(IntToHex(D[i], 2));
  End;


Function DupeLock(Const FileName: String): LongInt;
  Var
    T: Integer;

  Begin
  Result := mfFpOpen(PChar(FileName), O_RDWR Or O_CREAT, &600);
  If Result < 0 Then
    Exit;
  T := 0;
  While fpFlock(Result, LOCK_EX Or LOCK_NB) <> 0 Do
    Begin
    Inc(T);
    If T > 50 Then
      Begin
      fpClose(Result);
      Result := -1;
      Exit;
      End;
    Sleep(100);
    End;
  End;


Function ReadAll(Fd: LongInt): String;
  Var
    Size: Int64;
    N: LongInt;

  Begin
  Result := '';
  Size := fpLSeek(Fd, 0, SEEK_END);
  If Size <= 0 Then
    Exit;
  fpLSeek(Fd, 0, SEEK_SET);
  SetLength(Result, Size);
  N := fpRead(Fd, Result[1], Size);
  If N < 0 Then
    N := 0;
  SetLength(Result, N);
  End;


Function DupeFind(Fd: LongInt; Const Key: String; Area: Integer): LongInt;
  Var
    L: TStringList;
    i, p, q: Integer;
    Line, A, N, T: String;
    Old: Int64;

  Begin
  Result := 0;
  Old := Int64(fpTime) - DupeDays * 86400;
  L := TStringList.Create;
  Try
    L.Text := ReadAll(Fd);
    For i := L.Count - 1 Downto 0 Do
      Begin
      Line := L[i];
      If Copy(Line, 1, Length(Key) + 1) <> Key + ' ' Then
        Continue;
      Line := Copy(Line, Length(Key) + 2, 100);
      p := Pos(' ', Line);
      q := Pos(' ', Copy(Line, p + 1, 100));
      If (p = 0) Or (q = 0) Then
        Continue;
      A := Copy(Line, 1, p - 1);
      N := Copy(Line, p + 1, q - 1);
      T := Copy(Line, p + q + 1, 20);
      If (StrToIntDef(A, -1) = Area) And (StrToInt64Def(T, 0) >= Old) Then
        Exit(StrToIntDef(N, 0));
      End;
  Finally
    L.Free;
  End;
  End;


Procedure DupeAdd(Fd: LongInt; Const Key: String; Area: Integer; Number: LongInt);
  Var
    L: TStringList;
    i, p: Integer;
    Raw, Line: String;
    Old: Int64;
    Keep: String;

  Begin
  Old := Int64(fpTime) - DupeDays * 86400;
  Raw := ReadAll(Fd);
  L := TStringList.Create;
  Try
    L.Text := Raw;
    Keep := '';
    For i := 0 To L.Count - 1 Do
      Begin
      p := LastDelimiter(' ', L[i]);
      If (p > 0) And (StrToInt64Def(Copy(L[i], p + 1, 20), 0) >= Old) Then
        Keep := Keep + L[i] + #10;
      End;
  Finally
    L.Free;
  End;
  Line := Key + ' ' + IntToStr(Area) + ' ' + IntToStr(Number) + ' ' + IntToStr(fpTime) + #10;
  Keep := Keep + Line;
  fpFTruncate(Fd, 0);
  fpLSeek(Fd, 0, SEEK_SET);
  fpWrite(Fd, Keep[1], Length(Keep));
  End;


Procedure DupeUnlock(Fd: LongInt);
  Begin
  If Fd >= 0 Then
    Begin
    fpFlock(Fd, LOCK_UN);
    fpClose(Fd);
    End;
  End;


End.
