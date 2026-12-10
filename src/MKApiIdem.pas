{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiIdem;   {Idempotency keys of the JSON API: a request that acts (a post, an upload, ...) with the header Idempotency-Key is done once; the same key and request again gets the first answer}

{$mode objfpc}{$H+}

{
     The records are files apiidem/<token id>/<key hash>.idm in the BBS directory (mode 600), made with mfO_EXCL as the claim of the request:

         line 1   started | done
         line 2   the fingerprint of the request: SHA-256 of  method, path, query and the SHA-256 of the body
         line 3   the time it was claimed (UNIX seconds)
         line 4   the status code of the answer          (done)
         line 5   its Content-Type                       (done)
         the rest the body of the answer                 (done)

     A key belongs to a token (two tokens may use the same key).  The same key with another request is 422.  The same request again: the stored answer (Idempotent-Replayed: true) when it is done, 409
     when the first one has not ended (it is still running, or it stopped without an answer: nobody knows whether it did its work, so it is not done again; the sysop deletes the record to allow it).  Answers
     with a status of 500 or more, and 429 (a limit), are not kept (the claim is taken away, the request may be tried again).  Records are kept 24 hours and taken away when the token next uses a key.
}

Interface

Type
  TIdemResult = (irNone, irProceed, irReplay, irMismatch, irPending);

  TIdem = Record
    Active: Boolean;
    FileName: String;
    End;

Const
  IdemHours = 24;

Function IdemKeyValid(Const K: String): Boolean;

Function IdemBegin(Const BbsDir, TokenId, Key, Method, Path, Query, BodyFile: String; Var St: TIdem; Var Code: Integer; Var Body, ContentType: String): TIdemResult;
  {claims the key.  irProceed: do the work and call IdemEnd.  irReplay: Code, Body and ContentType are the first answer.  irMismatch, irPending: refuse (422, 409)}

Procedure IdemEnd(Var St: TIdem; Code: Integer; Const Body, ContentType: String);
  {the answer that was given: kept (below 500) or the claim is taken away}

Implementation

Uses MKFile, SysUtils, Classes, MKFdIO, MKPlat, MKPwd, MKSha256, MKApiTok;


Function IdemKeyValid(Const K: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := (K <> '') And (Length(K) <= 64);
  For i := 1 To Length(K) Do
    If Not (K[i] In ['A'..'Z', 'a'..'z', '0'..'9', '.', '_', ':', '-']) Then
      Result := False;
  End;


Function Hex(Const D: Sha256Digest): String;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 0 To 31 Do
    Result := Result + LowerCase(IntToHex(D[i], 2));
  End;


Function BodyHash(Const FN: String): String;
  Var
    C: Sha256Ctx;
    D: Sha256Digest;
    F: TFileStream;
    Buf: Array[0..32767] Of Byte;
    N: LongInt;

  Begin
  Sha256Init(C);
  If (FN <> '') And mfFileExists(FN) Then
    Begin
    F := mfOpenStream(FN, fmOpenRead Or fmShareDenyNone);
    Try
      Repeat
        N := F.Read(Buf, SizeOf(Buf));
        If N > 0 Then
          Sha256Update(C, @Buf[0], N);
      Until N <= 0;
    Finally
      F.Free;
    End;
    End;
  Sha256Final(C, D);
  Result := Hex(D);
  End;


Function Fingerprint(Const Method, Path, Query, BodyFile: String): String;
  Var
    S: String;
    D: Sha256Digest;

  Begin
  S := Method + ' ' + Path + '?' + Query + #10 + BodyHash(BodyFile);
  Sha256Buf(@S[1], Length(S), D);
  Result := Hex(D);
  End;


Function KeyFile(Const BbsDir, TokenId, Key: String): String;
  Var
    D: Sha256Digest;
    S: String;

  Begin
  S := Key;
  Sha256Buf(@S[1], Length(S), D);
  Result := BbsDir + 'apiidem/' + TokenId + '/' + Copy(Hex(D), 1, 32) + '.idm';
  End;


Procedure Purge(Const Dir: String);
  {the records of a token that are older than IdemHours}
  Var
    SR: TSearchRec;
    Old: LongInt;

  Begin
  Old := MKUnixTime - IdemHours * 3600;
  If mfFindFirst(Dir + '*.idm', faAnyFile, SR) = 0 Then
    Begin
    Repeat
      If SR.Time < Old Then
        mfDeleteFile(Dir + SR.Name);
    Until mfFindNext(SR) <> 0;
    mfFindClose(SR);
    End;
  End;


Function WriteRecord(Const FN: String; Const Lines: Array Of String; Const Body: String): Boolean;
  Var
    Tmp, S: String;
    F: TFileStream;
    i: Integer;

  Begin
  Result := False;
  Tmp := FN + '.' + IntToStr(MKProcessID) + '.new';
  Try
    F := mfOpenStream(Tmp, fmCreate);
    Try
      For i := 0 To High(Lines) Do
        Begin
        S := Lines[i] + #10;
        F.WriteBuffer(S[1], Length(S));
        End;
      If Body <> '' Then
        F.WriteBuffer(Body[1], Length(Body));
    Finally
      F.Free;
    End;
    mfFpChmod(Tmp, &600);
    Result := mfRenameFile(Tmp, FN);
    If Not Result Then
      mfDeleteFile(Tmp);
  Except
    mfDeleteFile(Tmp);
  End;
  End;


Function IdemBegin(Const BbsDir, TokenId, Key, Method, Path, Query, BodyFile: String; Var St: TIdem; Var Code: Integer; Var Body, ContentType: String): TIdemResult;
  Var
    FN, Dir, Print, Raw, Line: String;
    Fd: LongInt;
    L: TStringList;
    p, k: Integer;
    F: TFileStream;
    First: Boolean;

  Begin
  St.Active := False;
  St.FileName := '';
  Dir := BbsDir + 'apiidem/' + TokenId + '/';
  mfForceDirs(Dir);
  mfFpChmod(BbsDir + 'apiidem', &700);
  Purge(Dir);
  FN := KeyFile(BbsDir, TokenId, Key);
  Print := Fingerprint(Method, Path, Query, BodyFile);
  Fd := mfFpOpen(PChar(FN), mfO_WRONLY Or mfO_CREAT Or mfO_EXCL, &600);
  If Fd >= 0 Then
    Begin                                                      {the claim: this request is the first with the key}
    Raw := 'started'#10 + Print + #10 + IntToStr(MKUnixTime) + #10;
    fdWrite(Fd, @Raw[1], Length(Raw));
    fdClose(Fd);
    St.Active := True;
    St.FileName := FN;
    Exit(irProceed);
    End;
  L := TStringList.Create;
  Try
    Raw := '';
    Try
      F := mfOpenStream(FN, fmOpenRead Or fmShareDenyNone);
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
    {the lines: status, fingerprint, time, code, content type, then the body}
    k := 0;
    First := True;
    Body := '';
    While (Raw <> '') And (k < 5) Do
      Begin
      p := Pos(#10, Raw);
      If p = 0 Then
        Break;
      Line := Copy(Raw, 1, p - 1);
      Delete(Raw, 1, p);
      L.Add(Line);
      Inc(k);
      End;
    If L.Count < 3 Then
      Exit(irPending);                                         {a record that is not complete: the first request is still writing it}
    If L[1] <> Print Then
      Exit(irMismatch);
    If (L[0] = 'done') And (L.Count >= 5) Then
      Begin
      Code := StrToIntDef(L[3], 200);
      ContentType := L[4];
      Body := Raw;
      Exit(irReplay);
      End;
    Result := irPending;
  Finally
    L.Free;
  End;
  End;


Procedure IdemEnd(Var St: TIdem; Code: Integer; Const Body, ContentType: String);
  Var
    Raw, Print, T: String;
    F: TFileStream;
    L: TStringList;
    i: Integer;

  Begin
  If Not St.Active Then
    Exit;
  St.Active := False;
  If (Code >= 500) Or (Code = 429) Then                  {a refusal for a limit is not the answer to keep: the same key may try again later}
    Begin
    mfDeleteFile(St.FileName);
    Exit;
    End;
  Print := '';
  T := IntToStr(MKUnixTime);
  L := TStringList.Create;
  Try
    Try
      mfLoadList(L, St.FileName);
      If L.Count >= 3 Then
        Begin
        Print := L[1];
        T := L[2];
        End;
    Except
      Print := '';
    End;
  Finally
    L.Free;
  End;
  If Print = '' Then
    Begin
    mfDeleteFile(St.FileName);
    Exit;
    End;
  If Not WriteRecord(St.FileName, ['done', Print, T, IntToStr(Code), ContentType], Body) Then
    mfDeleteFile(St.FileName);
  End;


End.
