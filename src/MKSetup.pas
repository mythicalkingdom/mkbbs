{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKSetup;

{$mode objfpc}{$H+}

{
     mksetup: makes a new BBS that mk can run: the folder, a default configuration, the language file, two message areas, a file area with an example file, a sample door, the menu and the text screens
     mk looks for.  The sysop then changes what he wants with mkconfig, mkmenu, mkdraw and mkusered.  It only makes: a folder that has a configuration is never touched.

       mksetup [-d dir] [-n "BBS name"] [-s "Sysop name"] [-l american|english] [-L language dir] [-a ftn address] [-c mklisten.json] [-u] [-p password] [-N] [-y]

         -d DIR    the BBS folder (default /opt/bbs); made when it is not there
         -n NAME   the name of the BBS (default "My BBS")
         -s NAME   the name of the sysop (default "Sysop")
         -l LANG   the language: american (default) or english
         -L DIR    where the compiled language files (AMERICAN.lc ...) and games/ are looked for (default: next to the programs, /usr/local/share/mkbbs, /usr/share/mkbbs)
         -a ADDR   the FTN (Fidonet style) address of the system, zone:net/node or zone:net/node.point, with @domain when it is not fidonet (1:2/3, 1:2/3.4@fidonet):
                   it becomes the main address, the mailer is enabled (it listens on port 24554, the tosser runs) and mkbinkcfg can write the settings of mkbink; the links
                   to the other systems are added with mkconfig (EchoMail, Mailer Links).  Without it no mailer is set up.
         -c FILE   the listener configuration of the system (default /etc/mkbbs/mklisten.json, made by the package from mklisten.example.json): when it still has the
                   folder of the example ("/bbs/ra") in its ports, "workdir" and "mailer", they are changed to this BBS (the old file is kept as FILE.orig); "-c none" leaves
                   it alone.  Needs the right to write it (root, or the owner); without it the command that does the same is shown.
         -u        also make the account of the sysop (the sysop name, security level 110, no need to be the first to register); -p gives its password, else one is made up and shown once
         -p PW     the password of that account (4 to 15 characters; implies -u)
         -N        do not make mklisten.json (the listener configuration: a telnet port 2323 and the sysop monitor on 127.0.0.1:2330 with a made-up password, shown once)
         -y        no questions: what is not given by an option is the default (no account, mklisten.json made)

     Without -y a question is asked for each of the first four that was not given, and whether to make the sysop account and mklisten.json.  The exit code: 0 done, 1 not usable (a bad option, no language file, a folder that cannot be made), 2 the folder
     has a configuration already.
}

Uses MKFile, MKSpawn, SysUtils, Classes,
  MKGlobT, MKCfgAbs, MKCfgMK, MKCfgNew, Default, MKOpen, MKMsgAbs, MKMsgMer, MKDoor, MKPwd, sha1;

Var
  Dir, BbsName, SysopName, Lang, ShareDir, SysopPwd, MonPwd, FtnText, FtnDomain: String;
  FtnAddr: AddrType;
  HasFtn, UpdateSys: Boolean;
  SysListen: String;
  Yes, MakeUser, MakeListen, GivenUser: Boolean;
  ExeDir: String;


Procedure Die(Code: Integer; S: String);
  Begin
  WriteLn(StdErr, 'mksetup: ', S);
  Halt(Code);
  End;


Function Slash(S: String): String;
  Begin
  If (S <> '') And (S[Length(S)] <> '/') Then
    Result := S + '/'
  Else
    Result := S;
  End;


Function Ask(Question, Default: String): String;
  Begin
  Write(Question, ' [', Default, ']: ');
  Result := '';
  If Not Eof(Input) Then
    ReadLn(Result);
  Result := Trim(Result);
  If Result = '' Then
    Result := Default;
  End;


Procedure Say(S: String);
  Begin
  WriteLn(S);
  End;


Procedure MakeDir(P: String);
  Begin
  If Not mfForceDirs(P) Then
    Die(1, 'cannot make the folder ' + P);
  End;


Procedure PutText(FN, Text: String);
  Var
    T: TStringList;

  Begin
  T := TStringList.Create;
  Try
    T.Text := Text;
    mfSaveList(T, FN);
  Finally
    T.Free;
  End;
  End;


Procedure CopyFile_(From, To_: String);
  Var
    S, D: TFileStream;

  Begin
  S := mfOpenStream(From, fmOpenRead Or fmShareDenyNone);
  Try
    D := mfOpenStream(To_, fmCreate);
    Try
      D.CopyFrom(S, 0);
    Finally
      D.Free;
    End;
  Finally
    S.Free;
  End;
  End;


Function FindShare(Const Sub, Name: String): String;
  {a file of the program's resources: -L dir, next to the programs (the source tree), then the installed places}
  Var
    C: Array[0..5] Of String;
    i: Integer;

  Begin
  If ShareDir <> '' Then
    C[0] := Slash(ShareDir) + Sub
  Else
    C[0] := '';
  C[1] := ExeDir + '../' + Sub;
  C[2] := ExeDir + '../share/mkbbs/' + Sub;
  C[3] := '/usr/local/share/mkbbs/' + Sub;
  C[4] := '/usr/share/mkbbs/' + Sub;
  C[5] := ExeDir + Sub;
  Result := '';
  For i := 0 To 5 Do
    If (C[i] <> '') And mfFileExists(Slash(C[i]) + Name) Then
      Begin
      Result := Slash(C[i]) + Name;
      Exit;
      End;
  End;


Function BbsId_(S: String): String;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 1 To Length(S) Do
    If UpCase(S[i]) In ['A'..'Z', '0'..'9'] Then
      If Length(Result) < 8 Then
        Result := Result + UpCase(S[i]);
  If Result = '' Then
    Result := 'MKBBS';
  End;


{------------------------------------------------------------ the menus}

Procedure MenuItem(Var F: File; Typ: Byte; Key: Char; Prompt, Data: String; Fg: Byte);
  Var
    R: MenuType;

  Begin
  FillChar(R, SizeOf(R), 0);
  R.Typ := Typ;
  R.Prompt := Prompt;
  R.Key := Key;
  R.Data := Data;
  R.FgColor := Fg;
  R.BgColor := 0;
  BlockWrite(F, R, 1);
  End;


Procedure Pair(Var F: File; T1: Byte; K1: Char; P1, D1: String; T2: Byte; K2: Char; P2, D2: String);
  Var
    Vis, i: Integer;
    L: String;

  Begin
  Vis := 0;
  For i := 1 To Length(P1) Do
    If P1[i] <> '^' Then
      Inc(Vis);
  L := P1;
  While Vis < 32 Do
    Begin
    L := L + ' ';
    Inc(Vis);
    End;
  MenuItem(F, T1, K1, L + ';', D1, 7);
  MenuItem(F, T2, K2, P2, D2, 7);
  End;


Procedure WriteTopMenu(MenuDir: String);
  {top.mnu: the menu mk starts with.  Record 0 is the header: the prompt, its colour (Fg, Bg) and the highlight colour (Typ, Security).}
  Var
    F: File;
    H: MenuType;
    G: Array[1..4] Of Record
      T: Byte;
      K: Char;
      P, D: String;
    End;
    NG, q: Integer;

  Procedure AddGame(T: Byte; K: Char; P, D: String);
    Begin
    Inc(NG);
    G[NG].T := T;
    G[NG].K := K;
    G[NG].P := P;
    G[NG].D := D;
    End;

  Begin
  mfAssign(F, MenuDir + 'top.mnu');
  mfRewrite(F, SizeOf(MenuType));
  FillChar(H, SizeOf(H), 0);
  H.Typ := 15;                         {highlight: bright white}
  H.Security := 0;
  H.Prompt := 'Command > ';
  H.Key := #0;
  H.FgColor := 11;
  H.BgColor := 0;
  BlockWrite(F, H, 1);
  MenuItem(F, 0, ' ', '^Main menu^', '', 7);          {no blank line above it: with the sample programs the menu has to stay short enough for a 24 line screen}
  MenuItem(F, 0, ' ', 'Messages: \kY   Files: \kZ', '', 7);
  MenuItem(F, 0, ' ', '', '', 7);
  { two columns: the left item keeps the line (a ; at the end of its prompt), padded to the width of the column }
  Pair(F, 23, 'R', '(^R^)ead messages', '/M', 27, 'P', '(^P^)ost a message', '/M');
  Pair(F, 49, 'J', '(^J^)ump to a message area', '', 22, 'C', '(^C^)heck for your mail', '');
  Pair(F, 31, 'F', '(^F^)ile list', '/F', 32, 'D', '(^D^)ownload a file', '/F');
  Pair(F, 33, 'U', '(^U^)pload a file', '/F', 50, 'A', 'Select a file (^A^)rea', '');
  Pair(F, 13, 'L', '(^L^)ist of users', '', 52, 'W', '(^W^)ho is on', '');
  Pair(F, 14, 'T', 'Your (^T^)ime statistics', '', 11, 'S', 'Page the (^S^)ysop', '');
  { the sample programs, two to a line; the Lua and BASIC ones only when this mksetup was built with those interpreters (build.sh: -dMKPASCAL, -dMKLUA, -dMKBASIC) }
  NG := 0;
  {$IFDEF MKPASCAL}
  AddGame(170, 'B', 'Cows and (^B^)ulls, a game', 'games/cowsandbulls.pas');
  {$ENDIF}
  {$IFDEF MKLUA}
  AddGame(177, 'O', 'W(^O^)rdguess, a Lua game', 'games/wordguess.lua');
  {$ENDIF}
  {$IFDEF MKBASIC}
  AddGame(169, 'K', 'Tal(^k^) to the Doctor, BASIC', 'games/doctor.bas');
  {$ENDIF}
  AddGame(8, 'V', '(^V^)ersion of the BBS', '');
  q := 1;
  While q <= NG Do
    Begin
    If q < NG Then
      Pair(F, G[q].T, G[q].K, G[q].P, G[q].D, G[q + 1].T, G[q + 1].K, G[q + 1].P, G[q + 1].D)
    Else
      MenuItem(F, G[q].T, G[q].K, G[q].P, G[q].D, 7);
    Inc(q, 2);
    End;
  MenuItem(F, 9, 'G', '(^G^)oodbye, log off', '', 7);
  Close(F);
  End;


{------------------------------------------------------------ passwords, the account, the listener}

Function MadeUpPassword(N: Integer): String;
  {letters and digits without the ones that look alike}
  Const
    Chars = 'abcdefghjkmnpqrstuvwxyz23456789';

  Var
    Fs: TFileStream;
    B: Array[0..31] Of Byte;
    i: Integer;

  Begin
  Fs := mfOpenStream('/dev/urandom', fmOpenRead);
  Try
    Fs.ReadBuffer(B, SizeOf(B));
  Finally
    Fs.Free;
  End;
  Result := '';
  For i := 0 To N - 1 Do
    Result := Result + Chars[(B[i] Mod Length(Chars)) + 1];
  End;


Function ParseFtn(Const S: String; Var A: AddrType; Var Domain: String): Boolean;
  {zone:net/node[.point][@domain]: numbers 0..65535, a zone of 1 or more}
  Var
    T: String;
    P, Q: Integer;

  Function Num(Const X: String; Var V: Word): Boolean;
    Var
      L: LongInt;
    Begin
    Num := False;
    If (X = '') Or (Length(X) > 5) Then
      Exit;
    If Not TryStrToInt(X, L) Then
      Exit;
    If (L < 0) Or (L > 65535) Then
      Exit;
    V := L;
    Num := True;
    End;

  Begin
  ParseFtn := False;
  FillChar(A, SizeOf(A), 0);
  Domain := '';
  T := Trim(S);
  P := Pos('@', T);
  If P > 0 Then
    Begin
    Domain := LowerCase(Copy(T, P + 1, 20));
    T := Copy(T, 1, P - 1);
    If Domain = '' Then
      Exit;
    End;
  P := Pos(':', T);
  If (P = 0) Or Not Num(Copy(T, 1, P - 1), A.Zone) Or (A.Zone = 0) Then
    Exit;
  T := Copy(T, P + 1, 100);
  P := Pos('/', T);
  If (P = 0) Or Not Num(Copy(T, 1, P - 1), A.Net) Then
    Exit;
  T := Copy(T, P + 1, 100);
  Q := Pos('.', T);
  If Q > 0 Then
    Begin
    If Not Num(Copy(T, Q + 1, 10), A.Point) Then
      Exit;
    T := Copy(T, 1, Q - 1);
    End;
  If Not Num(T, A.Node) Then
    Exit;
  ParseFtn := True;
  End;


Procedure MakeSysopUser(Cfg: MKCfgObjPtr);
  {the account of the sysop, written the way mk writes a new caller (users.bbs, extusers.bbs, usersidx.bbs; the password hashed when the configuration says so)}
  Var
    Sec: SecType;
    D: String;

  Begin
  Config := Cfg;
  PwdModeFromConfig;
  User.Init;
  User.SetUserBbsType(1);
  User.SetUserName(SysopName);
  User.SetUserCity('');
  User.SetUserPwd(SysopPwd);
  Sec.Level := 110;
  Sec.Flags := -1;
  User.SetUserSec(Sec);
  User.SetUserLastDate('00-00-00');
  User.SetUserCredit(0);
  User.SetUserScrLength(23);
  User.SetUserPageTune(1);
  D := FormatDateTime('mm-dd-yy', Now);
  User.SetUserFirstDate(D);
  User.SetUserMore(True);
  User.SetUserScrnClr(True);
  User.SetUserMsgTemplate(1);
  User.SetUserFileTemplate(1);
  User.AddUser;
  User.Done;
  End;


Function JsonStr(S: String): String;
  Begin
  Result := StringReplace(StringReplace(S, '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]);
  End;


Const
  ExampleDir = '/bbs/ra';                   {the folder in mklisten.example.json}

Function ListenNeedsBbs(Const FN: String): Boolean;
  {the system's listener configuration is there, can be read, and still has the folder of the example}
  Var
    T: TStringList;
    i: Integer;
  Begin
  ListenNeedsBbs := False;
  If (FN = '') Or Not mfFileExists(FN) Then
    Exit;
  T := TStringList.Create;
  Try
    Try
      mfLoadList(T, FN);
    Except
      Exit;
    End;
    For i := 0 To T.Count - 1 Do
      If Pos('"' + ExampleDir + '"', T[i]) > 0 Then
        Begin
        ListenNeedsBbs := True;
        Exit;
        End;
  Finally
    T.Free;
  End;
  End;


Function UpdateListenConfig(Const FN, BbsDir: String): Boolean;
  {"/bbs/ra" in the ports, workdir and mailer of the listener configuration becomes the BBS folder; the old file is kept as FN.orig}
  Var
    T, Old: TStringList;
    i, N: Integer;
    NewDir: String;
  Begin
  UpdateListenConfig := False;
  NewDir := ExcludeTrailingPathDelimiter(BbsDir);
  T := TStringList.Create;
  Old := TStringList.Create;
  Try
    Try
      mfLoadList(T, FN);
      Old.Assign(T);
      N := 0;
      For i := 0 To T.Count - 1 Do
        If Pos('"' + ExampleDir + '"', T[i]) > 0 Then
          Begin
          Inc(N);
          T[i] := StringReplace(T[i], '"' + ExampleDir + '"', '"' + JsonStr(NewDir) + '"', [rfReplaceAll]);
          End;
      If N = 0 Then
        Exit;
      mfSaveList(Old, FN + '.orig');
      mfSaveList(T, FN);
      UpdateListenConfig := True;
    Except
      UpdateListenConfig := False;
    End;
  Finally
    T.Free;
    Old.Free;
  End;
  End;


Procedure MakeListenFile(Dir: String);
  Var
    MkPath, P: String;
    T: TStringList;

  Begin
  MkPath := ExeDir + spExeName('mk');
  If Not mfFileExists(MkPath) Then
    Begin
    MkPath := ExeSearch(spExeName('mk'), GetEnvironmentVariable('PATH'));
    If MkPath = '' Then
      MkPath := '/usr/bin/mk';
    End;
  MakeDir(Dir + 'logs/');
  MakeDir(Dir + 'run/');
  MonPwd := MadeUpPassword(12);
  T := TStringList.Create;
  Try
    T.Add('{');
    T.Add('  "_note": "made by mksetup: check it with   mklisten -c ' + JsonStr(Dir) + 'mklisten.json -t   start it with   mklisten -c ' + JsonStr(Dir) + 'mklisten.json   (MKLISTEN.md)",');
    T.Add('  "mk": "' + JsonStr(MkPath) + '",');
    T.Add('  "logfile": "' + JsonStr(Dir + 'logs/mklisten.log') + '",');
    T.Add('  "rundir": "' + JsonStr(Dir + 'run') + '",');
    T.Add('  "workdir": "' + JsonStr(ExcludeTrailingPathDelimiter(Dir)) + '",');
    T.Add('  "nodes": "1-4",');
    T.Add('  "localnode": 9,');
    T.Add('  "ports": [');
    T.Add('    { "port": 2323, "type": "telnet", "baud": 38400, "charset": "auto", "config": "' + JsonStr(ExcludeTrailingPathDelimiter(Dir)) + '" },');
    T.Add('    { "_note": "the sysop monitor: telnet to 127.0.0.1:2330 (from elsewhere through ssh -L 2330:127.0.0.1:2330); the password is kept as a sha1 hash",');
    T.Add('      "port": 2330, "type": "sysop", "bind": "127.0.0.1", "password": "sha1:' + LowerCase(SHA1Print(SHA1String(MonPwd))) + '", "config": "' + JsonStr(ExcludeTrailingPathDelimiter(Dir)) + '" }');
    T.Add('  ]');
    T.Add('}');
    P := Dir + 'mklisten.json';
    mfSaveList(T, P);
  Finally
    T.Free;
  End;
  mfFpChmod(PChar(P), &600);
  End;


{------------------------------------------------------------ the main work}

Const
  LuaFiles: Array[0..3] Of String = ('wordguess.lua', 'wordguess-guesses.txt', 'wordguess-answers.txt', 'wordguess-NOTICE.txt');
  CfgFiles: Array[0..3] Of String = ('config.mk', 'messages.mk', 'files.mk', 'bbsconfig.json');
  SubDirs: Array[0..4] Of String = ('node1/', 'mail/', 'attach/', 'sem/', 'nodelist/');
  DataFiles: Array[0..6] Of String = ('users.bbs', 'extusers.bbs', 'usersidx.bbs', 'useron.bbs', 'timelog.bbs', 'exitinfo.bbs', 'lastread.bbs');

Var
  i: Integer;
  A: String;
  Cfg: MKCfgObjPtr;
  Sec: SecType;
  Msg: AbsMsgPtr;
  Id, Found, LangSrc, MenuLc, GameSrc, LuaSrc, BasSrc, MsgDir, MenuDir, TxtDir, FileDir, GamesDir: String;
  Names: Array[1..2] Of String;
  MailerCfg: MailerCfgType;
  SR: TSearchRec;

Begin
Dir := '';
BbsName := '';
SysopName := '';
Lang := '';
ShareDir := '';
Yes := False;
MakeUser := False;
GivenUser := False;
MakeListen := True;
UpdateSys := False;
SysopPwd := '';
MonPwd := '';
FtnText := '';
HasFtn := False;
{$IFDEF UNIX}SysListen := '/etc/mkbbs/mklisten.json';{$ELSE}SysListen := 'none';{$ENDIF}
ExeDir := ExtractFilePath(mfExpand(ParamStr(0)));
i := 1;
While i <= ParamCount Do
  Begin
  A := ParamStr(i);
  If A = '-y' Then
    Yes := True
  Else If A = '-u' Then
    Begin
    MakeUser := True;
    GivenUser := True;
    End
  Else If A = '-N' Then
    MakeListen := False
  Else If (A = '-d') Or (A = '-n') Or (A = '-s') Or (A = '-l') Or (A = '-L') Or (A = '-p') Or (A = '-a') Or (A = '-c') Then
    Begin
    Inc(i);
    If i > ParamCount Then
      Die(1, A + ' needs a value');
    If A = '-d' Then Dir := ParamStr(i)
    Else If A = '-n' Then BbsName := ParamStr(i)
    Else If A = '-s' Then SysopName := ParamStr(i)
    Else If A = '-l' Then Lang := LowerCase(ParamStr(i))
    Else If A = '-a' Then FtnText := ParamStr(i)
    Else If A = '-c' Then SysListen := ParamStr(i)
    Else If A = '-p' Then
      Begin
      SysopPwd := ParamStr(i);
      MakeUser := True;
      GivenUser := True;
      End
    Else ShareDir := ParamStr(i);
    End
  Else
    Begin
    WriteLn('usage: mksetup [-d dir] [-n "BBS name"] [-s "Sysop name"] [-l american|english] [-L language dir] [-a ftn address] [-c mklisten.json] [-u] [-p password] [-N] [-y]');
    Halt(1);
    End;
  Inc(i);
  End;
If Not Yes Then
  Begin
  WriteLn('mksetup makes a new BBS: a folder, a configuration, a menu and a few screens that mk can run with.');
  WriteLn;
  If Dir = '' Then Dir := Ask('BBS folder', '/opt/bbs');
  If BbsName = '' Then BbsName := Ask('Name of the BBS', 'My BBS');
  If SysopName = '' Then SysopName := Ask('Name of the sysop', 'Sysop');
  If Lang = '' Then Lang := Ask('Language (american or english)', 'american');
  If Not GivenUser Then
    MakeUser := UpperCase(Copy(Ask('Make the account of the sysop now (y/n)', 'n'), 1, 1)) = 'Y';
  If MakeUser And (SysopPwd = '') Then
    SysopPwd := Ask('Password of the sysop (Enter = make one up)', '');
  If FtnText = '' Then
    Begin
    WriteLn('Is this system a node of a FidoNet style network (FTN)?  With an address like 1:2/3 the mailer is set up for you.');
    FtnText := Ask('FTN address (zone:net/node, Enter = none)', '');
    End;
  If (LowerCase(SysListen) <> 'none') And ListenNeedsBbs(SysListen) Then
    UpdateSys := UpperCase(Copy(Ask('Use this BBS in ' + SysListen + ' (it still has ' + ExampleDir + ') (y/n)', 'y'), 1, 1)) = 'Y';
  If MakeListen Then
    MakeListen := UpperCase(Copy(Ask('Make mklisten.json, the listener configuration (y/n)', 'y'), 1, 1)) = 'Y';
  End;
If FtnText <> '' Then
  Begin
  If Not ParseFtn(FtnText, FtnAddr, FtnDomain) Then
    Die(1, 'the FTN address "' + FtnText + '" is not zone:net/node (for example 1:2/3, or 1:2/3.4@fidonet)');
  HasFtn := True;
  If FtnDomain = '' Then
    FtnDomain := 'fidonet';
  End;
If MakeUser And (SysopPwd = '') Then
  Begin
  SysopPwd := MadeUpPassword(10);
  Say('(no password given: one is made up)');
  End;
If MakeUser And ((Length(SysopPwd) < 4) Or (Length(SysopPwd) > 15)) Then
  Die(1, 'the password of the sysop is 4 to 15 characters');
If Dir = '' Then Dir := '/opt/bbs';
If BbsName = '' Then BbsName := 'My BBS';
If SysopName = '' Then SysopName := 'Sysop';
If Lang = '' Then Lang := 'american';
If (Lang <> 'american') And (Lang <> 'english') Then
  Die(1, 'the language is american or english');
Dir := Slash(mfExpand(Dir));
If Length(Dir) + Length('files/area01/') > 50 Then
  Die(1, 'the folder name is too long: the configuration holds the path of a file area in 50 characters (' + Dir + 'files/area01/ is ' + IntToStr(Length(Dir) + 13) + ')');
If Length(Dir) + Length('nodelist/') > 60 Then
  Die(1, 'the folder name is too long: the configuration holds the other paths in 60 characters');
{ a folder that has a configuration is never touched }
For i := 0 To 3 Do
  If mfFileExists(Dir + CfgFiles[i]) Then
    Die(2, Dir + CfgFiles[i] + ' is there: ' + Dir + ' has a configuration already (mksetup only makes a new BBS)');
{ the language file and the sample game: found before anything is made }
LangSrc := FindShare('lang', UpperCase(Lang) + '.lc');
If LangSrc = '' Then
  LangSrc := FindShare('lang', UpperCase(Lang) + '.LC');
If LangSrc = '' Then
  Die(1, 'the language file ' + UpperCase(Lang) + '.lc was not found: looked in the folder given by -L, in ' + ExeDir + '../lang, ' + ExeDir + '../share/mkbbs/lang, /usr/local/share/mkbbs/lang, /usr/share/mkbbs/lang and ' + ExeDir + 'lang (a source tree: make lang)');
MenuLc := FindShare('lang', 'MKMENU.lc');
If MenuLc = '' Then
  MenuLc := FindShare('lang', 'MKMENU.LC');
GameSrc := FindShare('games', 'cowsandbulls.pas');
LuaSrc := FindShare('games', 'wordguess.lua');
BasSrc := FindShare('games', 'doctor.bas');
MsgDir := Dir + 'msgs/';
MenuDir := Dir + 'menus/';
TxtDir := Dir + 'txtfiles/';
FileDir := Dir + 'files/area01/';
GamesDir := Dir + 'games/';
Say('Making the BBS in ' + Dir);
MakeDir(Dir);
MakeDir(MsgDir);
MakeDir(MenuDir);
MakeDir(TxtDir);
MakeDir(FileDir);
MakeDir(GamesDir);
For i := 0 To 4 Do
  MakeDir(Dir + SubDirs[i]);
{ the language files: the prompts of mk, the texts of mkmenu }
CopyFile_(LangSrc, Dir + Lang + '.lc');
If MenuLc <> '' Then
  CopyFile_(MenuLc, Dir + 'mkmenu.lc')
Else
  Say('  (no MKMENU.lc found: mkmenu will say so; make lang)');
{ the configuration }
Cfg := New(MKCfgObjPtr, Init);
Cfg^.SetBbsType(1);
Cfg^.Allocate;
Cfg^.SetBbsPath(Dir);
Cfg^.CfgInfo^.SaveDir := Dir;
SetCfgDefaults(Cfg^);
SetMsgDefaults(Cfg^);
SetEchoDefaults(Cfg^);
SetFileDefaults(Cfg^);
Cfg^.SetBbsName(BbsName);
Cfg^.SetBbsLoc('');
Cfg^.SetBbsPhone('');
Cfg^.SetBbsId(BbsId_(BbsName));
Cfg^.SetSysopName(SysopName);
Cfg^.SetOrigStr(1, BbsName);
Cfg^.SetMsgPath(1, MsgDir);
Cfg^.SetTxtPath(1, TxtDir);
Cfg^.SetMnuPath(1, MenuDir);
Cfg^.SetNetPath(Dir + 'mail/');
Cfg^.SetTempPath(Dir + 'tmp/');
MakeDir(Dir + 'tmp/');
Cfg^.SetNodeListPath(Dir + 'nodelist/');
Cfg^.SetAttachPath(Dir + 'attach/');
Cfg^.SetSemaphorePath(Dir + 'sem/');
Cfg^.SetLogFileName(Dir + 'mk.log');
Cfg^.SetEchoLog(Dir + 'echotoss.log');
If Lang = 'american' Then
  Cfg^.SetLangName(1, 'American')
Else
  Cfg^.SetLangName(1, 'English');
Cfg^.SetLangFile(1, Lang);
Sec.Level := 10;
Sec.Flags := 0;
Cfg^.SetNewUserSec(Sec);
Cfg^.SetPageMsgArea(2);
{ no DOS packers: zip and unzip }
For i := 1 To 10 Do
  Cfg^.SetPackAvail(i, False);
Cfg^.SetPackAvail(2, True);
Cfg^.SetPackCmdLine(2, 'zip -q -j');
Cfg^.SetUnPackCmdLine(2, 'unzip -o -q');
{ the two message areas: Merlin bases, local only; nothing is purged by age }
Names[1] := 'General Messages';
Names[2] := 'Comments to the Sysop';
For i := 1 To 2 Do
  Begin
  Cfg^.SetMsgName(i, Names[i]);
  If i = 1 Then
    Begin
    Cfg^.SetMsgShortName(i, 'General');
    Cfg^.SetMsgFileId(i, 'gen.mer');
    End
  Else
    Begin
    Cfg^.SetMsgShortName(i, 'Sysop');
    Cfg^.SetMsgFileId(i, 'sys.mer');
    End;
  Cfg^.SetMsgBaseType(i, 'M');
  Cfg^.SetMsgPathNum(i, 1);
  Cfg^.SetMsgType(i, Normal);
  Cfg^.SetMsgDays(i, 0);
  Cfg^.SetMsgRcvdDays(i, 0);
  Cfg^.SetMsgsKept(i, 0);
  End;
{ the FTN address and the mailer }
If HasFtn Then
  Begin
  Cfg^.SetAddr(1, FtnAddr);
  Cfg^.GetMailer(MailerCfg);
  MailerCfg.Flags := MailerCfg.Flags Or mcEnabled Or mcListen Or mcTosser;
  MailerCfg.Domain := FtnDomain;
  Cfg^.SetMailer(MailerCfg);
  End;
{ the file area }
Cfg^.SetFileAreaName(1, 'Example Files');
Cfg^.SetFileShortName(1, 'Example');
Cfg^.SetFileAreaPath(1, FileDir);
Cfg^.Save;
If Cfg^.GetError <> 0 Then
  Die(1, 'the configuration (config.mk, messages.mk ...) could not be written to ' + Dir + ' (error ' + IntToStr(Cfg^.GetError) + '): check that the folder is writable by this user and the disk is not full');
Say('  configuration: ' + Dir + 'config.mk, messages.mk, files.mk ...');
{ the message bases }
For i := 1 To 2 Do
  Begin
  Id := Cfg^.GetMsgAreaId(i);
  Msg := Nil;
  If Not OpenOrCreateMsgArea(Msg, Id) Then
    Die(1, 'the message base ' + Id + ' could not be made');
  If CloseMsgArea(Msg) Then;
  End;
Say('  message areas: General Messages, Comments to the Sysop (Merlin bases in ' + MsgDir + ')');
{ the file area: one file and its list }
PutText(FileDir + 'readme.txt', 'This is an example file in an example file area.' + LineEnding + 'Delete it, or keep it as a first download to try.');
PutText(FileDir + 'files.bbs', 'readme.txt    An example file: a few lines of text, to try a download.');
Say('  file area: ' + FileDir + ' (readme.txt and files.bbs)');
{$IFDEF MKPASCAL}
{ the sample door (Pascal, menu command 170, key B) }
If GameSrc <> '' Then
  Begin
  CopyFile_(GameSrc, GamesDir + 'cowsandbulls.pas');
  Say('  sample door: ' + GamesDir + 'cowsandbulls.pas (menu key B)');
  End
Else
  Say('  (cowsandbulls.pas was not found: the B item of the menu will say so)');
{$ENDIF}
{$IFDEF MKLUA}
{ the sample Lua program and its word lists (menu command 177, key O) }
If LuaSrc <> '' Then
  Begin
  For i := 0 To 3 Do
    CopyFile_(ExtractFilePath(LuaSrc) + LuaFiles[i], GamesDir + LuaFiles[i]);
  Say('  sample Lua program: ' + GamesDir + 'wordguess.lua with its word lists (menu key O)');
  End
Else
  Say('  (wordguess.lua was not found: the O item of the menu will say so)');
{$ENDIF}
{$IFDEF MKBASIC}
{ the sample BASIC program (menu command 169, key K) }
If BasSrc <> '' Then
  Begin
  CopyFile_(BasSrc, GamesDir + 'doctor.bas');
  Say('  sample BASIC program: ' + GamesDir + 'doctor.bas (menu key K)');
  End
Else
  Say('  (doctor.bas was not found: the K item of the menu will say so)');
{$ENDIF}
{ the menu and the screens }
WriteTopMenu(MenuDir);
Say('  menu: ' + MenuDir + 'top.mnu');
PutText(TxtDir + 'welcome.asc', LineEnding + 'Welcome to ' + BbsName);
PutText(TxtDir + 'goodbye.asc', LineEnding + 'Thank you for visiting ' + BbsName);
PutText(TxtDir + 'newuser1.asc', LineEnding + 'Welcome, new caller.');
Say('  screens: welcome, goodbye, newuser1 in ' + TxtDir);
{ the data files of the callers, empty: mk looks for them in the BBS folder first and makes a missing one in the folder it was started in }
For i := 0 To 6 Do
  PutText(Dir + DataFiles[i], '');
{ the questionnaire every new caller goes through (a script; it only has to be there) and the time and download limits of each security level }
PutText(Dir + 'newuser.q-a', 'Display "|Thank you for registering.||"');
PutText(Dir + 'limits.ctl', '; security level, minutes a day, download limit in K (for every speed)' + LineEnding + '5 30 0' + LineEnding + '10 60 5000' + LineEnding + '50 120 20000' + LineEnding + '100 240 99999');
Say('  newuser.q-a (the questionnaire of a new caller) and limits.ctl (time and download limits for the levels)');
If MakeUser Then
  Begin
  MakeSysopUser(Cfg);
  Say('  account of the sysop: ' + SysopName + ' (security level 110)');
  End;
If MakeListen Then
  Begin
  MakeListenFile(Dir);
  Say('  listener configuration: ' + Dir + 'mklisten.json (telnet 2323, sysop monitor 127.0.0.1:2330)');
  End;
Cfg^.Done;
WriteLn;
If MakeUser Then
  Say('Sysop account:  ' + SysopName + '  password  ' + SysopPwd + '   (shown only now)');
If MakeListen Then
  Say('Sysop monitor:  telnet 127.0.0.1 2330   password  ' + MonPwd + '   (shown only now; mklisten.json holds a hash)');
If MakeUser Or MakeListen Then
  WriteLn;
If (LowerCase(SysListen) <> 'none') And ListenNeedsBbs(SysListen) And (Yes Or UpdateSys) Then
  Begin
  If UpdateListenConfig(SysListen, Dir) Then
    Begin
    Say('Listener:       ' + SysListen + ' now uses ' + ExcludeTrailingPathDelimiter(Dir) + ' (the old file is ' + SysListen + '.orig).')
    End
  Else
    Begin
    Say('Listener:       ' + SysListen + ' could not be changed (it needs the right to write it, for example root).  The same by hand:');
    Say('                  sed -i.orig ''s|"' + ExampleDir + '"|"' + ExcludeTrailingPathDelimiter(Dir) + '"|g'' ' + SysListen);
    End;
  WriteLn;
  End;
If HasFtn Then
  Begin
  Say('FTN address:    ' + IntToStr(FtnAddr.Zone) + ':' + IntToStr(FtnAddr.Net) + '/' + IntToStr(FtnAddr.Node) + Copy('.' + IntToStr(FtnAddr.Point), 1, 12 * Ord(FtnAddr.Point <> 0)) +
    '@' + FtnDomain + ', the mailer is on (port 24554) and the tosser too.');
  Say('                 Add the systems you call or that call you with mkconfig (EchoMail > Mailer Links), then mklisten starts the mailer.');
  WriteLn;
  End;
Say('Done.  Try it:   MK=' + ExcludeTrailingPathDelimiter(Dir) + ' mk -L');
Say('Change it:       MK=' + ExcludeTrailingPathDelimiter(Dir) + ' mkconfig | mkmenu | mkdraw | mkusered');
If MakeListen Then
  Say('Let callers in:  mklisten -c ' + Dir + 'mklisten.json -t   then without -t');
End.
