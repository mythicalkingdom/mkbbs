{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiTok;   {The token file of the JSON API: apitokens.json in the BBS directory}

{$mode objfpc}{$H+}

// { "tokens": [ { "id": "dash", "hash": "sha256:<hex>", "scopes": ["status", "nodes"], "created": "2026-11-24T10:00:00-05:00",
// "expires": "2027-11-24", "from": ["127.0.0.1", "10.0.0.0/8"], "note": "the dashboard", "user": "" } ] }
//
// A token is mkapi_ and 43 random base64url characters (256 bits); only its SHA-256 is kept.  The file is mode 600 and is written whole (a new file replaces the old one).  Who uses a token last is
// kept in apitokens.use (id, time, address), a separate file, so the token file is not rewritten for every request.  The scopes: metrics status nodes events mailer stats calls areas files messages messages:private users, qwk and qwk:reply (QWK packets: they need a token that names a QWK node's user), users:private
// (reserved), * (all) and, for tokens that name a user, self:... (reserved: version 1 gives such a token no endpoint).
//

Interface

Uses SysUtils, Classes;

Type
  TApiToken = Record
    Id, Hash, Created, Expires, Note, User, Profile, Dupes: String;       {Dupes: '' (the profile decides), 'on' or 'off'}
    Scopes, From_: TStringList;
    Limits: TStringList;                {name=number of the limits this token has of its own (the rest: the defaults of its profile)}
    End;

  TApiTokens = Array Of TApiToken;

Const
  TokenPrefix = 'mkapi_';

Var
  QwkJson: String;                    {the "qwk" object of the token file (limits), kept when the file is written again}

Function TokenFileName(Dir: String): String;
Function LoadTokens(FN: String; Var T: TApiTokens; Var Err: String): Boolean;
Function SaveTokens(FN: String; Const T: TApiTokens; Var Err: String): Boolean;
Procedure FreeTokens(Var T: TApiTokens);
Function NewTokenText: String;
Function TokensLock(Const FN: String): LongInt;       {the token file is changed by one program at a time (mkapitoken, a caller at his menu): waits a few seconds; -1 when it cannot}
Procedure TokensUnlock(Fd: LongInt);
Function HashToken(Const Tok: String): String;
Const
  LimitNames: Array[0..5] Of String = ('requests_hour', 'actions_hour', 'posts_day', 'upload_files_day', 'upload_bytes_day', 'download_bytes_day');

Function LimitKnown(Const Name: String): Boolean;
Function LimitDefault(Const Profile, Name: String): Int64;      {0 = no limit}
Function LimitOf(Const Tk: TApiToken; Const Name: String): Int64;   {what the token has of its own, else the default of its profile; 0 = no limit}
Function DupesOn(Const Tk: TApiToken): Boolean;     {the messages of the token are checked against the ones posted before (utility profile: off unless the token says on)}
Function ProfileKnown(Const Name: String): Boolean;
Function ProfileList: String;                                {the names, separated by blanks}
Function ProfileText(Const Name: String): String;            {what the profile is for}
Function ProfileDefaults(Const Name: String): String;        {the scopes it starts with, separated by commas}
Function ProfileAllows(Const Name, Scope: String): Boolean;  {a token of this profile may have this scope ('' = no profile: anything)}
Function ProfileNeedsUser(Const Name: String): Boolean;
Function ProfileNeedsFrom(Const Name: String): Boolean;      {the addresses it comes from have to be named (or --anywhere)}
Function ScopeKnown(Const S: String): Boolean;
Function ValidId(Const S: String): Boolean;
Procedure QwkLimits(Var MaxPacket, MaxReply, KeepDays: Int64);      {from the "qwk" object: max_packet 10 MB, max_reply 5 MB, keep_days 7}
Function AddrAllowed(Const Addr: String; L: TStringList): Boolean;
Function FindByToken(Const T: TApiTokens; Const Tok: String): Integer;       {-1: none (the comparison takes the same time for every entry)}
Function TokenExpired(Const Tk: TApiToken; Today: TDateTime): Boolean;
Function HasScope(Const Tk: TApiToken; Const Scope: String): Boolean;
Function ScopeAllows(Const Tk: TApiToken; Const Scope, Value: String): Boolean;
Function ScopeRestriction(Const Tk: TApiToken; Const Scope: String): String;
Procedure NoteUse(Const UseFile, Id, Addr: String);
Function LastUse(Const UseFile, Id: String; Var When_, Addr: String): Boolean;

Implementation

Uses MKFile, BaseUnix, Unix, DateUtils, fpjson, jsonparser, MKPwd, MKApiScope;

Const
  B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  Known: Array[0..27] Of String = ('self:mail', 'self:delete', 'users:edit', 'mailer:control', 'announce', 'files:download', 'files:upload', 'messages:sender', 'messages:post', 'events:run', 'mailer:poll', 'nodes:kick', 'metrics', 'status', 'nodes', 'events', 'mailer', 'stats', 'calls', 'areas', 'files', 'messages', 'messages:private', 'users', 'users:private', 'qwk', 'qwk:reply', '*');


Function TokenFileName(Dir: String): String;
  Begin
  If (Dir <> '') And (Dir[Length(Dir)] <> '/') Then
    Dir := Dir + '/';
  Result := Dir + 'apitokens.json';
  End;


Const
  ProfileNames: Array[0..3] Of String = ('user', 'qwk', 'node', 'utility');
  ProfileTexts: Array[0..3] Of String = (
    'a person who reads and posts messages and files as himself (names a BBS user)',
    'a QWK node: its packets and its reply packets (names the user of the QWK node)',
    'another network node that reads and writes messages and files (names the user it acts as)',
    'a trusted program of the sysop: any scope that is named, read only * included');
  ProfileDef: Array[0..3] Of String = (
    'areas,messages,messages:private,messages:post,files,files:download,files:upload,self:mail',
    'qwk,qwk:reply',
    'areas,messages,messages:post,messages:sender,files,files:download,files:upload',
    '');
  ProfileAllow: Array[0..3] Of String = (
    ',areas,messages,messages:private,messages:post,files,files:download,files:upload,users,self:mail,self:delete,',
    ',qwk,qwk:reply,',
    ',areas,messages,messages:private,messages:post,messages:sender,files,files:download,files:upload,',
    '');


Function ProfileIndex(Const Name: String): Integer;
  Var
    i: Integer;

  Begin
  Result := -1;
  For i := 0 To High(ProfileNames) Do
    If ProfileNames[i] = Name Then
      Result := i;
  End;


Function LimitKnown(Const Name: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := False;
  For i := 0 To High(LimitNames) Do
    If LimitNames[i] = Name Then
      Result := True;
  End;


Function LimitDefault(Const Profile, Name: String): Int64;
  {the defaults of the profiles (a token without a profile, and a utility, has none)}
  Begin
  Result := 0;
  If Profile = 'user' Then
    Begin
    If Name = 'requests_hour' Then Result := 600
    Else If Name = 'actions_hour' Then Result := 60
    Else If Name = 'posts_day' Then Result := 50
    Else If Name = 'upload_files_day' Then Result := 20
    Else If Name = 'upload_bytes_day' Then Result := 104857600
    Else If Name = 'download_bytes_day' Then Result := 524288000;
    End
  Else If Profile = 'node' Then
    Begin
    If Name = 'requests_hour' Then Result := 3000
    Else If Name = 'actions_hour' Then Result := 600
    Else If Name = 'posts_day' Then Result := 5000
    Else If Name = 'upload_files_day' Then Result := 200
    Else If Name = 'upload_bytes_day' Then Result := 1073741824
    Else If Name = 'download_bytes_day' Then Result := 2147483648;
    End
  Else If Profile = 'qwk' Then
    Begin
    If Name = 'requests_hour' Then Result := 600;
    End;
  End;


Function LimitOf(Const Tk: TApiToken; Const Name: String): Int64;
  Begin
  If (Tk.Limits <> Nil) And (Tk.Limits.IndexOfName(Name) >= 0) Then
    Result := StrToInt64Def(Tk.Limits.Values[Name], 0)
  Else
    Result := LimitDefault(Tk.Profile, Name);
  End;


Function DupesOn(Const Tk: TApiToken): Boolean;
  Begin
  If Tk.Dupes = 'on' Then
    Exit(True);
  If Tk.Dupes = 'off' Then
    Exit(False);
  Result := Tk.Profile <> 'utility';
  End;


Function ProfileKnown(Const Name: String): Boolean;
  Begin
  Result := ProfileIndex(Name) >= 0;
  End;


Function ProfileList: String;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 0 To High(ProfileNames) Do
    Result := Result + ProfileNames[i] + ' ';
  Result := Trim(Result);
  End;


Function ProfileText(Const Name: String): String;
  Var
    i: Integer;

  Begin
  i := ProfileIndex(Name);
  If i < 0 Then
    Result := ''
  Else
    Result := ProfileTexts[i];
  End;


Function ProfileDefaults(Const Name: String): String;
  Var
    i: Integer;

  Begin
  i := ProfileIndex(Name);
  If i < 0 Then
    Result := ''
  Else
    Result := ProfileDef[i];
  End;


Function ProfileAllows(Const Name, Scope: String): Boolean;
  Var
    i: Integer;

  Begin
  i := ProfileIndex(Name);
  If i < 0 Then
    Exit(True);                                     {no profile (a token made before profiles): anything}
  If ProfileNames[i] = 'utility' Then
    Exit(True);
  Result := Pos(',' + Scope + ',', ProfileAllow[i]) > 0;
  End;


Function ProfileNeedsUser(Const Name: String): Boolean;
  Begin
  Result := (Name = 'user') Or (Name = 'qwk') Or (Name = 'node');
  End;


Function ProfileNeedsFrom(Const Name: String): Boolean;
  Begin
  Result := (Name = 'qwk') Or (Name = 'node') Or (Name = 'utility');
  End;


Const
  ParamScopes = ',events:run,nodes:kick,messages:post,messages,messages:private,files,files:upload,files:download,mailer:poll,mailer:control,users:edit,announce,';
  ActionScopes = ',self:delete,events:run,mailer:poll,mailer:control,nodes:kick,messages:post,messages:sender,files:upload,files:download,qwk:reply,users:edit,announce,';


Function ScopeKnown(Const S: String): Boolean;
  Var
    i: Integer;
    B: String;

  Begin
  B := ScopeBase(S);
  Result := False;
  For i := 0 To High(Known) Do
    If Known[i] = B Then
      Result := True;
  If Result And (Pos('=', S) > 0) Then                 {a parameter: only for the scopes that have values (areas, events, nodes, links, fields)}
    Result := (Pos(',' + B + ',', ParamScopes) > 0) And ParamValid(ScopeParam(S));
  End;


Function ValidId(Const S: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := (Length(S) >= 1) And (Length(S) <= 32);
  For i := 1 To Length(S) Do
    If Not (S[i] In ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '.']) Then
      Result := False;
  End;


Function TokensLock(Const FN: String): LongInt;
  Var
    T: Integer;

  Begin
  Result := mfFpOpen(PChar(FN + '.lock'), O_RDWR Or O_CREAT, &600);
  If Result < 0 Then
    Exit;
  T := 0;
  While fpFlock(Result, LOCK_EX Or LOCK_NB) <> 0 Do
    Begin
    Inc(T);
    If T > 100 Then
      Begin
      fpClose(Result);
      Result := -1;
      Exit;
      End;
    Sleep(50);
    End;
  End;


Procedure TokensUnlock(Fd: LongInt);
  Begin
  If Fd >= 0 Then
    Begin
    fpFlock(Fd, LOCK_UN);
    fpClose(Fd);
    End;
  End;


Function HashToken(Const Tok: String): String;
  Var
    D: Sha256Digest;
    i: Integer;

  Begin
  If Tok = '' Then
    Sha256Buf(@D, 0, D)
  Else
    Sha256Buf(@Tok[1], Length(Tok), D);
  Result := 'sha256:';
  For i := 0 To 31 Do
    Result := Result + LowerCase(IntToHex(D[i], 2));
  End;


Function NewTokenText: String;
  Var
    Fs: TFileStream;
    B: Array[0..31] Of Byte;
    i, Acc, Bits: Integer;
    S: String;

  Begin
  Fs := mfOpenStream('/dev/urandom', fmOpenRead);
  Try
    Fs.ReadBuffer(B, SizeOf(B));
  Finally
    Fs.Free;
  End;
  S := '';
  Acc := 0;
  Bits := 0;
  For i := 0 To 31 Do
    Begin
    Acc := (Acc Shl 8) Or B[i];
    Inc(Bits, 8);
    While Bits >= 6 Do
      Begin
      Dec(Bits, 6);
      S := S + B64[((Acc Shr Bits) And 63) + 1];
      End;
    Acc := Acc And ((1 Shl Bits) - 1);
    End;
  If Bits > 0 Then
    S := S + B64[((Acc Shl (6 - Bits)) And 63) + 1];
  Result := TokenPrefix + S;
  FillChar(B, SizeOf(B), 0);
  End;


Function IPv4(Const S: String; Var V: LongWord): Boolean;
  Var
    P: Array[0..3] Of Integer;
    i, n, k: Integer;
    Cur: String;

  Begin
  Result := False;
  n := 0;
  Cur := '';
  For i := 1 To Length(S) + 1 Do
    Begin
    If (i > Length(S)) Or (S[i] = '.') Then
      Begin
      If (n > 3) Or (Cur = '') Then
        Exit;
      k := StrToIntDef(Cur, -1);
      If (k < 0) Or (k > 255) Then
        Exit;
      P[n] := k;
      Inc(n);
      Cur := '';
      End
    Else If S[i] In ['0'..'9'] Then
      Cur := Cur + S[i]
    Else
      Exit;
    End;
  If n <> 4 Then
    Exit;
  V := (LongWord(P[0]) Shl 24) Or (LongWord(P[1]) Shl 16) Or (LongWord(P[2]) Shl 8) Or LongWord(P[3]);
  Result := True;
  End;


Function AddrAllowed(Const Addr: String; L: TStringList): Boolean;
  Var
    i, p, Bits: Integer;
    E: String;
    A, N, Mask: LongWord;

  Begin
  If (L = Nil) Or (L.Count = 0) Then
    Exit(True);
  Result := False;
  For i := 0 To L.Count - 1 Do
    Begin
    E := L[i];
    p := Pos('/', E);
    If p = 0 Then
      Begin
      If E = Addr Then
        Result := True;
      End
    Else If IPv4(Copy(E, 1, p - 1), N) And IPv4(Addr, A) Then
      Begin
      Bits := StrToIntDef(Copy(E, p + 1, 5), -1);
      If (Bits >= 0) And (Bits <= 32) Then
        Begin
        If Bits = 0 Then
          Mask := 0
        Else
          Mask := LongWord($FFFFFFFF) Shl (32 - Bits);
        If (A And Mask) = (N And Mask) Then
          Result := True;
        End;
      End;
    End;
  End;


Procedure QwkLimits(Var MaxPacket, MaxReply, KeepDays: Int64);
  Var
    D: TJSONData;

  Begin
  MaxPacket := 10485760;
  MaxReply := 5242880;
  KeepDays := 7;
  If QwkJson = '' Then
    Exit;
  Try
    D := GetJSON(QwkJson);
    Try
      If D.JSONType = jtObject Then
        Begin
        MaxPacket := TJSONObject(D).Get('max_packet', MaxPacket);
        MaxReply := TJSONObject(D).Get('max_reply', MaxReply);
        KeepDays := TJSONObject(D).Get('keep_days', KeepDays);
        End;
    Finally
      D.Free;
    End;
  Except
    MaxPacket := 10485760;
  End;
  If MaxPacket < 1024 Then MaxPacket := 1024;
  If MaxReply < 1024 Then MaxReply := 1024;
  If KeepDays < 1 Then KeepDays := 1;
  End;


Procedure FreeTokens(Var T: TApiTokens);
  Var
    i: Integer;

  Begin
  For i := 0 To High(T) Do
    Begin
    T[i].Scopes.Free;
    T[i].From_.Free;
    T[i].Limits.Free;
    End;
  SetLength(T, 0);
  End;


Function StrList(O: TJSONObject; Const Key: String): TStringList;
  Var
    A: TJSONData;
    i: Integer;

  Begin
  Result := TStringList.Create;
  A := O.Find(Key);
  If (A <> Nil) And (A.JSONType = jtArray) Then
    For i := 0 To A.Count - 1 Do
      Result.Add(A.Items[i].AsString);
  End;


Function LoadTokens(FN: String; Var T: TApiTokens; Var Err: String): Boolean;
  Var
    Q: TJSONData;
    Fs: TFileStream;
    D: TJSONData;
    Root, O: TJSONObject;
    A: TJSONData;
    i, j: Integer;
    Tk: TApiToken;

  Begin
  SetLength(T, 0);
  QwkJson := '';
  Err := '';
  Result := True;
  If Not mfFileExists(FN) Then
    Exit;
  Result := False;
  Try
    Fs := mfOpenStream(FN, fmOpenRead Or fmShareDenyNone);
    Try
      D := GetJSON(Fs);
    Finally
      Fs.Free;
    End;
  Except
    On E: Exception Do
      Begin
      Err := FN + ': ' + E.Message;
      Exit;
      End;
  End;
  Try
    If D.JSONType <> jtObject Then
      Begin
      Err := FN + ': not an object';
      Exit;
      End;
    Root := TJSONObject(D);
    Q := Root.Find('qwk');
    If (Q <> Nil) And (Q.JSONType = jtObject) Then
      QwkJson := Q.AsJSON;
    A := Root.Find('tokens');
    If (A = Nil) Or (A.JSONType <> jtArray) Then
      Begin
      Err := FN + ': no "tokens" list';
      Exit;
      End;
    For i := 0 To A.Count - 1 Do
      Begin
      If A.Items[i].JSONType <> jtObject Then
        Begin
        Err := FN + ': a token entry is not an object';
        Exit;
        End;
      O := TJSONObject(A.Items[i]);
      Tk.Id := O.Get('id', '');
      Tk.Hash := O.Get('hash', '');
      Tk.Created := O.Get('created', '');
      Tk.Expires := O.Get('expires', '');
      Tk.Note := O.Get('note', '');
      Tk.User := O.Get('user', '');
      Tk.Profile := O.Get('profile', '');
      Tk.Dupes := O.Get('dupes', '');
      Tk.Scopes := StrList(O, 'scopes');
      Tk.From_ := StrList(O, 'from');
      Tk.Limits := TStringList.Create;
      If (O.Find('limits') <> Nil) And (O.Find('limits').JSONType = jtObject) Then
        For j := 0 To TJSONObject(O.Find('limits')).Count - 1 Do
          Tk.Limits.Add(TJSONObject(O.Find('limits')).Names[j] + '=' + TJSONObject(O.Find('limits')).Items[j].AsString);
      SetLength(T, Length(T) + 1);
      T[High(T)] := Tk;
      End;
    Result := True;
  Finally
    D.Free;
  End;
  End;


Function SaveTokens(FN: String; Const T: TApiTokens; Var Err: String): Boolean;
  Var
    Root, O: TJSONObject;
    Arr, S: TJSONArray;
    i, j, Fd: Integer;
    Txt: String;

  Begin
  Result := False;
  Err := '';
  Root := TJSONObject.Create;
  Arr := TJSONArray.Create;
  Root.Add('tokens', Arr);
  If QwkJson <> '' Then
    Root.Add('qwk', GetJSON(QwkJson));
  For i := 0 To High(T) Do
    Begin
    O := TJSONObject.Create;
    O.Add('id', T[i].Id);
    O.Add('hash', T[i].Hash);
    S := TJSONArray.Create;
    For j := 0 To T[i].Scopes.Count - 1 Do
      S.Add(T[i].Scopes[j]);
    O.Add('scopes', S);
    O.Add('created', T[i].Created);
    O.Add('expires', T[i].Expires);
    S := TJSONArray.Create;
    For j := 0 To T[i].From_.Count - 1 Do
      S.Add(T[i].From_[j]);
    O.Add('from', S);
    O.Add('note', T[i].Note);
    O.Add('user', T[i].User);
    If T[i].Profile <> '' Then
      O.Add('profile', T[i].Profile);
    If T[i].Dupes <> '' Then
      O.Add('dupes', T[i].Dupes);
    If (T[i].Limits <> Nil) And (T[i].Limits.Count > 0) Then
      Begin
      O.Add('limits', TJSONObject.Create);
      For j := 0 To T[i].Limits.Count - 1 Do
        TJSONObject(O.Find('limits')).Add(T[i].Limits.Names[j], StrToInt64Def(T[i].Limits.ValueFromIndex[j], 0));
      End;
    Arr.Add(O);
    End;
  Txt := Root.FormatJSON([foSingleLineArray, foSkipWhiteSpaceOnlyLeading], 2) + LineEnding;
  Root.Free;
  Fd := mfFpOpen(PChar(FN + '.new'), O_WRONLY Or O_CREAT Or O_TRUNC, &600);
  If Fd < 0 Then
    Begin
    Err := 'cannot write ' + FN + '.new';
    Exit;
    End;
  If (Txt <> '') And (fpWrite(Fd, Txt[1], Length(Txt)) <> Length(Txt)) Then
    Begin
    fpClose(Fd);
    Err := 'cannot write ' + FN + '.new';
    Exit;
    End;
  fpClose(Fd);
  mfFpChmod(PChar(FN + '.new'), &600);
  If mfFpRename(PChar(FN + '.new'), PChar(FN)) <> 0 Then
    Begin
    Err := 'cannot replace ' + FN;
    Exit;
    End;
  Result := True;
  End;


Function SameText_(Const A, B: String): Boolean;
  {the same time for a different byte as for a different last byte}
  Var
    i, D: Integer;

  Begin
  D := Length(A) Xor Length(B);
  For i := 1 To Length(A) Do
    If i <= Length(B) Then
      D := D Or (Ord(A[i]) Xor Ord(B[i]));
  Result := D = 0;
  End;


Function FindByToken(Const T: TApiTokens; Const Tok: String): Integer;
  Var
    H: String;
    i: Integer;

  Begin
  Result := -1;
  If (Copy(Tok, 1, Length(TokenPrefix)) <> TokenPrefix) Or (Length(Tok) > 200) Then
    Exit;
  H := HashToken(Tok);
  For i := 0 To High(T) Do
    If SameText_(H, T[i].Hash) And (Result < 0) Then
      Result := i;
  End;


Function TokenExpired(Const Tk: TApiToken; Today: TDateTime): Boolean;
  Var
    D: TDateTime;
    FS: TFormatSettings;

  Begin
  Result := False;
  If Tk.Expires = '' Then
    Exit;
  FS := DefaultFormatSettings;
  FS.DateSeparator := '-';
  FS.ShortDateFormat := 'yyyy-mm-dd';
  If Not TryStrToDate(Copy(Tk.Expires, 1, 10), D, FS) Then
    Exit(True);                          {a date that cannot be read: not valid}
  Result := Trunc(Today) > Trunc(D);     {valid through the day named}
  End;


Function HasScope(Const Tk: TApiToken; Const Scope: String): Boolean;
  {the token has the scope, with a parameter or without (ScopeAllows says for which value).  The scopes that act (ActionScopes) are never part of *: they have to be named}
  Var
    i: Integer;

  Begin
  Result := False;
  If (Tk.Profile <> '') And (Not ProfileAllows(Tk.Profile, Scope)) Then
    Exit;                                           {what the profile does not allow does not work, whatever the token file says}
  For i := 0 To Tk.Scopes.Count - 1 Do
    If ScopeBase(Tk.Scopes[i]) = Scope Then
      Exit(True);
  If (Tk.Scopes.IndexOf('*') >= 0) And (Pos(',' + Scope + ',', ActionScopes) = 0) Then
    Result := True;
  End;


Function ScopeAllows(Const Tk: TApiToken; Const Scope, Value: String): Boolean;
  {the scope works for this value (an area, an event, a node, a link address, a field): without a parameter for every value}
  Var
    i: Integer;

  Begin
  Result := False;
  If Not HasScope(Tk, Scope) Then
    Exit;
  For i := 0 To Tk.Scopes.Count - 1 Do
    If ScopeBase(Tk.Scopes[i]) = Scope Then
      Begin
      If Pos('=', Tk.Scopes[i]) = 0 Then
        Exit(True);
      If ParamMatch(ScopeParam(Tk.Scopes[i]), Value) Then
        Exit(True);
      End;
  If (Tk.Scopes.IndexOf('*') >= 0) And (Pos(',' + Scope + ',', ActionScopes) = 0) Then
    Result := True;
  End;


Function ScopeRestriction(Const Tk: TApiToken; Const Scope: String): String;
  {'' when the scope is for every value (or the token has none of it); else the values, joined with +}
  Var
    i: Integer;

  Begin
  Result := '';
  If (Tk.Scopes.IndexOf('*') >= 0) And (Pos(',' + Scope + ',', ActionScopes) = 0) Then
    Exit;
  For i := 0 To Tk.Scopes.Count - 1 Do
    If ScopeBase(Tk.Scopes[i]) = Scope Then
      Begin
      If Pos('=', Tk.Scopes[i]) = 0 Then
        Exit('');
      If Result <> '' Then
        Result := Result + '+';
      Result := Result + ScopeParam(Tk.Scopes[i]);
      End;
  End;


Procedure NoteUse(Const UseFile, Id, Addr: String);
  {one line for each token: id TAB unix time TAB address; the file is rewritten under a lock}
  Var
    Fd, N, i: Integer;
    Buf: String;
    L: TStringList;
    Done: Boolean;

  Begin
  Fd := mfFpOpen(PChar(UseFile), O_RDWR Or O_CREAT, &600);
  If Fd < 0 Then
    Exit;
  If fpFlock(Fd, LOCK_EX) <> 0 Then
    Begin
    fpClose(Fd);
    Exit;
  End;
  SetLength(Buf, 65536);
  N := fpRead(Fd, Buf[1], Length(Buf));
  If N < 0 Then
    N := 0;
  SetLength(Buf, N);
  L := TStringList.Create;
  L.Text := Buf;
  Done := False;
  For i := 0 To L.Count - 1 Do
    If Copy(L[i], 1, Length(Id) + 1) = Id + #9 Then
      Begin
      L[i] := Id + #9 + IntToStr(DateTimeToUnix(LocalTimeToUniversal(Now))) + #9 + Addr;
      Done := True;
      End;
  If Not Done Then
    L.Add(Id + #9 + IntToStr(DateTimeToUnix(LocalTimeToUniversal(Now))) + #9 + Addr);
  Buf := L.Text;
  L.Free;
  fpLseek(Fd, 0, SEEK_SET);
  fpFtruncate(Fd, 0);
  If Buf <> '' Then
    fpWrite(Fd, Buf[1], Length(Buf));
  fpFlock(Fd, LOCK_UN);
  fpClose(Fd);
  End;


Function LastUse(Const UseFile, Id: String; Var When_, Addr: String): Boolean;
  Var
    L: TStringList;
    i, p, q: Integer;
    U: Int64;

  Begin
  Result := False;
  If Not mfFileExists(UseFile) Then
    Exit;
  L := TStringList.Create;
  Try
    mfLoadList(L, UseFile);
    For i := 0 To L.Count - 1 Do
      If Copy(L[i], 1, Length(Id) + 1) = Id + #9 Then
        Begin
        p := Length(Id) + 1;
        q := Pos(#9, Copy(L[i], p + 1, 100));
        U := StrToInt64Def(Copy(L[i], p + 1, q - 1), 0);
        When_ := FormatDateTime('yyyy-mm-dd hh:nn:ss', UniversalTimeToLocal(UnixToDateTime(U)));
        Addr := Copy(L[i], p + q + 1, 100);
        Result := True;
        End;
  Finally
    L.Free;
  End;
  End;

End.
