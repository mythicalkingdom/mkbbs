{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiAct;   {What the JSON API can do (API.md "Actions"): run an event now, call a link now, hang up a node.  Each is what the sysop monitor does with its keys.}

{$mode objfpc}{$H+}

Interface

Uses fpjson, MKGlobT, MKApiTok;

Function ApiRunEvent(Const RunDir: String; N: Integer; Var Code: Integer; Var Err: String): TJSONObject;
  {asks mklisten to run the event now (events.cmd, as mkmon does); 202.  Nil: Code and Err say why (404 no such event, 503 the scheduler does not run)}

Function ApiPollLink(Const RunDir, Link: String; All: Boolean; Var Code: Integer; Var Err: String): TJSONObject;
  {POLL <address> or POLL * on the control socket of the mailer; what the mailer answers is in the result.  Nil: Code and Err}

Function ApiMailerVerb(Const RunDir, Verb, Link: String; Var Code: Integer; Var Err: String): TJSONObject;
  {rescan, reload (no link), hold, free (a link): the commands of the mailer that the sysop monitor has keys for}

Function ApiAnnounce(Const RunDir: String; Req: TJSONObject; Var Code: Integer; Var Err: String): TJSONObject;
  {a message of the sysop to the callers of every node (Node 0) or of one: they see it at their next key wait}

Function ApiUserEdit(Const RunDir, BbsDir, Name: String; Req: TJSONObject; Const Tk: TApiToken; Var Fields: String; Var Code: Integer; Var Err: String): TJSONObject;
  {changes of a user: level, flags, flagon, flagoff, city, elapsed, credit (as the scripts of the sysop have them; never the password); Fields lists what was in the request}

Function ApiKickNode(Const RunDir, BbsDir: String; N: Integer; Var Code: Integer; Var Err: String; Var Who: String): TJSONObject;
  {hangs up the caller of a node (the 'K' of the monitor); Who is the name that was on it.  Nil: Code and Err}

Function JsonSafe(Const S: String): String;
  {the body of a request with every character outside ASCII (a \uXXXX escape, or UTF-8 as it was sent) written as \u0001 and six hex digits of its code point: the JSON library of this program does not keep
   such characters whatever the code page of the system is, ASCII it keeps.  ApiPostMessage reads them back}

Function ApiViewerLoad(Const UserName: String; Var Sec: SecType; Var Shown, Handle: String; Var Code: Integer; Var Err: String): Boolean;
  {the user that a read token names: his security (what he may see) and his name as the BBS has it.  False (403): the user is not there or is deleted: a token of a user does not read as a stranger}

Function ApiFileDownload(Area: Integer; Const Name, UserName: String; Var Path, Shown: String; Var Size: Int64; Var Code: Integer; Var Err: String): Boolean;
  {the file of an area for GET: the name has to be one of the files of the area (never a path); a token that names a user needs that user's view and download access and his daily limit (K).  UserName '' = a utility: any area}

Procedure ApiDownloadDone(Size: Int64);
  {the file was sent to the user of the last ApiFileDownload: counted (download count and K of the day) and the record written}

Function ApiPostMessage(Area: Integer; Const UserName: String; CanSetSender, CheckDupes: Boolean; Req: TJSONObject; Var Code: Integer; Var Err: String): TJSONObject;
  {posts a message as the user that the token names, if that user may write in the area; Req: to, subject, text, private, and from (only when CanSetSender: another name, a user of the BBS with the access of that user, or any other name with the access of the token's user).  201 and the number; Nil: Code and Err}

Implementation

Uses SysUtils, Classes, BaseUnix, Unix, Sockets, MKChatCore, MKCfgAbs, MKName, MKCp437, MKDoor, MKFile, MKString, MKUpCore, MKApiDupe, MKDupe, Crc32, MKFileIdx, MKFileList, MKApiData, MKHostW;


Function ApiRunEvent(Const RunDir: String; N: Integer; Var Code: Integer; Var Err: String): TJSONObject;
  Var
    L: TStringList;
    i: Integer;
    Found: Boolean;
    St: Stat;
    Fd: LongInt;
    S: String;

  Begin
  Result := Nil;
  If (RunDir = '') Or Not FileExists(RunDir + '/events.info') Then
    Begin
    Code := 503;
    Err := 'the scheduler is not running (no events.info)';
    Exit;
    End;
  If (fpStat(RunDir + '/events.info', St) = 0) And (fpTime - St.st_mtime > 15) Then
    Begin
    Code := 503;
    Err := 'the scheduler does not answer (events.info is old)';
    Exit;
    End;
  L := TStringList.Create;
  Found := False;
  Try
    Try
      L.LoadFromFile(RunDir + '/events.info');
    Except
      L.Clear;
    End;
    For i := 0 To L.Count - 1 Do
      If Copy(L[i], 1, 2) = 'E' + #9 Then
        If StrToIntDef(Copy(L[i], 3, Pos(#9, Copy(L[i], 3, 20) + #9) - 1), 0) = N Then
          Found := True;
  Finally
    L.Free;
  End;
  If Not Found Then
    Begin
    Code := 404;
    Err := 'no such event';
    Exit;
    End;
  S := 'RUN ' + IntToStr(N) + #10;
  Fd := fpOpen(PChar(RunDir + '/events.cmd'), O_WRONLY Or O_CREAT Or O_APPEND, &600);
  If (Fd < 0) Or (fpWrite(Fd, S[1], Length(S)) <> Length(S)) Then
    Begin
    If Fd >= 0 Then
      fpClose(Fd);
    Code := 500;
    Err := 'the request to the scheduler could not be written';
    Exit;
    End;
  fpClose(Fd);
  Result := TJSONObject.Create;
  Result.Add('queued', True);
  Result.Add('event', N);
  Code := 202;
  End;


Function ValidLink(Const S: String): Boolean;
  Var
    i: Integer;

  Begin
  Result := (S <> '') And (Length(S) <= 40);
  For i := 1 To Length(S) Do
    If Not (S[i] In ['0'..'9', ':', '/', '.', '@', 'a'..'z', 'A'..'Z', '-']) Then
      Result := False;
  End;


Function MailerCmd(Const RunDir, Cmd: String; Var Code: Integer; Var Err: String): TJSONObject;
  {one command line to the control socket of the mailer, and its ACK or ERR line}
  Var
    Sock: LongInt;
    A: TUnixSockAddr;
    Path, Buf, Line, Reply: String;
    Raw: Array[0..4095] Of Char;
    N, p: Integer;
    Fds: TPollFd;
    Start: TDateTime;

  Begin
  Result := Nil;
  Path := RunDir + '/mailer.sock';
  Sock := -1;
  If (RunDir <> '') And (Length(Path) <= 100) Then
    Begin
    Sock := fpSocket(AF_UNIX, SOCK_STREAM, 0);
    If Sock >= 0 Then
      Begin
      FillChar(A, SizeOf(A), 0);
      A.family := AF_UNIX;
      Move(Path[1], A.path, Length(Path));
      If fpConnect(Sock, @A, SizeOf(A)) <> 0 Then
        Begin
        fpClose(Sock);
        Sock := -1;
        End;
      End;
    End;
  If Sock < 0 Then
    Begin
    Code := 503;
    Err := 'the mailer is not running';
    Exit;
    End;
  Line := Cmd + #10;
  fpSend(Sock, @Line[1], Length(Line), MSG_NOSIGNAL);
  Buf := '';
  Reply := '';
  Start := Now;
  While (Reply = '') And ((Now - Start) * 86400 < 4) Do
    Begin
    Fds.fd := Sock;
    Fds.events := POLLIN;
    Fds.revents := 0;
    If fpPoll(@Fds, 1, 300) <= 0 Then
      Continue;
    N := fpRecv(Sock, @Raw[0], SizeOf(Raw), MSG_NOSIGNAL);
    If N <= 0 Then
      Break;
    SetLength(Line, N);
    Move(Raw[0], Line[1], N);
    Buf := Buf + Line;
    Repeat
      p := Pos(#10, Buf);
      If p > 0 Then
        Begin
        Line := Trim(Copy(Buf, 1, p - 1));
        Delete(Buf, 1, p);
        If (Copy(Line, 1, 4) = 'ACK ') Or (Copy(Line, 1, 4) = 'ERR ') Or (Line = 'ACK') Then
          Reply := Line;
        End;
    Until (p = 0) Or (Reply <> '');
    End;
  fpClose(Sock);
  If Reply = '' Then
    Begin
    Code := 504;
    Err := 'the mailer did not answer';
    Exit;
    End;
  If Copy(Reply, 1, 3) = 'ERR' Then
    Begin
    If Pos('is not a link', Reply) > 0 Then
      Code := 404
    Else
      Code := 409;
    Err := Trim(Copy(Reply, 5, 300));
    Exit;
    End;
  Result := TJSONObject.Create;
  Result.Add('ok', True);
  Result.Add('reply', Trim(Copy(Reply, 5, 300)));
  Code := 200;
  End;


Function ApiPollLink(Const RunDir, Link: String; All: Boolean; Var Code: Integer; Var Err: String): TJSONObject;
  Begin
  Result := Nil;
  If Not All Then
    If Not ValidLink(Link) Then
      Begin
      Code := 400;
      Err := 'the link is an address like 1:110/290';
      Exit;
      End;
  If All Then
    Result := MailerCmd(RunDir, 'POLL *', Code, Err)
  Else
    Result := MailerCmd(RunDir, 'POLL ' + Link, Code, Err);
  End;


Function ApiMailerVerb(Const RunDir, Verb, Link: String; Var Code: Integer; Var Err: String): TJSONObject;
  Begin
  Result := Nil;
  If (Verb = 'rescan') Or (Verb = 'reload') Then
    Result := MailerCmd(RunDir, UpperCase(Verb), Code, Err)
  Else If (Verb = 'hold') Or (Verb = 'free') Then
    Begin
    If Not ValidLink(Link) Then
      Begin
      Code := 400;
      Err := 'the link is an address like 1:110/290';
      Exit;
      End;
    Result := MailerCmd(RunDir, UpperCase(Verb) + ' ' + Link, Code, Err);
    End
  Else
    Begin
    Code := 404;
    Err := 'no such command (rescan, reload, hold, free)';
    End;
  End;


Function ApiKickNode(Const RunDir, BbsDir: String; N: Integer; Var Code: Integer; Var Err: String; Var Who: String): TJSONObject;
  Var
    Nodes: TJSONObject;
    Arr: TJSONArray;
    i: Integer;
    Found: Boolean;
    Reply: String;

  Begin
  Result := Nil;
  Who := '';
  Found := False;
  Nodes := ApiNodes(RunDir, BbsDir);
  Try
    Arr := TJSONArray(Nodes.Find('nodes'));
    If Arr <> Nil Then
      For i := 0 To Arr.Count - 1 Do
        If TJSONObject(Arr[i]).Get('node', 0) = N Then
          Begin
          Found := True;
          Who := TJSONObject(Arr[i]).Get('user', '');
          End;
  Finally
    Nodes.Free;
  End;
  If Not Found Then
    Begin
    Code := 404;
    Err := 'no caller on that node';
    Exit;
    End;
  If Not HwNodeCommand(RunDir, N, 'K', 0, Reply) Then
    Begin
    Code := 502;
    Err := Reply;
    Exit;
    End;
  Result := TJSONObject.Create;
  Result.Add('kicked', True);
  Result.Add('node', N);
  Result.Add('user', Who);
  Code := 200;
  End;


Function ToUtf(Const S: String): String;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 1 To Length(S) Do
    If Ord(S[i]) < 128 Then
      Result := Result + S[i]
    Else
      Result := Result + Cp437ToUtf8(Ord(S[i]));
  End;


Function JsonSafe(Const S: String): String;
  Var
    i, k, n: Integer;
    U, Lo: Cardinal;
    C: Byte;
    Extra: Integer;

  Function Hex4At(p: Integer): Integer;
    Var
      j: Integer;
      V: Integer;

    Begin
    Result := -1;
    If p + 3 > Length(S) Then
      Exit;
    V := 0;
    For j := 0 To 3 Do
      Begin
      If Not (S[p + j] In ['0'..'9', 'a'..'f', 'A'..'F']) Then
        Exit;
      V := V * 16 + StrToInt('$' + S[p + j]);
      End;
    Result := V;
    End;

  Begin
  Result := '';
  i := 1;
  While i <= Length(S) Do
    Begin
    C := Ord(S[i]);
    If (S[i] = '\') And (i < Length(S)) Then
      Begin
      If (S[i + 1] = 'u') And (Hex4At(i + 2) >= 0) Then
        Begin
        U := Hex4At(i + 2);
        k := i + 6;
        If (U >= $D800) And (U <= $DBFF) And (k + 5 <= Length(S)) And (S[k] = '\') And (S[k + 1] = 'u') And (Hex4At(k + 2) >= $DC00) And (Hex4At(k + 2) <= $DFFF) Then
          Begin
          Lo := Hex4At(k + 2);
          U := $10000 + ((U - $D800) Shl 10) + (Lo - $DC00);
          k := k + 6;
          End;
        Result := Result + '\u0001' + IntToHex(U, 6);
        i := k;
        End
      Else
        Begin
        Result := Result + S[i] + S[i + 1];
        Inc(i, 2);
        End;
      Continue;
      End;
    If C < $80 Then
      Begin
      Result := Result + S[i];
      Inc(i);
      Continue;
      End;
    Extra := 0;
    U := $FFFD;
    If (C And $E0) = $C0 Then
      Begin U := C And $1F; Extra := 1; End
    Else If (C And $F0) = $E0 Then
      Begin U := C And $0F; Extra := 2; End
    Else If (C And $F8) = $F0 Then
      Begin U := C And $07; Extra := 3; End;
    If Extra = 0 Then
      Inc(i)
    Else
      Begin
      For n := 1 To Extra Do
        If (i + n <= Length(S)) And ((Ord(S[i + n]) And $C0) = $80) Then
          U := (U Shl 6) Or (Ord(S[i + n]) And $3F)
        Else
          U := $FFFD;
      Inc(i, Extra + 1);
      End;
    Result := Result + '\u0001' + IntToHex(U, 6);
    End;
  End;


Function ToCp437(Const S: String): String;
  {text from JsonSafe (ASCII, and #1 with six hex digits for each other character) to the DOS character set of the message bases; what has no place there becomes ?}
  Var
    i: Integer;
    U: Cardinal;
    B: Byte;

  Begin
  Result := '';
  i := 1;
  While i <= Length(S) Do
    Begin
    If (S[i] = #1) And (i + 6 <= Length(S)) Then
      Begin
      U := StrToIntDef('$' + Copy(S, i + 1, 6), $FFFD);
      Inc(i, 7);
      If U > $FFFF Then
        B := 0
      Else
        B := Utf8ToCp437(Word(U));
      If B = 0 Then
        Result := Result + '?'
      Else
        Result := Result + Chr(B);
      Continue;
      End;
    If S[i] = #13 Then
      Begin
      Inc(i);
      Continue;
      End;
    If (Ord(S[i]) >= 32) Or (S[i] = #10) Then
      Result := Result + S[i]
    Else
      Result := Result + ' ';
    Inc(i);
    End;
  End;


Function JText(O: TJSONObject; Const Name, Def: String): String;
  Var
    D: TJSONData;

  Begin
  Result := Def;
  D := O.Find(Name);
  If (D <> Nil) And (D.JSONType = jtString) Then
    Result := D.AsString;
  End;


Procedure WrapInto(Const Line: String; Body: TStrings);
  {a line of more than 78 characters is broken at a blank (messages are read on 80 columns, and the message base keeps 250 at most)}
  Var
    L: String;
    k: Integer;

  Begin
  L := TrimRight(Line);
  While Length(L) > 78 Do
    Begin
    k := 78;
    While (k > 20) And (L[k] <> ' ') Do
      Dec(k);
    If k <= 20 Then
      k := 78;
    Body.Add(TrimRight(Copy(L, 1, k)));
    L := TrimLeft(Copy(L, k + 1, Length(L)));
    End;
  Body.Add(L);
  End;


Function KludgeText(Const S: String): Boolean;
  {a MSGID or REPLY value: nothing, or one line of printable ASCII, 120 characters at most}
  Var
    i: Integer;

  Begin
  Result := Length(S) <= 120;
  For i := 1 To Length(S) Do
    If (S[i] < ' ') Or (S[i] > '~') Then
      Result := False;
  End;


Function TossCrcOf(Const Tag, Id: String): LongInt;
  {the value the tosser keeps in dupe.mk for a message: its area tag and MSGID}
  Var
    S: String;
    i: Integer;

  Begin
  S := UpperCase(Tag) + #0 + Id;
  Result := -1;
  For i := 1 To Length(S) Do
    Result := UpdC32(Ord(S[i]), Result);
  End;


Var
  TossDupes: DupeObj;
  TossOpen: Boolean = False;


Function OpenTossDupes: Boolean;
  {dupe.mk in the inbound directory of the tosser, as mktoss opens it (20000 places, 14 days)}
  Var
    D: String;

  Begin
  If TossOpen Then
    Exit(True);
  D := Trim(Config^.GetEchoInPath);
  If D = '' Then
    Exit(False);
  D := IncludeTrailingPathDelimiter(D);
  If Not DirectoryExists(D) Then
    Exit(False);                                     {no inbound directory: no tosser here (an existing dupe.mk is the tosser's; one that is not there is made as the tosser makes it)}
  TossDupes.Init;
  TossDupes.Open(D + 'dupe.mk', 20000);
  TossDupes.SetDays(14);
  TossOpen := True;
  Result := True;
  End;


Function FindUserNamed(Const Name: String): Boolean;
  {the record of the user is the current one of NameSearch}
  Var
    N, i: Integer;
    Want: String;

  Begin
  Result := False;
  Want := LowerCase(Name);
  NameSearch.GoToPosition(0);
  N := NameSearch.GetNumUsers;
  For i := 0 To N - 1 Do
    Begin
    NameSearch.GoToPosition(i);
    If LowerCase(NameSearch.GetName) = Want Then
      Exit(True);
    End;
  End;


Function ApiPostMessage(Area: Integer; Const UserName: String; CanSetSender, CheckDupes: Boolean; Req: TJSONObject; Var Code: Integer; Var Err: String): TJSONObject;
  Var
    AsName, Key, MsgId, ReplyId, Tag: String;
    DFd: LongInt;
    Same: LongInt;
    Kl: TStringList;
    TossDupe: Boolean;
    TossCrc: LongInt;
    Sec: SecType;
    To_, Subj, Text, From_: String;
    Priv, WantPriv: Boolean;
    Body: TStringList;
    Raw: TStringList;
    i: Integer;
    Num: LongInt;
    E2: String;

  Begin
  Result := Nil;
  If UserName = '' Then
    Begin
    Code := 403;
    Err := 'the token does not name a user (mkapitoken add ... -u "User Name"): a message needs a sender';
    Exit;
    End;
  If (Area < 1) Or (Area > Config^.GetMaxMsgAreas) Or (Config^.GetMsgName(Area) = '') Then
    Begin
    Code := 404;
    Err := 'no such message area';
    Exit;
    End;
  If Config^.GetMsgType(Area) = NetMail Then
    Begin
    Code := 400;
    Err := 'netmail areas are not served here (a netmail needs an address)';
    Exit;
    End;
  NameSearch.Init;
  NameSearch.SetBbsType(DetectBbsType);
  NameSearch.SetCreate(False);
  If Not FindUserNamed(UserName) Then
    Begin
    Code := 403;
    Err := 'the user of the token is not there';
    Exit;
    End;
  If NameSearch.IsDeleted Then
    Begin
    Code := 403;
    Err := 'the user of the token is deleted';
    Exit;
    End;
  From_ := NameSearch.GetName;
  NameSearch.GetSec(Sec);
  AsName := Trim(JText(Req, 'from', ''));
  If AsName <> '' Then
    Begin
    If Not CanSetSender Then
      Begin
      Code := 403;
      Err := 'the token may not set the sender (the scope messages:sender)';
      Exit;
      End;
    AsName := ToCp437(AsName);
    If (Length(AsName) > 35) Or (Pos(#10, AsName) > 0) Then
      Begin
      Code := 400;
      Err := 'the sender is a name of 35 characters at most';
      Exit;
      End;
    If FindUserNamed(AsName) Then
      Begin
      If NameSearch.IsDeleted Then
        Begin
        Code := 400;
        Err := 'that user is deleted';
        Exit;
        End;
      From_ := NameSearch.GetName;                {a user of the BBS: the message is posted with that user's access}
      NameSearch.GetSec(Sec);
      End
    Else
      From_ := AsName;                            {a name from outside: posted with the access of the token's user}
    End;
  MsgId := JText(Req, 'msgid', '');
  ReplyId := JText(Req, 'reply', '');
  If (MsgId <> '') Or (ReplyId <> '') Then
    Begin
    If (Not KludgeText(MsgId)) Or (Not KludgeText(ReplyId)) Then            {checked as sent: Trim would take a control character off the ends}
      Begin
      Code := 400;
      Err := '"msgid" and "reply" are one line of printable ASCII of 120 characters at most, like "1:110/290 3a5f7c01"';
      Exit;
      End;
    MsgId := Trim(MsgId);
    ReplyId := Trim(ReplyId);
    If Not CanSetSender Then
      Begin
      Code := 403;
      Err := 'the token may not set "msgid" or "reply" (the scope messages:sender)';
      Exit;
      End;
    If (Not KludgeText(MsgId)) Or (Not KludgeText(ReplyId)) Then
      Begin
      Code := 400;
      Err := '"msgid" and "reply" are one line of printable ASCII of 120 characters at most, like "1:110/290 3a5f7c01"';
      Exit;
      End;
    End;
  If Not Config^.MsgWriteAccess(Area, Sec) Then
    Begin
    Code := 403;
    Err := 'the user may not write in this area';
    Exit;
    End;
  Subj := Trim(ToCp437(JText(Req, 'subject', '')));
  Text := ToCp437(JText(Req, 'text', ''));
  To_ := Trim(ToCp437(JText(Req, 'to', 'All')));
  WantPriv := Req.Get('private', False);
  If (Subj = '') Or (Trim(Text) = '') Then
    Begin
    Code := 400;
    Err := 'a message needs "subject" and "text" (and may have "to" and "private")';
    Exit;
    End;
  If (Length(Subj) > 72) Or (Length(To_) > 35) Then
    Begin
    Code := 400;
    Err := 'the subject is 72 characters at most, the name in "to" 35';
    Exit;
    End;
  If To_ = '' Then
    To_ := 'All';
  Priv := WantPriv;
  If Config^.MsgAllowPriv(Area) Then
    Begin
    If Not Config^.MsgAllowPubl(Area) Then
      Priv := True;
    End
  Else
    Begin
    If Config^.MsgAllowPubl(Area) Then
      Begin
      If WantPriv Then
        Begin
        Code := 400;
        Err := 'this area takes no private messages';
        Exit;
        End;
      Priv := False;
      End
    Else
      Begin
      Code := 403;
      Err := 'this area takes no messages';
      Exit;
      End;
    End;
  If Priv And (LowerCase(To_) = 'all') Then
    Begin
    Code := 400;
    Err := 'a private message needs "to": the name of a user';
    Exit;
    End;
  If Priv Then
    Begin
    NameSearch.Init;
    NameSearch.SetBbsType(DetectBbsType);
    NameSearch.SetCreate(False);
    If Not FindUserNamed(To_) Then
      Begin
      Code := 400;
      Err := 'a private message goes to a user of this BBS: there is none called ' + To_;
      Exit;
      End;
    To_ := NameSearch.GetName;
    End;
  Raw := TStringList.Create;
  Body := TStringList.Create;
  Try
    Raw.Text := StringReplace(Text, #10, LineEnding, [rfReplaceAll]);
    If Raw.Count > 500 Then
      Begin
      Code := 400;
      Err := 'a message has 500 lines at most';
      Exit;
      End;
    For i := 0 To Raw.Count - 1 Do
      WrapInto(Raw[i], Body);
    Kl := TStringList.Create;                      {the kludge lines; empty while the key is made}
    DFd := -1;
    TossDupe := False;
    TossCrc := 0;
    Tag := '';
    If Config^.GetMsgType(Area) = EchoMail Then
      Tag := Config^.GetEchoAreaTag(Area);          {only an echomail area has a tag, and the tosser's dupe file}
    If CheckDupes Then
      Begin
      If MsgId <> '' Then
        Key := DupeKey(Area, 'MSGID', UpperCase(Tag), UpperCase(MsgId), False, Kl)       {a message that has a MSGID is the same message when the MSGID is the same, whatever the text}
      Else
        Key := DupeKey(Area, From_, To_, Subj, Priv, Body);
      DFd := DupeLock(IncludeTrailingPathDelimiter(Config^.GetBbsPath) + 'apidupe.dat');
      If DFd >= 0 Then
        Begin
        Same := DupeFind(DFd, Key, Area);
        If Same > 0 Then
          Begin
          DupeUnlock(DFd);
          Kl.Free;
          Result := TJSONObject.Create;
          Result.Add('posted', False);
          Result.Add('duplicate', True);
          Result.Add('area', Area);
          Result.Add('number', Same);
          Code := 200;
          Exit;
          End;
        End;
      End;
    If (MsgId <> '') And CheckDupes And (Tag <> '') Then
      Begin
      {the tosser's own dupe file (dupe.mk of the inbound directory): a message with this MSGID that came from the network is a duplicate, and the one we post is entered, so that it is dropped when it comes back}
      TossCrc := TossCrcOf(Tag, MsgId);
      If OpenTossDupes Then
        Begin
        TossDupe := TossDupes.DupeCheck(TossCrc);
        If TossDupe Then
          Begin
          DupeUnlock(DFd);
          Kl.Free;
          Result := TJSONObject.Create;
          Result.Add('posted', False);
          Result.Add('duplicate', True);
          Result.Add('area', Area);
          Result.Add('number', TJSONNull.Create);
          Result.Add('reason', 'a message with this MSGID has been tossed in or posted before');
          Code := 200;
          Exit;
          End;
        End;
      End;
    If MsgId <> '' Then
      Kl.Add('MSGID: ' + MsgId);
    If ReplyId <> '' Then
      Kl.Add('REPLY: ' + ReplyId);
    If Not HwPostMsgK(Area, From_, To_, Subj, Priv, Body, Kl, Num, E2) Then
      Begin
      If (MsgId <> '') And (TossCrc <> 0) And TossOpen Then
        TossDupes.Forget(TossCrc);                 {it was not posted: the MSGID is free again}
      Kl.Free;
      DupeUnlock(DFd);
      Code := 500;
      Err := E2;
      Exit;
      End;
    Kl.Free;
    If DFd >= 0 Then
      Begin
      DupeAdd(DFd, Key, Area, Num);
      DupeUnlock(DFd);
      End;
  Finally
    Raw.Free;
    Body.Free;
  End;
  Result := TJSONObject.Create;
  Result.Add('posted', True);
  Result.Add('area', Area);
  Result.Add('number', Num);
  Result.Add('from', ToUtf(From_));
  Result.Add('to', ToUtf(To_));
  Result.Add('private', Priv);
  Code := 201;
  End;


Var
  DlUser: Boolean = False;


Function LoadDoorUser(Const UserName: String; Var Code: Integer; Var Err: String): Boolean;
  Begin
  Result := False;
  Code := 403;
  If UserName = '' Then
    Begin
    Err := 'the token does not name a user';
    Exit;
    End;
  User.Init;
  User.SetUserBbsType(DetectBbsType);
  User.GetUserPos(UserName);
  If Not User.UserFound Then
    Begin
    Err := 'the user of the token is not there';
    Exit;
    End;
  User.ReadUser;
  Prompts.Init;                       {the library asks for prompt texts: the language file, so that a missing string is empty}
  Prompts.Load(Config^.FindBbsFile(Config^.GetLangFile(1) + '.lc') + Config^.GetLangFile(1) + '.lc');
  If (User.UserInfo^.ExitInfo.User.Attr And 1) <> 0 Then
    Begin
    Err := 'the user of the token is deleted';
    Exit;
    End;
  Result := True;
  End;


Function ApiViewerLoad(Const UserName: String; Var Sec: SecType; Var Shown, Handle: String; Var Code: Integer; Var Err: String): Boolean;
  Begin
  Result := LoadDoorUser(UserName, Code, Err);
  If Result Then
    Begin
    User.GetUserSec(Sec);
    Shown := User.GetUserName;
    Handle := User.GetUserHandle;
    End;
  End;


Function ApiFileDownload(Area: Integer; Const Name, UserName: String; Var Path, Shown: String; Var Size: Int64; Var Code: Integer; Var Err: String): Boolean;
  Var
    Sec: SecType;
    Dir: String;
    Ents: TFileEnts;
    k, i, Hits: Integer;
    St: Stat;
    Left: Int64;

  Begin
  Result := False;
  DlUser := False;
  If (Area < 1) Or (Area > Config^.GetMaxFileAreas) Or (Config^.GetFileAreaName(Area) = '') Then
    Begin
    Code := 404;
    Err := 'no such file area';
    Exit;
    End;
  If UserName <> '' Then
    Begin
    If Not LoadDoorUser(UserName, Code, Err) Then
      Exit;
    User.GetUserSec(Sec);
    If Not Config^.FileViewAccess(Area, Sec) Then
      Begin
      Code := 404;
      Err := 'no such file area';
      Exit;
      End;
    If Not Config^.FileDLAccess(Area, Sec) Then
      Begin
      Code := 403;
      Err := 'downloads are not allowed in this area for this user';
      Exit;
      End;
    End;
  Dir := WithBackSlash(Config^.GetFileAreaPath(Area));
  If (Dir = '') Or Not DirectoryExists(Dir) Then
    Begin
    Code := 503;
    Err := 'the folder of the file area is not there';
    Exit;
    End;
  AreaFiles(Area, Ents, True);
  IndexFlush;
  k := FindEnt(Ents, Name);
  If k < 0 Then
    Begin                                           {another case of the name: when it is one file}
    Hits := 0;
    For i := 0 To High(Ents) Do
      If CompareText(Ents[i].Name, Name) = 0 Then
        Begin
        k := i;
        Inc(Hits);
        End;
    If Hits <> 1 Then
      k := -1;
    End;
  If k < 0 Then
    Begin
    Code := 404;
    Err := 'no such file in this area';
    Exit;
    End;
  Path := Dir + Ents[k].Name;
  Shown := Ents[k].Name;
  If fpStat(Path, St) <> 0 Then
    Begin
    Code := 404;
    Err := 'no such file in this area';
    Exit;
    End;
  Size := St.st_size;
  If UserName <> '' Then
    Begin
    Left := Int64(User.GetUserDLLimit) - User.GetUserTodayK;
    If (Size Div 1024) > Left Then
      Begin
      Code := 403;
      Err := 'the daily download limit of the user is used up (K left today: ' + IntToStr(Left) + ')';
      Exit;
      End;
    DlUser := True;
    End;
  Result := True;
  End;


Procedure ApiDownloadDone(Size: Int64);
  Begin
  If DlUser Then
    Begin
    User.UpdateForDL(Size);
    User.WriteUser;
    DlUser := False;
    End;
  End;



Function ApiAnnounce(Const RunDir: String; Req: TJSONObject; Var Code: Integer; Var Err: String): TJSONObject;
  Var
    T, C: String;
    i, Node: Integer;

  Begin
  Result := Nil;
  T := '';
  Node := Req.Get('node', 0);
  C := ToCp437(JText(Req, 'text', ''));
  For i := 1 To Length(C) Do
    If (C[i] >= ' ') And (C[i] <> #127) Then
      T := T + C[i];
  T := Trim(T);
  If T = '' Then
    Begin
    Code := 400;
    Err := '"text" is the message to the callers';
    Exit;
    End;
  If Length(T) > 200 Then
    Begin
    Code := 400;
    Err := 'the message is 200 characters at most';
    Exit;
    End;
  If (Node < 0) Or (Node > 255) Then
    Begin
    Code := 400;
    Err := '"node" is a node number, or 0 (or none) for every node';
    Exit;
    End;
  If (RunDir = '') Or Not DirectoryExists(RunDir) Then
    Begin
    Code := 503;
    Err := 'the run directory is not there';
    Exit;
    End;
  SysMsgSend(RunDir, T, Node);
  Result := TJSONObject.Create;
  Result.Add('sent', True);
  Result.Add('node', Node);
  Code := 200;
  End;


Function ApiUserEdit(Const RunDir, BbsDir, Name: String; Req: TJSONObject; Const Tk: TApiToken; Var Fields: String; Var Code: Integer; Var Err: String): TJSONObject;
  Const
    FieldNames: Array[0..6] Of String = ('level', 'flags', 'flagon', 'flagoff', 'city', 'elapsed', 'credit');

  Var
    i, k: Integer;
    D: TJSONData;
    V, Shown, E2: String;
    N: Int64;
    OnLine: TStringList;
    Nodes: TJSONObject;
    Arr: TJSONArray;
    Done: TJSONArray;
    Known: Boolean;
    Vals: Array[0..6] Of String;

  Begin
  Result := Nil;
  Fields := '';
  If (Name = '') Or (StrToIntDef(Name, -1) >= 0) Then
    Begin
    Code := 400;
    Err := 'the user is a name, not a number';
    Exit;
    End;
  For i := 0 To Req.Count - 1 Do
    Begin
    Known := False;
    For k := 0 To High(FieldNames) Do
      If FieldNames[k] = Req.Names[i] Then
        Known := True;
    If Not Known Then
      Begin
      Code := 400;
      Err := 'unknown field ' + Req.Names[i] + ' (level flags flagon flagoff city elapsed credit)';
      Exit;
      End;
    End;
  For k := 0 To High(FieldNames) Do
    Begin
    Vals[k] := '';
    D := Req.Find(FieldNames[k]);
    If D = Nil Then
      Continue;
    Fields := Fields + FieldNames[k] + ' ';
    If Not ScopeAllows(Tk, 'users:edit', FieldNames[k]) Then
      Begin
      Code := 403;
      Err := 'the token may not change ' + FieldNames[k];
      Exit;
      End;
    If FieldNames[k] = 'city' Then
      Begin
      If D.JSONType <> jtString Then
        Begin
        Code := 400;
        Err := 'city is text';
        Exit;
        End;
      V := Trim(ToCp437(D.AsString));
      If Length(V) > 25 Then
        Begin
        Code := 400;
        Err := 'city is 25 characters at most';
        Exit;
        End;
      Vals[k] := V;
      End
    Else
      Begin
      If D.JSONType <> jtNumber Then
        Begin
        Code := 400;
        Err := FieldNames[k] + ' is a number';
        Exit;
        End;
      N := D.AsInt64;
      If ((FieldNames[k] = 'level') Or (FieldNames[k] = 'elapsed')) And ((N < 0) Or (N > 65535)) Then
        Begin
        Code := 400;
        Err := FieldNames[k] + ' is 0 to 65535';
        Exit;
        End;
      If ((FieldNames[k] = 'flagon') Or (FieldNames[k] = 'flagoff')) And ((N < 1) Or (N > 32)) Then
        Begin
        Code := 400;
        Err := FieldNames[k] + ' is a flag number from 1 to 32';
        Exit;
        End;
      Vals[k] := IntToStr(N);
      End;
    End;
  Fields := Trim(Fields);
  If Fields = '' Then
    Begin
    Code := 400;
    Err := 'the body names what to change: level, flags, flagon, flagoff, city, elapsed, credit';
    Exit;
    End;
  OnLine := TStringList.Create;
  Nodes := ApiNodes(RunDir, BbsDir);
  Try
    Arr := TJSONArray(Nodes.Find('nodes'));
    If Arr <> Nil Then
      For i := 0 To Arr.Count - 1 Do
        OnLine.Add(LowerCase(DosFromUtf8(TJSONObject(Arr[i]).Get('user', ''))));
  Finally
    Nodes.Free;
  End;
  Done := TJSONArray.Create;
  Try
    Shown := '';
    For k := 0 To High(FieldNames) Do
      If Vals[k] <> '' Then
        Begin
        If Not HwUserSet(Name, FieldNames[k], Vals[k], OnLine, Shown, E2) Then
          Begin
          If Pos('no such user', E2) > 0 Then
            Code := 404
          Else If Pos('on line', E2) > 0 Then
            Code := 409
          Else
            Code := 400;
          Err := E2;
          If Done.Count > 0 Then
            Err := Err + ' (already changed: ' + Done.AsJSON + ')';
          Exit;
          End;
        Done.Add(FieldNames[k]);
        End;
    Result := TJSONObject.Create;
    Result.Add('user', ToUtf(Shown));
    Result.Add('changed', Done);
    Done := Nil;
    Code := 200;
  Finally
    Done.Free;
    OnLine.Free;
  End;
  End;


End.
