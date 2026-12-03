{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKApiTokenTool;

{$mode objfpc}{$H+}

{
     mkapitoken: the tokens of the JSON API (apitokens.json in the BBS directory, mode 600).

       mkapitoken [-c config dir] add ID -s scope,scope [-e yyyy-mm-dd] [-f address,net] [-u "User Name"] [-n note] [-q]
       mkapitoken [-c config dir] add ID --profile user|qwk|node|utility [-s more,scopes] [-x scopes,to,leave,out] [-f ...] [-u ...] [--anywhere] [--dupes on|off] [--limits name=number,...]
       mkapitoken limit ID name=number,...       mkapitoken usage [ID]
       mkapitoken profiles
       mkapitoken [-c config dir] list
       mkapitoken [-c config dir] limits
       mkapitoken [-c config dir] revoke ID
       mkapitoken [-c config dir] rotate ID [-q]

     add and rotate print the token ONCE (-q: only the token, for scripts); only its SHA-256 is kept, so it cannot be shown again.  A token is valid up to and including the day of -e
     (none: no end), only from the addresses of -f (none: from anywhere; a.b.c.d/n nets are understood).  -u names a BBS user (by name): such a token acts for that user (version 1: no endpoint
     takes it yet).  Scopes: metrics status nodes events mailer stats calls areas users users:private *   (self:... only with -u).  mkapi reads the file at every request: no restart.
     The exit code: 0 done, 1 not usable.
}

Uses MKFile, SysUtils, Classes, BaseUnix, Unix,
  MKGlobT, MKCfgAbs, MKRCfgMK, MKCfgNew, MKRCfgRA, MKCfgQB, MKCfgSB, MKApiTok, MKApiLimit, MKApiScope;

Var
  Tokens: TApiTokens;
  Cmd, Id, Scopes, Expires, From_, User, Note, FN, UseFn, Err, ConfDir, Profile, Without, Dupes, LimitSpec: String;
  Quiet, Anywhere: Boolean;


Procedure Die(S: String);
  Begin
  WriteLn(StdErr, 'mkapitoken: ', S);
  Halt(1);
  End;


Function Find(Const Id: String): Integer;
  Var
    i: Integer;

  Begin
  Result := -1;
  For i := 0 To High(Tokens) Do
    If Tokens[i].Id = Id Then
      Result := i;
  End;


Function Stamp: String;
  Var
    Off: Integer;

  Begin
  Off := -GetLocalTimeOffset;
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now) + Format('%s%.2d:%.2d', [Copy('-+', 1 + Ord(Off >= 0), 1), Abs(Off) Div 60, Abs(Off) Mod 60]);
  End;


Procedure Split(Const S: String; L: TStringList);
  Var
    i: Integer;
    Cur: String;

  Begin
  Cur := '';
  For i := 1 To Length(S) + 1 Do
    If (i > Length(S)) Or (S[i] = ',') Then
      Begin
      If Trim(Cur) <> '' Then
        L.Add(Trim(Cur));
      Cur := '';
      End
    Else
      Cur := Cur + S[i];
  End;


Procedure Save;
  Begin
  If Not SaveTokens(FN, Tokens, Err) Then
    Die(Err);
  End;


Procedure Show(Const Id, Tok: String);
  Begin
  If Quiet Then
    WriteLn(Tok)
  Else
    Begin
    WriteLn('token ', Id, ' (shown only now: it cannot be shown again):');
    WriteLn;
    WriteLn('  ', Tok);
    WriteLn;
    WriteLn('use it as   Authorization: Bearer <token>');
    End;
  End;


Function HasBase(L: TStrings; Const Base: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := False;
  For i := 0 To L.Count - 1 Do
    If ScopeBase(L[i]) = Base Then
      Result := True;
  End;


Procedure ParseLimits(Const Spec: String; L: TStringList);
  {name=number,name=number: the names of LimitNames; 0 = no limit}
  Var
    P: TStringList;
    i: Integer;
    N, V: String;
    K: Int64;

  Begin
  P := TStringList.Create;
  Try
    Split(Spec, P);
    For i := 0 To P.Count - 1 Do
      Begin
      N := Copy(P[i], 1, Pos('=', P[i] + '=') - 1);
      V := Copy(P[i], Pos('=', P[i] + '=') + 1, 30);
      If Not LimitKnown(N) Then
        Die('--limits: ' + N + ' is not a limit (' + 'requests_hour actions_hour posts_day upload_files_day upload_bytes_day download_bytes_day' + ')');
      K := StrToInt64Def(V, -1);
      If K < 0 Then
        Die('--limits: ' + N + ' needs a number (0 = no limit)');
      If L.IndexOfName(N) >= 0 Then
        L.Delete(L.IndexOfName(N));
      L.Add(N + '=' + IntToStr(K));
      End;
  Finally
    P.Free;
  End;
  End;


Function LimitLine(Const Tk: TApiToken): String;
  Var
    i: Integer;
    V: Int64;

  Begin
  Result := '';
  For i := 0 To High(LimitNames) Do
    Begin
    V := LimitOf(Tk, LimitNames[i]);
    If V > 0 Then
      Result := Result + LimitNames[i] + ' ' + IntToStr(V) + Copy(' (own)', 1, 6 * Ord((Tk.Limits <> Nil) And (Tk.Limits.IndexOfName(LimitNames[i]) >= 0))) + ', ';
    End;
  If Result <> '' Then
    Result := Copy(Result, 1, Length(Result) - 2);
  End;


Procedure DoAdd;
  Var
    Tk: TApiToken;
    S, S0: TStringList;
    i, k: Integer;
    D: TDateTime;
    FS: TFormatSettings;
    Tok: String;

  Begin
  If Not ValidId(Id) Then
    Die('the id must be 1 to 32 letters, digits, - _ .');
  If Find(Id) >= 0 Then
    Die('a token with the id ' + Id + ' is there already (rotate or revoke it)');
  Tk.Scopes := TStringList.Create;
  Tk.From_ := TStringList.Create;
  S0 := TStringList.Create;
  Tk.Limits := TStringList.Create;
  ParseLimits(LimitSpec, Tk.Limits);
  If Profile <> '' Then
    Begin
    If Not ProfileKnown(Profile) Then
      Die('unknown profile ' + Profile + ' (' + ProfileList + ')');
    If ProfileNeedsUser(Profile) And (User = '') Then
      Die('the profile ' + Profile + ' names a BBS user (-u "User Name"): ' + ProfileText(Profile));
    If ProfileNeedsFrom(Profile) And (From_ = '') And (Not Anywhere) Then
      Die('the profile ' + Profile + ' names the addresses it comes from (-f 10.0.0.5,192.168.0.0/24), or --anywhere says that it may come from anywhere');
    Split(ProfileDefaults(Profile), Tk.Scopes);                        {what the profile starts with, then what -s adds, less what -x takes away}
    Split(Without, S0);
    For i := Tk.Scopes.Count - 1 Downto 0 Do
      If S0.IndexOf(Tk.Scopes[i]) >= 0 Then
        Tk.Scopes.Delete(i);
    Split(Scopes, Tk.Scopes);
    For i := 0 To Tk.Scopes.Count - 1 Do
      If Not ProfileAllows(Profile, ScopeBase(Tk.Scopes[i])) Then
        Die('the scope ' + Tk.Scopes[i] + ' is not for the profile ' + Profile + ' (a ' + Profile + ' token: ' + ProfileText(Profile) + ')');
    End
  Else
    Split(Scopes, Tk.Scopes);
  If Tk.Scopes.Count = 0 Then
    Die('-s: name the scopes (metrics status nodes events mailer stats calls areas files messages users users:private qwk events:run mailer:poll mailer:control nodes:kick messages:post messages:sender files:upload files:download users:edit announce *)');
  For i := 0 To Tk.Scopes.Count - 1 Do
    Begin
    If Not ScopeKnown(Tk.Scopes[i]) Then
      Die('unknown scope, or a parameter that does not fit it: ' + Tk.Scopes[i] + ' (parameters: events:run=3+5, nodes:kick=1-4, messages:post=1+4+7-9, files:upload=2, mailer:poll=2:250/1, users:edit=level+flagon ...)');
    If (Copy(Tk.Scopes[i], 1, 5) = 'self:') And (User = '') Then
      Die('the scope ' + Tk.Scopes[i] + ' is for a token that names a user (-u)');
    If (ScopeBase(Tk.Scopes[i]) = 'messages:sender') And (Not HasBase(Tk.Scopes, 'messages:post')) Then
      Die('the scope messages:sender goes with messages:post (it sets the sender of the messages that token posts)');
    If (ScopeBase(Tk.Scopes[i]) = 'files:upload') And (User = '') Then
      Die('the scope files:upload is for a token that names the user who uploads (-u "User Name"): the file is credited to him and his access decides where');
    If (ScopeBase(Tk.Scopes[i]) = 'messages:post') And (User = '') Then
      Die('the scope messages:post is for a token that names the user who posts (-u "User Name")');
    If (Copy(Tk.Scopes[i], 1, 3) = 'qwk') And (User = '') Then
      Die('the scope ' + Tk.Scopes[i] + ' is for a token that names the user of a QWK node (-u "Name"); the user must have the QWK Node flag');
    End;
  If Expires <> '' Then
    Begin
    FS := DefaultFormatSettings;
    FS.DateSeparator := '-';
    FS.ShortDateFormat := 'yyyy-mm-dd';
    If (Length(Expires) <> 10) Or (Not TryStrToDate(Expires, D, FS)) Then
      Die('-e: a date as yyyy-mm-dd');
    End;
  S := TStringList.Create;
  Split(From_, S);
  For i := 0 To S.Count - 1 Do
    Begin
    For k := 1 To Length(S[i]) Do
      If Not (S[i][k] In ['0'..'9', '.', '/', ':', 'a'..'f', 'A'..'F']) Then
        Die('-f: ' + S[i] + ' is no address or net');
    Tk.From_.Add(S[i]);
    End;
  S.Free;
  Tok := NewTokenText;
  Tk.Id := Id;
  Tk.Hash := HashToken(Tok);
  Tk.Created := Stamp;
  Tk.Expires := Expires;
  Tk.Note := Note;
  Tk.User := User;
  Tk.Profile := Profile;
  Tk.Dupes := Dupes;
  SetLength(Tokens, Length(Tokens) + 1);
  Tokens[High(Tokens)] := Tk;
  Save;
  Show(Id, Tok);
  End;


Procedure DoList;
  Var
    i: Integer;
    W, A, E: String;

  Begin
  If Length(Tokens) = 0 Then
    Begin
    WriteLn('no tokens (', FN, ')');
    Exit;
    End;
  For i := 0 To High(Tokens) Do
    Begin
    E := Tokens[i].Expires;
    If E = '' Then
      E := 'no end'
    Else If TokenExpired(Tokens[i], Now) Then
      E := E + ' (EXPIRED)';
    Write(Tokens[i].Id, ': ', Copy('profile ' + Tokens[i].Profile + ', ', 1, 100 * Ord(Tokens[i].Profile <> '')), 'scopes ', StringReplace(Trim(Tokens[i].Scopes.Text), LineEnding, ',', [rfReplaceAll]));
    WriteLn(' expires ', E);
    If Tokens[i].From_.Count > 0 Then
      WriteLn('    from ', StringReplace(Trim(Tokens[i].From_.Text), LineEnding, ', ', [rfReplaceAll]));
    If LimitLine(Tokens[i]) <> '' Then
      WriteLn('    limits: ', LimitLine(Tokens[i]));
    If Tokens[i].User <> '' Then
      WriteLn('    acts for the user ', Tokens[i].User);
    If HasBase(Tokens[i].Scopes, 'messages:post') Then
      WriteLn('    posted messages are checked for duplicates: ', Copy('no', 1, 2 * Ord(Not DupesOn(Tokens[i]))), Copy('yes', 1, 3 * Ord(DupesOn(Tokens[i]))));
    If Tokens[i].Note <> '' Then
      WriteLn('    ', Tokens[i].Note);
    If LastUse(UseFn, Tokens[i].Id, W, A) Then
      WriteLn('    last used ', W, ' from ', A)
    Else
      WriteLn('    never used');
    End;
  End;


Procedure DoProfiles;
  Var
    L: TStringList;
    i: Integer;

  Begin
  L := TStringList.Create;
  L.Delimiter := ' ';
  L.DelimitedText := ProfileList;
  For i := 0 To L.Count - 1 Do
    Begin
    WriteLn(L[i], ': ', ProfileText(L[i]));
    If ProfileDefaults(L[i]) <> '' Then
      WriteLn('    starts with the scopes ', ProfileDefaults(L[i]))
    Else
      WriteLn('    no scopes of its own: -s names them (the actions too; * is every scope that reads)');
    If ProfileNeedsUser(L[i]) Then
      WriteLn('    needs -u "User Name"');
    If ProfileNeedsFrom(L[i]) Then
      WriteLn('    needs -f addresses (or --anywhere)');
    End;
  WriteLn;
  WriteLn('mkapitoken add ID --profile NAME [-s more,scopes] [-x scopes,to,leave,out] ...   A token without a profile has the scopes that -s names, whatever they are.');
  L.Free;
  End;


Procedure DoSetLimits;
  Var
    k: Integer;

  Begin
  k := Find(Id);
  If k < 0 Then
    Die('no token ' + Id);
  If LimitSpec = '' Then
    Die('limit ID name=number,name=number: the limits (0 = no limit; the rest stays as it was); names: requests_hour actions_hour posts_day upload_files_day upload_bytes_day download_bytes_day');
  If Tokens[k].Limits = Nil Then
    Tokens[k].Limits := TStringList.Create;
  ParseLimits(LimitSpec, Tokens[k].Limits);
  Save;
  WriteLn('token ', Id, ': limits ', Copy(LimitLine(Tokens[k]), 1, 300), Copy('none', 1, 4 * Ord(LimitLine(Tokens[k]) = '')));
  End;


Procedure DoUsage;
  Var
    i, j: Integer;
    U: TUsage;
    Lim: Int64;
    Shown: Boolean;

  Begin
  Shown := False;
  For i := 0 To High(Tokens) Do
    If (Id = '') Or (Tokens[i].Id = Id) Then
      Begin
      Shown := True;
      UsageRead(IncludeTrailingPathDelimiter(Config^.GetBbsPath), Tokens[i].Id, U);
      WriteLn(Tokens[i].Id, Copy(' (' + Tokens[i].Profile + ')', 1, 40 * Ord(Tokens[i].Profile <> '')), ':');
      For j := 0 To High(LimitNames) Do
        Begin
        Lim := LimitOf(Tokens[i], LimitNames[j]);
        WriteLn('    ', LimitNames[j], ': ', UsageValue(U, LimitNames[j]), ' of ', Copy('no limit', 1, 8 * Ord(Lim = 0)), Copy(IntToStr(Lim), 1, 20 * Ord(Lim > 0)));
        End;
      End;
  If Not Shown Then
    Die('no token ' + Id);
  End;


Procedure DoLimits;
  Var
    P, R, K: Int64;

  Begin
  QwkLimits(P, R, K);
  WriteLn('QWK packets: max_packet ', P, ' bytes, max_reply ', R, ' bytes, keep_days ', K, ' (the "qwk" object of ', FN, '; these are the defaults when it is not there)');
  End;


Procedure DoRevoke;
  Var
    i, k: Integer;

  Begin
  k := Find(Id);
  If k < 0 Then
    Die('no token ' + Id);
  Tokens[k].Scopes.Free;
  Tokens[k].From_.Free;
  Tokens[k].Limits.Free;
  For i := k To High(Tokens) - 1 Do
    Tokens[i] := Tokens[i + 1];
  SetLength(Tokens, Length(Tokens) - 1);
  Save;
  WriteLn('token ', Id, ' revoked');
  End;


Procedure DoRotate;
  Var
    k: Integer;
    Tok: String;

  Begin
  k := Find(Id);
  If k < 0 Then
    Die('no token ' + Id);
  Tok := NewTokenText;
  Tokens[k].Hash := HashToken(Tok);
  Tokens[k].Created := Stamp;
  Save;
  Show(Id, Tok);
  End;


Var
  i, k: Integer;
  A: String;
  BbsType: Word;
  Rest: TStringList;
  PArgv, EnvP: Array Of PChar;
  EnvS, ArgS: Array Of String;

Begin
Quiet := False;
Anywhere := False;
Rest := TStringList.Create;
i := 1;
While i <= ParamCount Do
  Begin
  A := ParamStr(i);
  If A = '-c' Then
    Begin
    Inc(i);
    ConfDir := mfExpand(ParamStr(i));
    End
  Else If A = '-s' Then
    Begin
    Inc(i);
    Scopes := ParamStr(i);
    End
  Else If A = '-e' Then
    Begin
    Inc(i);
    Expires := ParamStr(i);
    End
  Else If A = '-f' Then
    Begin
    Inc(i);
    From_ := ParamStr(i);
    End
  Else If A = '-u' Then
    Begin
    Inc(i);
    User := ParamStr(i);
    End
  Else If A = '-n' Then
    Begin
    Inc(i);
    Note := ParamStr(i);
    End
  Else If (A = '-p') Or (A = '--profile') Then
    Begin
    Inc(i);
    Profile := LowerCase(ParamStr(i));
    End
  Else If A = '-x' Then
    Begin
    Inc(i);
    Without := ParamStr(i);
    End
  Else If A = '--limits' Then
    Begin
    Inc(i);
    LimitSpec := ParamStr(i);
    End
  Else If A = '--anywhere' Then
    Anywhere := True
  Else If A = '--dupes' Then
    Begin
    Inc(i);
    Dupes := LowerCase(ParamStr(i));
    If (Dupes <> 'on') And (Dupes <> 'off') Then
      Die('--dupes is on or off');
    End
  Else If A = '-q' Then
    Quiet := True
  Else
    Rest.Add(A);
  Inc(i);
  End;
If Rest.Count = 0 Then
  Begin
  WriteLn('usage: mkapitoken [-c config dir] add ID -s scopes [-e yyyy-mm-dd] [-f addr,net] [-u "User"] [-n note] [-q] | list | revoke ID | rotate ID [-q]');
  Halt(1);
  End;
Cmd := LowerCase(Rest[0]);
If Rest.Count > 1 Then
  Id := Rest[1];
If (Cmd = 'limit') And (Rest.Count > 2) Then
  LimitSpec := Rest[2];
If ((Cmd = 'add') Or (Cmd = 'revoke') Or (Cmd = 'rotate') Or (Cmd = 'limit')) And (Id = '') Then
  Die(Cmd + ' needs the id of the token');
If (Cmd <> 'add') And (Cmd <> 'list') And (Cmd <> 'revoke') And (Cmd <> 'rotate') And (Cmd <> 'limits') And (Cmd <> 'profiles') And (Cmd <> 'limit') And (Cmd <> 'usage') Then
  Die('unknown command ' + Cmd + ' (add, list, revoke, rotate, limits, profiles, limit, usage)');
If Cmd = 'profiles' Then
  Begin
  DoProfiles;
  Halt(0);
  End;
If (ConfDir <> '') And (GetEnvironmentVariable('MK') <> ConfDir) Then
  Begin                                    {started again with MK set: the environment of this process is read once}
  SetLength(PArgv, ParamCount + 2);
  SetLength(ArgS, ParamCount + 2);
  ArgS[0] := ParamStr(0);
  PArgv[0] := PChar(ArgS[0]);
  k := 1;
  i := 1;
  While i <= ParamCount Do
    Begin
    If ParamStr(i) = '-c' Then
      Inc(i)
    Else
      Begin
      ArgS[k] := ParamStr(i);
      PArgv[k] := PChar(ArgS[k]);
      Inc(k);
      End;
    Inc(i);
    End;
  PArgv[k] := Nil;
  SetLength(EnvP, GetEnvironmentVariableCount + 2);
  SetLength(EnvS, GetEnvironmentVariableCount + 2);
  k := 0;
  For i := 1 To GetEnvironmentVariableCount Do
    If Copy(GetEnvironmentString(i), 1, 3) <> 'MK=' Then
      Begin
      EnvS[k] := GetEnvironmentString(i);
      Inc(k);
      End;
  EnvS[k] := 'MK=' + ConfDir;
  Inc(k);
  For i := 0 To k - 1 Do
    EnvP[i] := PChar(EnvS[i]);
  EnvP[k] := Nil;
  fpExecve(ParamStr(0), PPChar(@PArgv[0]), PPChar(@EnvP[0]));
  Die('cannot start again with MK set');
  End;
BbsType := DetectBbsType;
Config := Nil;
Case BbsType Of
  1: Config := NewMKConfig(True);
  2: Config := New(RARCfgObjPtr, Init);
  3: Config := New(QBCfgObjPtr, Init);
  4: Config := New(SBCfgObjPtr, Init);
  End;
If Config = Nil Then
  Die('No configuration: set MK (or RA, QUICK, SBBS) to the BBS config directory, or use -c');
Config^.Load;
If Config^.GetError <> 0 Then
  Die(IntToStr(Config^.GetError) + ': Error loading config files');
FN := TokenFileName(Config^.GetBbsPath);
UseFn := ChangeFileExt(FN, '.use');
TokensLock(FN);                           {one program at a time changes the file (a caller at his menu, command 176, does too); the lock goes when this program ends}
If Not LoadTokens(FN, Tokens, Err) Then
  Die(Err);
If Cmd = 'add' Then DoAdd
Else If Cmd = 'list' Then DoList
Else If Cmd = 'limits' Then DoLimits
Else If Cmd = 'limit' Then DoSetLimits
Else If Cmd = 'usage' Then DoUsage
Else If Cmd = 'revoke' Then DoRevoke
Else DoRotate;
End.
