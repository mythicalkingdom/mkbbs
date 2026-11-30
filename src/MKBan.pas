{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKBan;

{$mode objfpc}{$H+}

{
     mkban: the ban lists.  banip.lst keeps addresses and nets that mklisten turns away before a node is used; banname.lst keeps names that mk does not let log on or register.
     The format of the lists is in MKBanList.pas and BANS.md.

       mkban [-l mklisten.json] [-f file] [-c config dir] ip   add ADDRESS|NET [-d DAYS | -u DATE] [reason ...]
       mkban ... ip   del ADDRESS|NET        mkban ... ip   list        mkban ... ip   check ADDRESS        mkban ... ip   purge
       mkban ... name add PATTERN [-d DAYS | -u DATE] [reason ...]      del PATTERN | list | check NAME | purge

         -l FILE   the mklisten configuration (default /etc/mkbbs/mklisten.json): the address list is its "banlist", else banip.lst in its folder
         -f FILE   the list file itself (instead of the one the configuration names)
         -c DIR    the BBS configuration (for the names; MK is used when it is not given): banname.lst is in the BBS folder
         -d DAYS   the entry ends after this many days;  -u DATE   it holds until the end of that day (2027-01-31) or a time of it (2027-01-31T18:30)
     check says what bans the address or name and exits 0 when it is banned, 1 when it is not.  The address list is read by mklisten when the file changes (no restart).
}

Uses SysUtils, Classes, BaseUnix, Unix, DateUtils,
  MKGlobT, MKCfgAbs, MKRCfgMK, MKCfgNew, MKRCfgRA, MKCfgQB, MKCfgSB, MKNet, MKBanList;

Var
  CfgFile, ListFile, ConfDir, Kind, Cmd: String;
  Args: TStringList;


Procedure Die(Code: Integer; S: String);
  Begin
  WriteLn(StdErr, 'mkban: ', S);
  Halt(Code);
  End;


Procedure Usage;
  Begin
  WriteLn('usage: mkban [-l mklisten.json] [-f file] [-c config dir] ip|name add PATTERN [-d DAYS | -u DATE] [reason ...] | del PATTERN | list | check ADDRESS-or-NAME | purge');
  Halt(1);
  End;


Function NameFile: String;
  Var
    BbsType: Word;
    Argv: TStringList;
    PArgv, EnvP: Array Of PChar;
    EnvS: Array Of String;
    i, k: Integer;

  Begin
  If (ConfDir <> '') And (GetEnvironmentVariable('MK') <> ConfDir) Then
    Begin
    Argv := TStringList.Create;
    Argv.Add(ParamStr(0));
    i := 1;
    While i <= ParamCount Do
      Begin
      If ParamStr(i) = '-c' Then
        Inc(i)
      Else
        Argv.Add(ParamStr(i));
      Inc(i);
      End;
    SetLength(PArgv, Argv.Count + 1);
    For i := 0 To Argv.Count - 1 Do
      PArgv[i] := PChar(Argv[i]);
    PArgv[Argv.Count] := Nil;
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
    Die(1, 'cannot start again with MK set');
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
    Die(1, 'No configuration: set MK (or RA, QUICK, SBBS) or give -c DIR (the BBS configuration)');
  Config^.Load;
  If Config^.GetError <> 0 Then
    Die(1, IntToStr(Config^.GetError) + ': Error loading config files');
  Result := Config^.FindBbsFile('banname.lst') + 'banname.lst';
  End;


Procedure Show(Const E: TBanEntry);
  Begin
  Write(BanLine(E));
  If Not BanActive(E) Then
    Write('   (over)');
  WriteLn;
  End;


Var
  i, k, Days: Integer;
  Idx: LongInt;
  A, S, Pattern, Reason, Err, FileName: String;
  UntilT: Int64;
  L: TBanList;
  IsIp: Boolean;

Begin
CfgFile := '/etc/mkbbs/mklisten.json';
ListFile := '';
ConfDir := '';
Args := TStringList.Create;
i := 1;
While i <= ParamCount Do
  Begin
  A := ParamStr(i);
  If (A = '-l') Or (A = '-f') Or (A = '-c') Then
    Begin
    Inc(i);
    If i > ParamCount Then
      Usage;
    If A = '-l' Then CfgFile := ExpandFileName(ParamStr(i))
    Else If A = '-f' Then ListFile := ExpandFileName(ParamStr(i))
    Else ConfDir := ExpandFileName(ParamStr(i));
    End
  Else
    Args.Add(A);
  Inc(i);
  End;
If Args.Count < 2 Then
  Usage;
Kind := LowerCase(Args[0]);
Cmd := LowerCase(Args[1]);
If (Kind <> 'ip') And (Kind <> 'name') Then
  Usage;
IsIp := Kind = 'ip';
If ListFile <> '' Then
  FileName := ListFile
Else If IsIp Then
  FileName := BanFileOfConfig(CfgFile)
Else
  FileName := NameFile;
If Cmd = 'list' Then
  Begin
  BanLoad(FileName, L);
  If Length(L) = 0 Then
    WriteLn('no entries in ', FileName)
  Else
    For k := 0 To High(L) Do
      Show(L[k]);
  End
Else If Cmd = 'purge' Then
  Begin
  k := BanPurge(FileName);
  WriteLn(k, ' entries that were over taken out of ', FileName);
  End
Else If Cmd = 'check' Then
  Begin
  If Args.Count < 3 Then
    Usage;
  BanLoad(FileName, L);
  If IsIp Then
    Begin
    S := NetNormalise(Args[2]);
    If NetFamily(S) = 0 Then
      Die(1, Args[2] + ' is not an address');
    End
  Else
    S := Args[2];
  If (IsIp And BanFindIp(L, S, Idx)) Or ((Not IsIp) And BanFindName(L, S, Idx)) Then
    Begin
    Write(S, ' is banned by: ');
    Show(L[Idx]);
    Halt(0);
    End;
  WriteLn(S, ' is not banned');
  Halt(1);
  End
Else If Cmd = 'del' Then
  Begin
  If Args.Count < 3 Then
    Usage;
  k := BanRemove(FileName, Args[2]);
  WriteLn(k, ' entries taken out of ', FileName);
  If k = 0 Then
    Halt(1);
  End
Else If Cmd = 'add' Then
  Begin
  If Args.Count < 3 Then
    Usage;
  Pattern := Args[2];
  UntilT := 0;
  Reason := '';
  k := 3;
  While k < Args.Count Do
    Begin
    If (Args[k] = '-d') And (Reason = '') Then
      Begin
      Inc(k);
      If k >= Args.Count Then
        Usage;
      Days := StrToIntDef(Args[k], 0);
      If Days <= 0 Then
        Die(1, '-d needs a number of days');
      UntilT := DateTimeToUnix(Now, False) + Int64(Days) * 86400;
      End
    Else If (Args[k] = '-u') And (Reason = '') Then
      Begin
      Inc(k);
      If (k >= Args.Count) Or Not BanParseUntil(Args[k], UntilT) Then
        Die(1, '-u needs a date like 2027-01-31 or 2027-01-31T18:30');
      End
    Else
      Begin
      If Reason <> '' Then
        Reason := Reason + ' ';
      Reason := Reason + Args[k];
      End;
    Inc(k);
    End;
  If IsIp Then
    Begin
    S := Copy(Pattern, 1, Pos('/', Pattern + '/') - 1);
    If (NetFamily(S) = 0) Or ((Pos('/', Pattern) > 0) And Not NetMatch(S, Pattern)) Then
      Die(1, '"' + Pattern + '" is not an address or a net (203.0.113.7, 203.0.113.0/24, 2001:db8::/32)');
    If Pos('/', Pattern) = 0 Then
      Pattern := NetNormalise(Pattern);
    End
  Else If Trim(Pattern) = '' Then
    Die(1, 'a name or a pattern is needed');
  If Not BanAdd(FileName, Pattern, UntilT, Reason, Err) Then
    Die(1, 'cannot write ' + FileName + ': ' + Err);
  WriteLn('banned ', Pattern, Copy(' until ' + BanUntilText(UntilT), 1, 40 * Ord(UntilT <> 0)), ' (', FileName, ')');
  End
Else
  Usage;
End.
