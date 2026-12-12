{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKListen;

{$MODE OBJFPC}
{$H+}
{$WARN SYMBOL_DEPRECATED OFF}

(*
     mklisten - accepts callers on TCP ports and starts one "mk" per caller.

        mklisten [-f] [-d] [-t] [-c configfile]

          -c file   JSON configuration (default /etc/mkbbs/mklisten.json)
          -f        stay in the foreground and also log to the terminal (default)
          -d        become a daemon (fork, setsid, stdio to /dev/null)
          -t        check the configuration and exit

     The caller's connection becomes standard input and output of mk, which is
     started as

        mk -N<node> -S<type> [-B<baud>] [-H] -A<address> [extra words from "args"]

     with the environment of the listener plus the "env" lines of the port (the
     BBS configuration directory is "config", i.e. env MK=...).  One process per
     caller: nothing is shared between callers except the files on disk.

     Configuration file: one JSON object (no comments; keys starting with "_"
     are ignored, handy for notes).  Top level keys are global, "ports" is a list
     of port objects that start from the global "nodes" and "maxperip":

        {
          "mk":       "/usr/local/bin/mk",     program to start (a name without a
                                               slash is looked up in PATH)
          "user":     "mkbbs",                 drop to this user after binding
          "group":    "mkbbs",                 ... and this group
          "logfile":  "/var/log/mkbbs/listen.log",
          "pidfile":  "/var/run/mklisten.pid",
          "workdir":  "/bbs",                  current directory of mk
          "localnode": 9,                      node number for the L key of mkmon (mk -L; not one of the
                                               nodes of a port; 0 or left out: no L key)
          "scriptnodes": "101-108",             node numbers of the scripts (mk -x, the hooks and events of EXTENSIONS.md); not the
                                               nodes of a port; left out: 101-108 (the same as MKSCRIPTNODES for mk)
          "nodes":    "1-8",                   node numbers handed out (N, "N-M" or [N, M])
          "maxperip": 3,                       callers per address on a port (0 = any)
          "busy":     "All lines are busy.",   sent when no node is free
          "ports": [
            { "port": 2323,                    required
              "type": "telnet",                "telnet" | "raw" | "ws" | "qwk" (telnet, mk -Q)
              "qwk": true,                     any type: the callers get the QWK login (mk -Q)
              "baud": 2400,                    emulated speed, 0 = full speed
              "bind": "::",                    address to listen on: "::" (default) = IPv4 and IPv6 on one socket (IPv4 only when the system has no IPv6),
                                               "0.0.0.0" = IPv4 only, or one address: "127.0.0.1", "::1", "2001:db8::7"
              "nodes": "1-4",                  nodes for this port
              "maxperip": 2,
              "config": "/bbs/mk",             same as "env": {"MK": "/bbs/mk"}
              "env":  { "NAME": "value" },     more environment
              "charset": "auto",               text for the caller: "auto" (CP437 DOS characters as UTF-8
                                               for terminals that show UTF-8: by the Telnet terminal
                                               type; web sockets are UTF-8; a caller whose type says
                                               nothing is asked with ESC[6n after a test character), "cp437" (as sent) or "utf8"
              "args": ["-L", "-X"],            extra words for the command line
              "proxy": true }                  PROXY header from stunnel comes
                                               first; needs "bind": "127.0.0.1"
          ]
        }

     "stype" is accepted for "type" (the name the JavaScript BBS used).

     QWK port: "type": "qwk" (or "qwk": true on a telnet, raw or ws port) starts mk with -Q: the login for QWK
     network systems and scripts (Login:, Password:, then QWK: with D, U, B, Q; see MKQwkLog).  Only users with the
     QWK Node flag come in, the other ports are not affected.

          { "port": 2327, "type": "qwk", "config": "/bbs/mk" }

     Sysop monitor: a port of "type": "sysop" is not a caller.  Whoever connects
     (Telnet, localhost only: use ssh port forwarding to reach it from outside)
     gets mkmon, which asks for the "password" of the port, shows the nodes
     with their user, activity, address and start time and lets the sysop watch,
     type into, disconnect or give or take time from
     (snoop) a node.  "mkmon" names the program (default: next to mk).

          { "port": 2330, "type": "sysop", "bind": "127.0.0.1",
            "password": "secret", "config": "/bbs/mk" }

     "password" is the text itself, or "sha1:" and the lower case hex digest of
     it.  To let mkmon see the nodes, the listener keeps a directory "rundir"
     (default /tmp/mklisten-<uid>, mode 0700) with node<N>.info (written here)
     and node<N>.snoop (the Unix socket mk opens; environment MKRUN tells mk).

     Local BBS from the monitor: with "localnode" set, the L key in mkmon runs
     "mk -L -N<localnode>" on the sysop's connection (a pseudo terminal; mk asks
     for its login as usual) and returns to the node list when mk ends.  Give it
     a node number that is not one of the nodes of any port (mklisten refuses to
     start otherwise) and put it at the top level, next to "nodes":

          { "mk": "/usr/local/bin/mk", "nodes": "1-8", "localnode": 9, ... }

     0 or no "localnode": no L key.  The path of mk is handed to mkmon in the
     environment (MKMON_MK, and MKMON_NODE for the node number).

     TLS (telnets, wss): let stunnel terminate it and connect to a local port of
     this program, with "protocol = proxy" in the stunnel service and
     "bind": "127.0.0.1" / "proxy": true on the port, e.g.

        stunnel:   [mkbbs-wss]  accept = 443  connect = 127.0.0.1:2325
                                cert = ...  key = ...  protocol = proxy
        mklisten:  { "port": 2325, "type": "ws", "bind": "127.0.0.1", "proxy": true }

     Mailer: the binkp mailer (mkbink, a separate project) can be run and watched by the listener.  Its
     settings are made from the BBS configuration (Mailer, Mailer Links, EchoMail Options in mkconfig) by
     mkbinkcfg, so there is nothing else to set up:

          "mailer": { "config": "/bbs/ra",             the BBS configuration directory (as "config" of a port)
                      "mkbink": "/usr/local/bin/mkbink",       (default: next to mk)
                      "mkbinkcfg": "/usr/local/bin/mkbinkcfg", (default: next to mk)
                      "settings": "/bbs/ra/mkbink.conf",       (default: mkbink.conf in "config")
                      "logfile": "/var/log/mkbbs/mkbink.log",  (default: the listener's log)
                      "mktoss": "/usr/local/bin/mktoss",       (default: next to mk)
                      "scan": 300,                     seconds between runs of "mktoss -s" (messages the BBS wrote are
                                                       packed and given to the mailer); 0 = never.  mktoss does
                                                       nothing unless the tosser is switched on (Mailer > Tosser)
                      "interval": 30,                  seconds between looks for a changed configuration
                      "restart": 5 }                   seconds before a mailer that died is started again
                                                       (doubled while it keeps dying, at most 300)

     The listener runs mkbinkcfg at the start and whenever config.mk, echocfg.mk, mailer.mk or bbsconfig.json changed (or
     SIGHUP arrives).  When the mailer is switched on in the configuration it starts mkbink (run -f settings);
     when the settings changed it sends mkbink SIGHUP (it reads them again, no call is cut off); when the
     mailer is switched off, or the listener stops, mkbink is stopped.  A mailer that dies is started again.
     mkbink is started with MK = the BBS configuration in its environment, so the command it runs after mail
     arrives (mkbinkcfg makes it "mktoss" when Mailer > Tosser is on) finds the configuration.
     Whatever happens to the listener (even SIGKILL) takes mkbink with it.

     Events: the events of the BBS configuration (mkconfig: Events; Config.Mk and Events.Mk, see EVENTS-PLAN.md) are run
     by the listener at their times: a command, or POLL / HOLD / FREE of the mailer's links, and when the errorlevel of
     an event is not 0 the script events.sh of the BBS directory (arguments: errorlevel, event number, result of the
     action).  An exclusive event keeps new callers out (they get "closed"), waits for the callers to leave (a forced
     one disconnects them) and runs alone.  A caller who logs on before it is told how long the BBS is open: mk is started with
     -T<minutes to the next exclusive event> and the call ends then (at most 24 hours ahead); with "lead" new callers are
     refused that many minutes earlier.  What the listener remembers goes to events.run in the BBS directory.

          "events": { "config": "/bbs/ra",               the BBS configuration directory (default: the mailer's)
                      "mkevents": "/usr/local/bin/mkevents",   (default: next to mk)
                      "parallel": 4,                     events that may run at once (default 4)
                      "interval": 30,                    seconds between looks for a changed configuration
                      "lead": 10,                        minutes before an exclusive event when new callers are refused
                      "warn": 5,                         a forced exclusive event gives the callers this many minutes (default 0: at once)
                      "closed": "Closed for maintenance." }   shown to a caller refused for an exclusive event

     SIGTERM / SIGINT stop the listener (and the mailer); callers already connected keep running.
     SIGHUP makes the mailer read its settings again.
*)

Uses
  {$IFDEF UNIX}BaseUnix, Users, {$ENDIF}MKFile, MKFdIO, MKSock, MKSpawn, MKProc, MKSignal, MKPlat, SysUtils, Classes, DateUtils, fpjson, jsonparser, MKEvent, MKProxy, MKTls, MKNet, MKSdNotify, MKBanList;


Type
  TPort = Record
    Port: Word;
    SType: String;
    Baud: LongInt;
    Bind: String;
    First, Last: Integer;
    MaxPerIp: Integer;
    Env: TStringList;
    Args: String;
    Proxy: Boolean;
    Label_: String;                    {what the port is for, in the statistics (default: its type)}
    Tls: Boolean;                      {native TLS: mk does the handshake (-Y) with the certificate and key of the "tls" section}
    Charset: String;                   {auto, cp437 or utf8}
    Sysop: Boolean;
    Api: Boolean;                      {the JSON API (mkapi): one process for each request, no node}
    Insecure: Boolean;                 {an api port that is not on loopback may go without TLS only with this}
    Password: String;
    Fd: LongInt;
    End;

  TChild = Record
    Pid: LongInt;
    Node: Integer;
    PortNo: Integer;
    Addr: String;
    Started: LongInt;
    End;

Const
  MaxEv = 30;

Type
  TEvDef = Record                      {one event: what mkevents prints, and what the daemon remembers}
    Defined: Boolean;
    Status, Minutes, Days, EL, Forced, Action, Flags, Late, LateMin, LateMax, Timeout: Integer;
    Cmd: String;
    MapFile: String;                   {a hub pass: the map file of the hub (mkevents)}
    Seen: Boolean;                     {LastDue is valid}
    LastDue: Int64;                    {local seconds: the last occurrence dealt with}
    LastRun: Int64;                    {UNIX time of the last start}
    LastResult: Integer;
    End;

  TEvJob = Record                      {an occurrence that waits to start}
    N: Integer;
    Due, Expires, Kicked, Warned: Int64;
    NotBefore: Int64;                  {a hub pass that failed waits until then (real time)}
    Attempt: Integer;                  {0 = the first try}
    Termed: Boolean;
    End;

  TEvRun = Record                      {a running event: its program (phase 1) or events.sh (phase 2)}
    N: Integer;
    Pid: LongInt;
    Phase: Integer;
    Started, Deadline, TermAt: Int64;
    Result: Integer;
    Attempt: Integer;
    End;


{$IFDEF UNIX}
Function c_setgroups(N: PtrUInt; List: Pointer): cInt; cdecl; external 'c' name 'setgroups';
{$ENDIF}


Var
  ReadingCfg: Boolean = False;         {true while the configuration file is read: Die names the file}
  CfgFile: String = {$IFDEF UNIX}'/etc/mkbbs/mklisten.json'{$ELSE}'mklisten.json'{$ENDIF};
  Foreground: Boolean = True;
  TestOnly: Boolean = False;
  MkPath: String = 'mk';
  MonPath: String = '';
  ApiPath: String = '';
  LocalNode: Integer = 0;              {node number of the local MK that the L key of mkmon runs, 0 = no L key}
  RunDir: String = '';
  ScriptFirst: Integer = 0;            {the node numbers of the scripts (mk -x), 0 = the default of mk (101-108)}
  ScriptLast: Integer = 0;
  RunUser, RunGroup: String;
  LogPath, PidPath, WorkDir: String;
  BusyMsg: String = 'Sorry, all lines are busy. Please try again later.';
  GFirst: Integer = 1;
  GLast: Integer = 8;
  GMaxPerIp: Integer = 0;
  GuardFails: Integer = 5;             {loginguard: failed log-ons from one address within GuardWindow seconds that block it (0 = off); on by default}
  GuardWindow: Integer = 600;
  GuardBlock: Integer = 3600;          {seconds the address stays blocked}
  GuardAllow: TStringList = Nil;       {addresses and nets (a.b.c.d/n) that are never counted or blocked: the machine itself by default}
  TlsCert, TlsKey: String;             {the "tls" section: the certificate chain and the key (PEM) for the ports with "tls": true}
  BanPath: String = '';                {the address ban list (banip.lst, BANS.md): read again when the file changes}
  BanMsg: String = 'Access from this address is not allowed.';
  BanEntries: TBanList;
  BanStamp: Int64 = -1;
  BanLastLook: LongInt = 0;
  GuardMsg: String = 'Too many failed log-ons from this address. Please try again later.';
  GuardIp: Array Of String;            {the failed log-ons: address, time}
  GuardAt: Array Of LongInt;
  BlockIp: Array Of String;            {the blocked addresses and until when}
  BlockTo: Array Of LongInt;
  Ports: Array Of TPort;
  Children: Array Of TChild;
  LogFd: LongInt = -1;
  Stopping: Boolean = False;
  { the mailer }
  MailerOn: Boolean = False;           {a "mailer" section is in the configuration}
  MailBink, MailCfgTool, MailConfig, MailSettings, MailLogPath, MailToss: String;
  MailScan: Integer = 0;               {seconds between runs of mktoss -s (scan and pack local mail), 0 = not}
  ScanPid: LongInt = 0;
  NextScan: LongInt = 0;
  MailInterval: Integer = 30;
  MailRestart: Integer = 5;
  MailLogFd: LongInt = -1;
  MailerPid: LongInt = 0;
  MailerStart: LongInt = 0;
  MailerRestartAt: LongInt = 0;
  MailerDelay: Integer = 0;
  MailerTermAt: LongInt = 0;           {SIGTERM sent at this time, 0 = not asked to stop}
  MailerWanted: Boolean = False;       {the configuration says the mailer is on}
  MailerNote: String = '';
  MailerSig: String = '#';
  NextSync: LongInt = 0;
  SyncNow: Boolean = True;             {SIGHUP, and the start}
  { the events }
  EvOn: Boolean = False;               {an "events" section is in the configuration}
  EvConfig, EvTool, EvBbsDir: String;
  EvParallel: Integer = 4;
  EvInterval: Integer = 30;
  EvWarn: Integer = 0;                 {minutes a caller still has when a forced exclusive event is waiting (0 = the callers are disconnected at once)}
  EvLead: Integer = 0;                 {minutes before an exclusive event: no new callers (0 = until it is due)}
  EvOffset: Int64 = 0;                 {added to the clock (tests: "clock")}
  EvClosedMsg: String = 'The BBS is closed for maintenance. Please try again later.';
  EvDefs: Array[1..MaxEv] Of TEvDef;
  EvQueue: Array Of TEvJob;
  EvRuns: Array Of TEvRun;
  EvLoaded: Boolean = False;
  EvLoadFailed: Boolean = False;
  EvLastSig: String = '#';
  EvNextLoad: Int64 = 0;
  EvStateDirty: Boolean = False;
  EvScriptWarned: Boolean = False;
  EvLastInfo: String = '';


Type
  TFdArr = Array Of LongInt;


Procedure Log(Msg: String);
  Var
    Line: String;

  Begin
  Line := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ' + Msg + #10;
  If LogFd >= 0 Then
    fdWrite(LogFd, @Line[1], Length(Line));
  If Foreground Then
    Write(Line);
  End;


Function PortFds: TFdArr;
  {the listening sockets: a program that is started must not hold them}
  Var
    i, N: Integer;

  Begin
  Result := Nil;
  SetLength(Result, Length(Ports));
  N := 0;
  For i := 0 To High(Ports) Do
    If Ports[i].Fd >= 0 Then
      Begin
      Result[N] := Ports[i].Fd;
      Inc(N);
      End;
  SetLength(Result, N);
  End;


Function EnvIs(Const Line, Prefix: String): Boolean;
  {the environment line starts with Prefix ('MK='): a name is case-insensitive on Windows}
  Begin
  {$IFDEF WINDOWS}
  Result := CompareText(Copy(Line, 1, Length(Prefix)), Prefix) = 0;
  {$ELSE}
  Result := Copy(Line, 1, Length(Prefix)) = Prefix;
  {$ENDIF}
  End;


Function HowEnded(Status: LongInt): String;
  Begin
  If Status >= 0 Then
    HowEnded := 'exit ' + IntToStr(Status)
  Else
    HowEnded := 'signal ' + IntToStr(-Status);
  End;


Function HasDir(Const Name: String): Boolean;
  {a program name with a folder in it (a bare name is looked for in PATH)}
  Begin
  {$IFDEF WINDOWS}
  HasDir := (Pos('/', Name) > 0) Or (Pos('\', Name) > 0) Or (Pos(':', Name) > 0);
  {$ELSE}
  HasDir := Pos('/', Name) > 0;
  {$ENDIF}
  End;


Var
  WdMs, LastBeat: Int64;                {the systemd watchdog interval and when the last heartbeat went (0: none yet)}


Procedure Beat;
  {the systemd watchdog heartbeat: at a third of the interval; called from the main loop and from the places that wait for a program, so a tool that takes its time does not look like a hang}
  Var
    Tick: Int64;

  Begin
  If WdMs <= 0 Then
    Exit;
  Tick := GetTickCount64;
  If Tick - LastBeat >= WdMs Div 3 Then
    Begin
    SdNotify('WATCHDOG=1');
    LastBeat := Tick;
    End;
  End;


Procedure Die(Msg: String);
  Begin
  If ReadingCfg And (Pos(CfgFile, Msg) = 0) Then          {a message about a setting says which file the setting is in}
    Msg := CfgFile + ': ' + Msg;
  WriteLn(StdErr, 'mklisten: ' + Msg);
  Halt(2);
  End;


Procedure ParseNodes(D: TJSONData; Var F, L: Integer; Where: String);
  {"nodes": 3   or   "nodes": "1-4"   or   "nodes": [1, 4]}
  Var
    S: String;
    p: Integer;

  Begin
  F := -1;
  L := -1;
  If D.JSONType = jtNumber Then
    Begin
    F := D.AsInteger;
    L := F;
    End
  Else If D.JSONType = jtString Then
    Begin
    S := D.AsString;
    p := Pos('-', S);
    If p = 0 Then
      Begin
      F := StrToIntDef(S, -1);
      L := F;
      End
    Else
      Begin
      F := StrToIntDef(Copy(S, 1, p - 1), -1);
      L := StrToIntDef(Copy(S, p + 1, 20), -1);
      End;
    End
  Else If (D.JSONType = jtArray) And (D.Count = 2) Then
    Begin
    F := D.Items[0].AsInteger;
    L := D.Items[1].AsInteger;
    End;
  If (F < 1) Or (L < F) Or (L > 255) Then
    Die(Where + ': "nodes" must be N, "N-M" or [N, M] within 1..255');
  End;


Function JStr(D: TJSONData; Where: String): String;
  Begin
  If D.JSONType <> jtString Then
    Die(Where + ' must be a string');
  JStr := D.AsString;
  End;


Function JInt(D: TJSONData; Where: String; Min, Max: LongInt): LongInt;
  Begin
  If D.JSONType <> jtNumber Then
    Die(Where + ' must be a number');
  JInt := D.AsInteger;
  If (JInt < Min) Or (JInt > Max) Then
    Die(Where + ' must be between ' + IntToStr(Min) + ' and ' + IntToStr(Max));
  End;


Function JBool(D: TJSONData; Where: String): Boolean;
  Begin
  If D.JSONType <> jtBoolean Then
    Die(Where + ' must be true or false');
  JBool := D.AsBoolean;
  End;


Procedure LoadPort(O: TJSONObject; Idx: Integer);
  Var
    P: TPort;
    i, j: Integer;
    Key, Where: String;
    V: TJSONData;
    E: TJSONObject;
    Qwk: Boolean;
    BindGiven: Boolean;

  Begin
  Qwk := False;
  Where := 'ports[' + IntToStr(Idx) + ']';
  P.Port := 0;
  P.SType := 'telnet';
  P.Baud := 0;
  P.Bind := '::';
  P.First := GFirst;
  P.Last := GLast;
  P.MaxPerIp := GMaxPerIp;
  P.Env := TStringList.Create;
  P.Args := '';
  P.Proxy := False;
  P.Tls := False;
  P.Label_ := '';
  P.Charset := 'auto';
  P.Sysop := False;
  P.Api := False;
  P.Insecure := False;
  BindGiven := False;
  P.Password := '';
  P.Fd := -1;
  For i := 0 To O.Count - 1 Do
    Begin
    Key := LowerCase(O.Names[i]);
    V := O.Items[i];
    If Key = 'port' Then
      P.Port := JInt(V, Where + '.port', 1, 65535)
    Else If (Key = 'type') Or (Key = 'stype') Then
      Begin
      P.SType := LowerCase(JStr(V, Where + '.type'));
      If P.SType = 'qwk' Then
        Begin
        Qwk := True;                   {a telnet port for QWK network systems and scripts: mk -Q}
        P.SType := 'telnet';
        End
      Else If P.SType = 'sysop' Then
        Begin
        P.Sysop := True;
        P.SType := 'telnet';
        End
      Else If P.SType = 'api' Then
        Begin
        P.Api := True;                   {HTTP and JSON, read only: mkapi}
        P.SType := 'api';
        End
      Else If (P.SType <> 'telnet') And (P.SType <> 'raw') And (P.SType <> 'ws') Then
        Die(Where + '.type must be "telnet", "raw", "ws", "qwk", "sysop" or "api" (TLS: "tls": true, or stunnel in front)');
      End
    Else If Key = 'qwk' Then
      Qwk := JBool(V, Where + '.qwk')
    Else If Key = 'baud' Then
      P.Baud := JInt(V, Where + '.baud', 0, 1000000)
    Else If Key = 'bind' Then
      Begin
      P.Bind := Trim(JStr(V, Where + '.bind'));
      If (P.Bind = '') Or (P.Bind = '*') Then
        P.Bind := '::';
      If (P.Bind <> '::') And (NetFamily(P.Bind) = 0) Then
        Die(Where + '.bind: "' + P.Bind + '" is not an address (use "::" for IPv4 and IPv6, "0.0.0.0" for IPv4 only, or one address)');
      P.Bind := NetNormalise(P.Bind);
      BindGiven := True;
      End
    Else If Key = 'insecure' Then
      P.Insecure := JBool(V, Where + '.insecure')
    Else If Key = 'nodes' Then
      ParseNodes(V, P.First, P.Last, Where)
    Else If Key = 'maxperip' Then
      P.MaxPerIp := JInt(V, Where + '.maxperip', 0, 1000)
    Else If Key = 'config' Then
      P.Env.Add('MK=' + JStr(V, Where + '.config'))
    Else If Key = 'proxy' Then
      P.Proxy := JBool(V, Where + '.proxy')
    Else If Key = 'tls' Then
      P.Tls := JBool(V, Where + '.tls')
    Else If Key = 'label' Then
      P.Label_ := Copy(JStr(V, Where + '.label'), 1, 20)
    Else If Key = 'charset' Then
      Begin
      P.Charset := LowerCase(JStr(V, Where + '.charset'));
      If P.Charset = 'utf-8' Then
        P.Charset := 'utf8';
      If (P.Charset <> 'auto') And (P.Charset <> 'cp437') And (P.Charset <> 'utf8') Then
        Die(Where + '.charset must be "auto", "cp437" or "utf8"');
      End
    Else If Key = 'password' Then
      P.Password := JStr(V, Where + '.password')
    Else If Key = 'env' Then
      Begin
      If V.JSONType <> jtObject Then
        Die(Where + '.env must be an object {"NAME": "value"}');
      E := TJSONObject(V);
      For j := 0 To E.Count - 1 Do
        P.Env.Add(E.Names[j] + '=' + JStr(E.Items[j], Where + '.env.' + E.Names[j]));
      End
    Else If Key = 'args' Then
      Begin
      If V.JSONType = jtString Then
        P.Args := V.AsString
      Else If V.JSONType = jtArray Then
        Begin
        P.Args := '';
        For j := 0 To V.Count - 1 Do
          P.Args := P.Args + ' ' + JStr(V.Items[j], Where + '.args');
        End
      Else
        Die(Where + '.args must be a string or an array of strings');
      End
    Else If Copy(Key, 1, 1) <> '_' Then
      Die(Where + ': unknown key "' + O.Names[i] + '"');
    End;
  If Qwk Then
    P.Args := P.Args + ' -Q';
  If P.Port = 0 Then
    Die(Where + ' has no "port"');
  If P.Proxy And (Not NetIsLoopback(P.Bind)) Then
    Die('port ' + IntToStr(P.Port) +
      ': "proxy": true needs "bind": "127.0.0.1" or "::1" (anyone able to connect could fake an address)');
  If P.Tls And ((TlsCert = '') Or (TlsKey = '')) Then
    Die('port ' + IntToStr(P.Port) + ': "tls": true needs a "tls" section with "cert" and "key"');
  If P.Tls And P.Proxy Then
    Die('port ' + IntToStr(P.Port) + ': "tls" and "proxy" do not go together (a TLS front end sends the PROXY header, native TLS has the address already)');
  If P.Api And (Not BindGiven) Then
    P.Bind := '127.0.0.1';             {an api port is on loopback unless it is told otherwise}
  If P.Api Then
    Begin
    If P.MaxPerIp = 0 Then
      P.MaxPerIp := 10;
    If (Not NetIsLoopback(P.Bind)) And (Not P.Tls) And (Not P.Insecure) Then
      Die('port ' + IntToStr(P.Port) + ': an api port that is not on 127.0.0.1 or ::1 needs "tls": true (or a TLS front end on loopback with "proxy": true); "insecure": true says you know that tokens then travel in the clear');
    If P.Insecure And (Not NetIsLoopback(P.Bind)) Then
      Log('port ' + IntToStr(P.Port) + ': api without TLS on ' + P.Bind + ' (insecure)');
    End;
  If P.Tls And P.Sysop Then
    Die('port ' + IntToStr(P.Port) + ': a sysop port is not for TLS (it is on 127.0.0.1: reach it with ssh port forwarding)');
  If P.Sysop Then
    Begin
    If Not NetIsLoopback(P.Bind) Then
      Die('port ' + IntToStr(P.Port) +
        ': a sysop port must have "bind": "127.0.0.1" or "::1" (reach it with ssh port forwarding)');
    If P.Password = '' Then
      Die('port ' + IntToStr(P.Port) + ': a sysop port needs a "password"');
    If P.Password = 'change-me' Then
      Die('port ' + IntToStr(P.Port) + ': set a real sysop "password" (still the example one)');
    If P.MaxPerIp = 0 Then
      P.MaxPerIp := 2;
    End;
  SetLength(Ports, Length(Ports) + 1);
  Ports[High(Ports)] := P;
  End;


Function ResolveProg(Const Name: String): String;
  {A name without a slash is looked up in PATH (execve does not do that)}
  Begin
  ResolveProg := Name;
  If (Name <> '') And (Not HasDir(Name)) Then
    Begin
    ResolveProg := ExeSearch(spExeName(Name), GetEnvironmentVariable('PATH'));
    If ResolveProg = '' Then
      ResolveProg := Name;
    End;
  End;


Function WithSlash(Const P: String): String;
  Begin
  If (P <> '') And (P[Length(P)] <> '/') Then
    WithSlash := P + '/'
  Else
    WithSlash := P;
  End;


Function NextToMk(Const Name: String): String;
  {The program of that name in the directory of mk, else wherever PATH has it}
  Begin
  NextToMk := Name;
  If HasDir(MkPath) And mfFileExists(ExtractFilePath(MkPath) + spExeName(Name)) Then
    NextToMk := ExtractFilePath(MkPath) + spExeName(Name);
  End;


Procedure LoadMailer(O: TJSONObject);
  Var
    i: Integer;
    Key: String;
    V: TJSONData;
    On_: Boolean;

  Begin
  On_ := True;
  For i := 0 To O.Count - 1 Do
    Begin
    Key := LowerCase(O.Names[i]);
    V := O.Items[i];
    If Key = 'config' Then MailConfig := JStr(V, 'mailer.config')
    Else If Key = 'mkbink' Then MailBink := JStr(V, 'mailer.mkbink')
    Else If Key = 'mkbinkcfg' Then MailCfgTool := JStr(V, 'mailer.mkbinkcfg')
    Else If Key = 'settings' Then MailSettings := JStr(V, 'mailer.settings')
    Else If Key = 'logfile' Then MailLogPath := JStr(V, 'mailer.logfile')
    Else If Key = 'mktoss' Then MailToss := JStr(V, 'mailer.mktoss')
    Else If Key = 'scan' Then MailScan := JInt(V, 'mailer.scan', 0, 86400)
    Else If Key = 'interval' Then MailInterval := JInt(V, 'mailer.interval', 1, 86400)
    Else If Key = 'restart' Then MailRestart := JInt(V, 'mailer.restart', 1, 300)
    Else If Key = 'enabled' Then On_ := JBool(V, 'mailer.enabled')
    Else If Copy(Key, 1, 1) <> '_' Then
      Die('mailer: unknown key "' + O.Names[i] + '"');
    End;
  If MailConfig = '' Then
    Die('mailer: "config" (the BBS configuration directory) is needed');
  MailerOn := On_;
  End;


Procedure LoadEvents(O: TJSONObject);
  Var
    i: Integer;
    Key: String;
    V: TJSONData;

  Begin
  EvOn := True;
  For i := 0 To O.Count - 1 Do
    Begin
    Key := LowerCase(O.Names[i]);
    V := O.Items[i];
    If Key = 'config' Then EvConfig := JStr(V, 'events.config')
    Else If Key = 'mkevents' Then EvTool := JStr(V, 'events.mkevents')
    Else If Key = 'parallel' Then EvParallel := JInt(V, 'events.parallel', 1, 16)
    Else If Key = 'interval' Then EvInterval := JInt(V, 'events.interval', 1, 86400)
    Else If Key = 'warn' Then EvWarn := JInt(V, 'events.warn', 0, 255)
    Else If Key = 'lead' Then EvLead := JInt(V, 'events.lead', 0, 1440)
    Else If Key = 'clock' Then EvOffset := JInt(V, 'events.clock', 100000, MaxLongint)    {tests: the time the clock shows at the start}
    Else If Key = 'closed' Then EvClosedMsg := JStr(V, 'events.closed')
    Else If Key = 'enabled' Then EvOn := JBool(V, 'events.enabled')
    Else If Copy(Key, 1, 1) <> '_' Then
      Die('events: unknown key "' + O.Names[i] + '"');
    End;
  If O.Find('clock') <> Nil Then
    EvOffset := EvOffset - Int64(MKUnixTime);
  End;


Procedure ParseTls(V: TJSONData);
  {"tls": { "cert": "/etc/ssl/mkbbs/fullchain.pem", "key": "/etc/ssl/mkbbs/privkey.pem" }: the certificate (with its chain) and the key, PEM files that the user the
   daemon runs as can read.  Ports with "tls": true use them (native TLS, libssl); the files are read again by each connection}
  Var
    O: TJSONObject;
    j: Integer;
    K: String;

  Begin
  If V.JSONType <> jtObject Then
    Die('tls must be an object: { "cert": "/path/fullchain.pem", "key": "/path/privkey.pem" }');
  O := TJSONObject(V);
  For j := 0 To O.Count - 1 Do
    Begin
    K := LowerCase(O.Names[j]);
    If K = 'cert' Then TlsCert := JStr(O.Items[j], 'tls.cert')
    Else If K = 'key' Then TlsKey := JStr(O.Items[j], 'tls.key')
    Else If Copy(K, 1, 1) <> '_' Then Die('tls: unknown key "' + O.Names[j] + '"');
    End;
  End;


Procedure ParseGuard(V: TJSONData);
  {"loginguard": { "fails": 5, "window": 600, "block": 3600, "allow": ["127.0.0.1"], "message": "..." }: an address with that many failed log-ons within "window" seconds is
   refused for "block" seconds; the addresses of "allow" are never counted}
  Var
    O: TJSONObject;
    j, n: Integer;
    K: String;

  Begin
  If V.JSONType <> jtObject Then
    Die('loginguard must be an object: { "fails": 5, "window": 600, "block": 3600 }');
  O := TJSONObject(V);
  For j := 0 To O.Count - 1 Do
    Begin
    K := LowerCase(O.Names[j]);
    If K = 'fails' Then GuardFails := JInt(O.Items[j], 'loginguard.fails', 0, 1000)
    Else If K = 'window' Then GuardWindow := JInt(O.Items[j], 'loginguard.window', 1, 86400)
    Else If K = 'block' Then GuardBlock := JInt(O.Items[j], 'loginguard.block', 1, 604800)
    Else If K = 'message' Then GuardMsg := JStr(O.Items[j], 'loginguard.message')
    Else If K = 'allow' Then
      Begin
      If O.Items[j].JSONType <> jtArray Then
        Die('loginguard.allow must be a list of addresses: ["127.0.0.1", "10.0.0.0/8", "2001:db8::/32"]');
      GuardAllow.Clear;
      For n := 0 To O.Items[j].Count - 1 Do
        Begin
        GuardAllow.Add(Trim(JStr(O.Items[j].Items[n], 'loginguard.allow')));
        With GuardAllow Do
          If (NetFamily(Copy(Strings[Count - 1], 1, Pos('/', Strings[Count - 1] + '/') - 1)) = 0) Or
             ((Pos('/', Strings[Count - 1]) > 0) And Not NetMatch(Copy(Strings[Count - 1], 1, Pos('/', Strings[Count - 1]) - 1), Strings[Count - 1])) Then
            Die('loginguard.allow: "' + Strings[Count - 1] + '" is not an address or a net (10.0.0.1, 10.0.0.0/8, 2001:db8::/32)');
        End;
      End
    Else If Copy(K, 1, 1) <> '_' Then Die('loginguard: unknown key "' + O.Names[j] + '"');
    End;
  End;


Procedure LoadConfig;
  Var
    Src: TFileStream;
    Parser: TJSONParser;
    Root: TJSONData;
    O: TJSONObject;
    i: Integer;
    Key: String;
    V: TJSONData;

  Begin
  ReadingCfg := True;
  If Not mfFileExists(CfgFile) Then
    Die('cannot read ' + CfgFile + ' (the listener configuration: -c gives another file; mksetup and the package make /etc/mkbbs/mklisten.json)');
  Src := mfOpenStream(CfgFile, fmOpenRead Or fmShareDenyNone);
  Parser := TJSONParser.Create(Src, True);
  Try
    Try
      Root := Parser.Parse;
    Except
      On E: Exception Do
        Die(CfgFile + ': not valid JSON (' + E.Message + ')');
    End;
  Finally
    Parser.Free;
    Src.Free;
  End;
  If (Root = Nil) Or (Root.JSONType <> jtObject) Then
    Die(CfgFile + ': the top level must be a JSON object');
  O := TJSONObject(Root);
  { global settings first: ports take their defaults from them }
  For i := 0 To O.Count - 1 Do
    Begin
    Key := LowerCase(O.Names[i]);
    V := O.Items[i];
    If Key = 'mk' Then MkPath := JStr(V, 'mk')
    Else If Key = 'mkmon' Then MonPath := JStr(V, 'mkmon')
    Else If Key = 'mkapi' Then ApiPath := JStr(V, 'mkapi')
    Else If Key = 'rundir' Then RunDir := JStr(V, 'rundir')
    Else If Key = 'localnode' Then LocalNode := JInt(V, 'localnode', 0, 255)
    Else If Key = 'scriptnodes' Then ParseNodes(V, ScriptFirst, ScriptLast, 'scriptnodes')
    Else If Key = 'user' Then RunUser := JStr(V, 'user')
    Else If Key = 'group' Then RunGroup := JStr(V, 'group')
    Else If Key = 'logfile' Then LogPath := JStr(V, 'logfile')
    Else If Key = 'pidfile' Then PidPath := JStr(V, 'pidfile')
    Else If Key = 'workdir' Then WorkDir := JStr(V, 'workdir')
    Else If Key = 'busy' Then BusyMsg := JStr(V, 'busy')
    Else If Key = 'nodes' Then ParseNodes(V, GFirst, GLast, 'nodes')
    Else If Key = 'maxperip' Then GMaxPerIp := JInt(V, 'maxperip', 0, 1000)
    Else If Key = 'loginguard' Then ParseGuard(V)
    Else If Key = 'banlist' Then JStr(V, 'banlist')                  {the file: MKBanList.BanFileOfConfig reads the same key}
    Else If Key = 'banmessage' Then BanMsg := JStr(V, 'banmessage')
    Else If Key = 'tls' Then ParseTls(V)
    Else If Key = 'ports' Then
      Begin
      If V.JSONType <> jtArray Then
        Die('"ports" must be an array');
      End
    Else If Key = 'mailer' Then
      Begin
      If V.JSONType <> jtObject Then
        Die('"mailer" must be an object');
      LoadMailer(TJSONObject(V));
      End
    Else If Key = 'events' Then
      Begin
      If V.JSONType <> jtObject Then
        Die('"events" must be an object');
      LoadEvents(TJSONObject(V));
      End
    Else If Copy(Key, 1, 1) <> '_' Then
      Die(CfgFile + ': unknown key "' + O.Names[i] + '"');
    End;
  V := O.Find('ports');
  BanPath := BanFileOfConfig(CfgFile);
  If (V = Nil) Or (V.Count = 0) Then
    Die(CfgFile + ': no ports defined ("ports": [ ... ])');
  For i := 0 To V.Count - 1 Do
    Begin
    If V.Items[i].JSONType <> jtObject Then
      Die('ports[' + IntToStr(i) + '] must be an object');
    LoadPort(TJSONObject(V.Items[i]), i);
    End;
  Root.Free;
  If LocalNode > 0 Then
    For i := 0 To High(Ports) Do
      If (Not Ports[i].Sysop) And (Not Ports[i].Api) And (LocalNode >= Ports[i].First) And (LocalNode <= Ports[i].Last) Then
        Die(CfgFile + ': "localnode" ' + IntToStr(LocalNode) + ' is one of the nodes of port ' + IntToStr(Ports[i].Port));
  If ScriptFirst > 0 Then
    For i := 0 To High(Ports) Do
      If (Not Ports[i].Sysop) And (Not Ports[i].Api) And (ScriptFirst <= Ports[i].Last) And (ScriptLast >= Ports[i].First) Then
        Die(CfgFile + ': "scriptnodes" ' + IntToStr(ScriptFirst) + '-' + IntToStr(ScriptLast) + ' overlaps the nodes of port ' + IntToStr(Ports[i].Port));
  MkPath := ResolveProg(MkPath);
  If MonPath = '' Then
    Begin
    If HasDir(MkPath) Then
      MonPath := ExtractFilePath(MkPath) + spExeName('mkmon')    {installed next to mk}
    Else
      MonPath := 'mkmon';
    End;
  MonPath := ResolveProg(MonPath);
  If ApiPath = '' Then
    Begin
    If HasDir(MkPath) Then
      ApiPath := ExtractFilePath(MkPath) + spExeName('mkapi')
    Else
      ApiPath := 'mkapi';
    End;
  ApiPath := ResolveProg(ApiPath);
  If EvOn Then
    Begin
    If EvConfig = '' Then
      EvConfig := MailConfig;
    If EvConfig = '' Then
      Die('events: "config" (the BBS configuration directory) is needed');
    If EvTool = '' Then
      EvTool := NextToMk('mkevents');
    EvTool := ResolveProg(EvTool);
    End;
  If MailerOn Then
    Begin
    If MailBink = '' Then
      MailBink := NextToMk('mkbink');
    If MailCfgTool = '' Then
      MailCfgTool := NextToMk('mkbinkcfg');
    MailBink := ResolveProg(MailBink);
    MailCfgTool := ResolveProg(MailCfgTool);
    If MailToss = '' Then
      MailToss := NextToMk('mktoss');
    MailToss := ResolveProg(MailToss);
    If MailSettings = '' Then
      MailSettings := WithSlash(MailConfig) + 'mkbink.conf';
    End;
  ReadingCfg := False;
  End;


Function CanReadFile(Const FN: String): String;
  {'' when the file can be read, else what is wrong with it}
  Begin
  CanReadFile := '';
  If FN = '' Then
    CanReadFile := 'no file name is given'
  Else If Not mfFileExists(FN) Then
    CanReadFile := 'the file does not exist'
  Else If mfFpAccess(FN, mfR_OK) <> 0 Then
    Begin
    {$IFDEF UNIX}
    CanReadFile := 'the file exists, but the user mklisten runs as (uid ' + IntToStr(fpGetUid) + ') cannot read it: check its owner, group and mode, and its folders';
    {$ELSE}
    CanReadFile := 'the file exists, but the user mklisten runs as cannot read it: check its permissions';
    {$ENDIF}
    End;
End;


Function TlsWhere(Const Why: String): String;
  {the reason from the TLS check, and where the settings are: the "tls" section of the listener configuration}
  Var
    R: String;
  Begin
  TlsWhere := Why + '.  The files are the "tls" section of ' + CfgFile + ': "cert": "' + TlsCert + '", "key": "' + TlsKey + '"';
  R := CanReadFile(TlsCert);
  If R <> '' Then
    TlsWhere := TlsWhere + '.  Certificate: ' + R
  Else
    Begin
    R := CanReadFile(TlsKey);
    If R <> '' Then
      TlsWhere := TlsWhere + '.  Key: ' + R;
    End;
  End;


Procedure OpenListeners;
  Var
    i: Integer;
    S: LongInt;
    What, Kind: String;

  Begin
  For i := 0 To High(Ports) Do
    Begin
    If Not NetListen(Ports[i].Bind, Ports[i].Port, S, What) Then
      Begin
      If Pos('(error 98)', What) > 0 Then
        What := What + ': something already listens on that port (another mklisten, or another program: ss -ltnp shows which)'
      Else If Pos('(error 13)', What) > 0 Then
        What := What + ': the user is not allowed to use that port (ports below 1024 need root, or setcap on the program, or a higher port)'
      Else If Pos('(error 99)', What) > 0 Then
        What := What + ': that address is not on this machine'
      Else If Pos('(error 97)', What) > 0 Then
        What := What + ': that kind of address is not available here (IPv6 off?)';
      Die(What + '; the port is entry ' + IntToStr(i) + ' of "ports" in ' + CfgFile);
      End;
    Ports[i].Fd := S;
    If Ports[i].Sysop Then
      Kind := 'sysop monitor'
    Else If Ports[i].Api Then
      Kind := 'api' + Copy(' TLS', 1, 4 * Ord(Ports[i].Tls))
    Else
      Kind := Ports[i].SType + Copy(' TLS', 1, 4 * Ord(Ports[i].Tls)) + ' baud ' + IntToStr(Ports[i].Baud) + ' nodes ' +
        IntToStr(Ports[i].First) + '-' + IntToStr(Ports[i].Last);
    Log('listening on ' + What + ' ' + Kind);
    End;
  End;


Procedure CheckTlsPorts;
  {native TLS: the libraries, the certificate and the key are looked at by the user the daemon runs as.  A port that cannot have TLS is not opened (the others run).}
  Var
    i: Integer;
    Why: String;
    Ok: Boolean;

  Begin
  For i := 0 To High(Ports) Do
    If Ports[i].Tls Then
      Begin
      Ok := TlsCheckServer(TlsCert, TlsKey, Why);
      If Ok Then
        Log('port ' + IntToStr(Ports[i].Port) + ': native TLS ready (certificate ' + TlsCert + ')')
      Else
        Begin
        Log('port ' + IntToStr(Ports[i].Port) + ' is NOT opened: native TLS is not available: ' + TlsWhere(Why) + ' (the port has "tls": true in ' + CfgFile + ')');
        If Ports[i].Fd >= 0 Then
          fdClose(Ports[i].Fd);
        Ports[i].Fd := -1;
        End;
      End;
  End;


{$IFDEF UNIX}
Procedure DropPrivileges;
  Var
    Uid: TUid;
    Gid: TGid;

  Begin
  If (RunUser = '') And (RunGroup = '') Then
    Exit;
  If fpGetUid <> 0 Then
    Begin
    Log('not root: cannot switch to user/group, continuing as uid ' + IntToStr(fpGetUid));
    Exit;
    End;
  If RunGroup <> '' Then
    Begin
    Gid := GetGroupID(RunGroup);
    If Gid = TGid(-1) Then
      Die('unknown group ' + RunGroup + ' (the "group" setting of ' + CfgFile + ')');
    If (fpSetGid(Gid) <> 0) Then
      Die('setgid failed');
    End;
  If RunUser <> '' Then
    Begin
    Uid := GetUserID(RunUser);
    If Uid = TUid(-1) Then
      Die('unknown user ' + RunUser + ' (the "user" setting of ' + CfgFile + '; the package makes the user mkbbs)');
    If RunGroup = '' Then
      Begin                              {no group given: the group named like the user}
      Gid := GetGroupID(RunUser);
      If Gid <> TGid(-1) Then
        fpSetGid(Gid);
      End;
    c_setgroups(0, Nil);                 {no supplementary groups of root}
    If fpSetUid(Uid) <> 0 Then
      Die('setuid failed');
    End;
  Log('running as uid ' + IntToStr(fpGetUid) + ' gid ' + IntToStr(fpGetGid));
  End;
{$ENDIF}


{$IFDEF UNIX}
Procedure Daemonize;
  Var
    Pid: LongInt;
    Null: LongInt;

  Begin
  Pid := fpFork;
  If Pid < 0 Then
    Die('fork failed');
  If Pid > 0 Then
    fpExit(0);
  fpSetsid;
  Null := mfFpOpen('/dev/null', O_RDWR);
  If Null >= 0 Then
    Begin
    fpDup2(Null, 0);
    fpDup2(Null, 1);
    fpDup2(Null, 2);
    If Null > 2 Then
      fdClose(Null);
    End;
  End;
{$ENDIF}


Procedure PrepareRunDir;
  {Own directory for the node files; whatever a previous run left is stale}
  Var
    SR: TSearchRec;

  Begin
  If RunDir = '' Then
    RunDir := MKTempDir + 'mklisten-' + MKUserTag;
  If (Length(RunDir) > 1) And ((RunDir[Length(RunDir)] = '/') Or (RunDir[Length(RunDir)] = DirectorySeparator)) Then
    SetLength(RunDir, Length(RunDir) - 1);
  mfFpMkDir(RunDir, &700);
  mfFpChmod(RunDir, &700);
  If mfFindFirst(RunDir + '/node*', faAnyFile, SR) = 0 Then
    Begin
    Repeat
      mfDeleteFile(RunDir + '/' + SR.Name);
    Until mfFindNext(SR) <> 0;
    mfFindClose(SR);
    End;
  mfDeleteFile(RunDir + '/events.info');         {stale as well}
  mfDeleteFile(RunDir + '/events.cmd');
  Log('node files in ' + RunDir);
  End;


Procedure WriteNodeInfo(Const C: TChild);
  Var
    L: TStringList;

  Begin
  L := TStringList.Create;
  Try
    L.Add('node=' + IntToStr(C.Node));
    L.Add('pid=' + IntToStr(C.Pid));
    L.Add('port=' + IntToStr(Ports[C.PortNo].Port));
    L.Add('type=' + Ports[C.PortNo].SType);
    L.Add('baud=' + IntToStr(Ports[C.PortNo].Baud));
    L.Add('addr=' + C.Addr);
    L.Add('start=' + IntToStr(C.Started));
    Try
      mfSaveList(L, RunDir + '/node' + IntToStr(C.Node) + '.info');
    Except
      Log('cannot write the node file in ' + RunDir);
    End;
  Finally
    L.Free;
  End;
  End;


Function NodeInUse(N: Integer): Boolean;
  Var
    i: Integer;

  Begin
  NodeInUse := False;
  For i := 0 To High(Children) Do
    If Children[i].Node = N Then
      NodeInUse := True;
  End;


Function FreeNode(Const P: TPort): Integer;
  Var
    N: Integer;

  Begin
  FreeNode := 0;
  For N := P.First To P.Last Do
    If Not NodeInUse(N) Then
      Begin
      FreeNode := N;
      Exit;
      End;
  End;


Function CountFrom(PortNo: Integer; Const Addr: String): Integer;
  Var
    i: Integer;

  Begin
  CountFrom := 0;
  For i := 0 To High(Children) Do
    If (Children[i].Addr = Addr) And (Children[i].PortNo = PortNo) Then
      Inc(CountFrom);
  End;



{------------------------------------------------------------ the mailer}

Function Now_: LongInt;
  Begin
  Now_ := MKUnixTime;
  End;


Function FileStamp(Const Path: String): String;
  {Changes whenever the file is replaced or written}
  Var
    St: TMKStat;

  Begin
  If mfFpStat(Path, St) = 0 Then
    FileStamp := IntToStr(St.st_ino) + ':' + IntToStr(St.st_size) + ':' + IntToStr(St.st_mtime)
  Else
    FileStamp := '-';
  End;


Function ConfigSig: String;
  {The files of the BBS configuration the mailer settings are made from }
  Var
    SR: TSearchRec;
    N: String;

  Begin
  ConfigSig := '';
  If mfFindFirst(WithSlash(MailConfig) + '*', faAnyFile, SR) = 0 Then
    Begin
    Repeat
      N := SR.Name;
      If (N = 'config.mk') Or (N = 'echocfg.mk') Or (N = 'mailer.mk') Or (N = 'bbsconfig.json') Then
        ConfigSig := ConfigSig + N + ':' + IntToStr(SR.Size) + ':' + IntToStr(SR.Time) + ' ';
    Until mfFindNext(SR) <> 0;
    mfFindClose(SR);
    End;
  {a new nodelist changes the hosts mkbinkcfg finds: look again every hour (it leaves an unchanged file alone)}
  ConfigSig := ConfigSig + 'h' + IntToStr(Trunc(Now * 24));
  End;


Procedure BuildMailEnv(EnvS: TStringList); Forward;


Function RunTool(Const Prog: String; Parm: Array Of String; Secs: Integer; Var Output: AnsiString): Integer;
  {Runs a program of the BBS and waits; what it writes (standard output and error) is in Output; -1 = could not start / crashed, -2 = took too long}
  Var
    Args, EnvS: Array Of String;
    L: TStringList;
    i: Integer;

  Begin
  SetLength(Args, Length(Parm) + 1);
  Args[0] := Prog;
  For i := 0 To High(Parm) Do
    Args[i + 1] := Parm[i];
  L := TStringList.Create;
  Try
    BuildMailEnv(L);
    SetLength(EnvS, L.Count);
    For i := 0 To L.Count - 1 Do
      EnvS[i] := L[i];
  Finally
    L.Free;
  End;
  RunTool := procRunCapture(Prog, Args, EnvS, WorkDir, Secs, 8192, Output);
  If RunTool = -2 Then
    Log('mailer: ' + Prog + ' took more than ' + IntToStr(Secs) + ' seconds and was stopped');
  End;


Procedure BuildMailEnv(EnvS: TStringList);
  {the environment of what the listener starts for the mailer: its own, with MK = the BBS configuration (mkbink's hook
   and mktoss need it)}
  Var
    L: TStringList;
    i: Integer;

  Begin
  L := TStringList.Create;
  Try
    spEnvironment(L);
    For i := 0 To L.Count - 1 Do
      If Not EnvIs(L[i], 'MK=') Then
        EnvS.Add(L[i]);
  Finally
    L.Free;
  End;
  EnvS.Add('MK=' + MailConfig);
  End;


Procedure StartMailer;
  Var
    S: TSpawn;
    Args, EnvS: TStringList;
    Pid: LongInt;

  Begin
  Args := TStringList.Create;
  EnvS := TStringList.Create;
  Try
    Args.Add(MailBink);
    Args.Add('run');
    Args.Add('-f');
    Args.Add(MailSettings);
    Args.Add('-S');                            {the monitor (mkmon) finds it in the run directory}
    Args.Add(RunDir + '/mailer.sock');
    BuildMailEnv(EnvS);
    spInit(S);
    S.Prog := MailBink;
    S.Args := Args;
    S.Env := EnvS;
    S.Dir := WorkDir;
    S.CloseFds := PortFds;
    S.NewSession := True;
    S.DieWithParent := True;                   {it does not outlive the listener}
    S.SigPipe := 2;
    If MailLogFd >= 0 Then
      Begin
      S.StdOut := MailLogFd;
      S.StdErr := MailLogFd;
      End
    Else If LogFd >= 0 Then
      Begin
      S.StdOut := LogFd;
      S.StdErr := LogFd;
      End;
    Pid := spStart(S);
  Finally
    Args.Free;
    EnvS.Free;
  End;
  If Pid < 0 Then
    Begin
    Log('mailer: cannot start ' + MailBink + ': ' + spError + ' (the program is the "mkbink" key of the "mailer" section of ' + CfgFile + '; the default is mkbink next to mk)');
    MailerRestartAt := Now_ + 10;
    Exit;
    End;
  MailerPid := Pid;
  MailerStart := Now_;
  MailerTermAt := 0;
  Log('mailer started: ' + MailBink + ' run -f ' + MailSettings + ' pid ' + IntToStr(Pid));
  End;


Procedure StartScan;
  {mktoss -s -q in the background: the messages the BBS wrote since the last time are packed and given to the mailer.
   It does nothing (exit status 3) when the tosser is not switched on in the configuration.}
  Var
    S: TSpawn;
    Args, EnvS: TStringList;
    Pid: LongInt;

  Begin
  Args := TStringList.Create;
  EnvS := TStringList.Create;
  Try
    Args.Add(MailToss);
    Args.Add('-s');
    Args.Add('-q');
    BuildMailEnv(EnvS);
    spInit(S);
    S.Prog := MailToss;
    S.Args := Args;
    S.Env := EnvS;
    S.Dir := WorkDir;
    S.CloseFds := PortFds;
    S.NewSession := True;
    S.DieWithParent := True;
    If MailLogFd >= 0 Then
      Begin
      S.StdOut := MailLogFd;
      S.StdErr := MailLogFd;
      End
    Else If LogFd >= 0 Then
      Begin
      S.StdOut := LogFd;
      S.StdErr := LogFd;
      End;
    Pid := spStart(S);
  Finally
    Args.Free;
    EnvS.Free;
  End;
  If Pid < 0 Then
    Begin
    Log('mailer: cannot run the tosser ' + MailToss + ': ' + spError + ' (the program is the "mktoss" key of the "mailer" section of ' + CfgFile + '; the default is mktoss next to mk)');
    Exit;
    End;
  ScanPid := Pid;
  End;


Procedure MailerEnded(Const How: String);
  Begin
  Log('mailer ended (' + How + ')');
  MailerPid := 0;
  MailerTermAt := 0;
  If Now_ - MailerStart >= 60 Then
    MailerDelay := MailRestart               {it ran for a while: the first delay again}
  Else If MailerDelay = 0 Then
    MailerDelay := MailRestart
  Else If MailerDelay < 300 Then
    MailerDelay := MailerDelay * 2;
  If MailerDelay > 300 Then
    MailerDelay := 300;
  If MailerWanted Then
    Begin
    MailerRestartAt := Now_ + MailerDelay;
    Log('mailer: starting it again in ' + IntToStr(MailerDelay) + ' seconds');
    End;
  End;


Procedure Note(Const S: String);
  {A reason the mailer is not running: logged when it changes}
  Begin
  If S <> MailerNote Then
    Begin
    MailerNote := S;
    If S <> '' Then
      Log('mailer: ' + S);
    End;
  End;


Function WhyFailed(Const Said: AnsiString): String;
  {what mkbinkcfg said, for the log: ': the BBS has no main address (General, Addresses)'; its summary line ("1 problem(s), nothing written") is left out}
  Var
    L: TStringList;
    i: Integer;
    T: String;

  Begin
  WhyFailed := '';
  L := TStringList.Create;
  Try
    L.Text := Said;
    For i := 0 To L.Count - 1 Do
      Begin
      T := Trim(L[i]);
      If Copy(T, 1, 11) = 'mkbinkcfg: ' Then
        T := Copy(T, 12, Length(T));
      If (T = '') Or (Pos('problem(s), nothing written', T) > 0) Then
        Continue;
      If WhyFailed <> '' Then
        WhyFailed := WhyFailed + ', ';
      WhyFailed := WhyFailed + T;
      End;
  Finally
    L.Free;
  End;
  If WhyFailed <> '' Then
    WhyFailed := ': ' + WhyFailed
  Else
    WhyFailed := ' (it said nothing: run mkbinkcfg -n by hand with MK set to see why)';
  End;


Procedure SyncMailer(Force: Boolean);
  {Run mkbinkcfg when the BBS configuration changed (or Force); the answer decides whether the mailer is wanted}
  Var
    Sig, Before, After: String;
    Rc: Integer;
    Said: AnsiString;

  Begin
  Sig := ConfigSig;
  If (Not Force) And (Sig = MailerSig) Then
    Exit;
  MailerSig := Sig;
  Before := FileStamp(MailSettings);
  Rc := RunTool(MailCfgTool, ['-q', '-o', MailSettings], 20, Said);
  After := FileStamp(MailSettings);
  Case Rc Of
    0: Begin
       MailerWanted := True;
       Note('');
       If (MailerPid > 0) And ((Before <> After) Or Force) Then
         Begin
         Log('mailer: settings ' + Copy('changed', 1, 7 * Ord(Before <> After)) +
           Copy('reread', 1, 6 * Ord(Before = After)) + ', telling mkbink');
         spReload(MailerPid);
         End;
       End;
    3: Begin
       MailerWanted := False;
       Note('not enabled in the BBS configuration (EchoMail > Mailer)');
       End;
    Else
      Begin
      Log('mailer: mkbinkcfg failed (' + IntToStr(Rc) + ')' + WhyFailed(Said) + '; ' +
        Copy('mkbink keeps its old settings', 1, 29 * Ord(MailerPid > 0)) +
        Copy('the mailer is not started', 1, 25 * Ord(MailerPid = 0)));
      MailerWanted := MailerPid > 0;
      End;
    End;
  End;


Procedure MailerTick;
  Var
    T: LongInt;

  Begin
  If Not MailerOn Then
    Exit;
  T := Now_;
  If SyncNow Or (T >= NextSync) Then
    Begin
    NextSync := T + MailInterval;
    If SyncNow Then
      Begin
      SyncNow := False;
      SyncMailer(True);
      End
    Else
      SyncMailer(False);
    End;
  If MailerWanted And (MailerPid = 0) And (T >= MailerRestartAt) Then
    StartMailer;
  If (MailScan > 0) And MailerWanted And (MailerPid > 0) And (ScanPid = 0) And (T >= NextScan) Then
    Begin
    NextScan := T + MailScan;
    StartScan;
    End;
  If (Not MailerWanted) And (MailerPid > 0) Then
    Begin
    If MailerTermAt = 0 Then
      Begin
      Log('mailer: switched off, stopping mkbink');
      spStop(MailerPid, False);
      MailerTermAt := T;
      End
    Else If T - MailerTermAt > 20 Then
      Begin
      Log('mailer: mkbink did not stop, killing it');
      spStop(MailerPid, True);
      MailerTermAt := T;
      End;
    End;
  End;


Procedure StopMailer;
  {The listener is stopping: so is the mailer (it cancels its calls, which takes a moment)}
  Var
    Status: LongInt;
    T: LongInt;

  Begin
  If MailerPid <= 0 Then
    Exit;
  Log('stopping the mailer');
  MailerWanted := False;
  spStop(MailerPid, False);
  T := Now_ + 15;
  While Now_ <= T Do
    Begin
    If spPoll(MailerPid, Status) = 1 Then
      Begin
      MailerPid := 0;
      Exit;
      End;
    Beat;
    Sleep(100);
    End;
  spStop(MailerPid, True);
  spWait(MailerPid, Status);
  MailerPid := 0;
  End;


{------------------------------------------------------------------ events}
{ The events of the BBS configuration (Config.Mk and Events.Mk, see EVENTS-PLAN.md), read by "mkevents", run here.
  Times are local seconds (MKEvent.pas): the wall clock as a number. }

Function EvLocal(U: Int64): Int64;
  Begin
  EvLocal := DateTimeToUnix(UniversalTimeToLocal(UnixToDateTime(U)));
  End;


Function EvReal(L: Int64): Int64;
  Begin
  EvReal := DateTimeToUnix(LocalTimeToUniversal(UnixToDateTime(L)));
  End;


Function EvNowLocal: Int64;
  Begin
  EvNowLocal := EvLocal(Int64(MKUnixTime) + EvOffset);
  End;


Function EvNowReal: Int64;
  Begin
  EvNowReal := Int64(MKUnixTime) + EvOffset;
  End;


Procedure BuildEnvFor(EnvS: TStringList; Const Dir: String; Const Extra: Array Of String);
  {the environment of the listener with MK = Dir (the BBS configuration), and the extra NAME=value lines}
  Var
    L: TStringList;
    i: Integer;
    W: String;

  Begin
  L := TStringList.Create;
  Try
    spEnvironment(L);
    For i := 0 To L.Count - 1 Do
      Begin
      W := L[i];
      If (Not EnvIs(W, 'MK=')) And (Not EnvIs(W, 'MKLISTENRUN=')) And ((ScriptFirst = 0) Or (Not EnvIs(W, 'MKSCRIPTNODES='))) Then
        EnvS.Add(W);
      End;
  Finally
    L.Free;
  End;
  EnvS.Add('MK=' + Dir);
  If RunDir <> '' Then
    EnvS.Add('MKLISTENRUN=' + RunDir);   {mk -x (a script run by an event) finds the run directory here; MKRUN would make mk -G open a node of its own}
  If ScriptFirst > 0 Then
    EnvS.Add('MKSCRIPTNODES=' + IntToStr(ScriptFirst) + '-' + IntToStr(ScriptLast));   {the setting "scriptnodes": mk -x takes its node number from it}
  For i := 0 To High(Extra) Do
    EnvS.Add(Extra[i]);
  End;


Procedure SplitCmd(Const S: String; L: TStringList);
  {Words of a command line; ' and " keep blanks together; no shell, no expansion}
  Var
    i: Integer;
    W: String;
    Q: Char;
    Have: Boolean;

  Begin
  W := '';
  Q := #0;
  Have := False;
  For i := 1 To Length(S) Do
    Begin
    If Q <> #0 Then
      Begin
      If S[i] = Q Then Q := #0 Else W := W + S[i];
      End
    Else If (S[i] = '''') Or (S[i] = '"') Then
      Begin
      Q := S[i];
      Have := True;
      End
    Else If (S[i] = ' ') Or (S[i] = #9) Then
      Begin
      If Have Or (W <> '') Then L.Add(W);
      W := '';
      Have := False;
      End
    Else
      W := W + S[i];
    End;
  If Have Or (W <> '') Then
    L.Add(W);
  End;


Function SpawnEvent(Const Prog: String; Parm: TStringList; Const Extra: Array Of String; LogOut: Boolean): LongInt;
  {Starts a program of an event (no shell) in its own session; it does not outlive the listener}
  Var
    S: TSpawn;
    Args, EnvS: TStringList;
    i: Integer;

  Begin
  SpawnEvent := -1;
  Args := TStringList.Create;
  EnvS := TStringList.Create;
  Try
    Args.Add(Prog);
    For i := 0 To Parm.Count - 1 Do
      Args.Add(Parm[i]);
    BuildEnvFor(EnvS, EvConfig, Extra);
    spInit(S);
    S.Prog := Prog;
    S.Args := Args;
    S.Env := EnvS;
    S.Dir := WorkDir;
    S.CloseFds := PortFds;
    S.NewSession := True;
    S.DieWithParent := True;
    S.SigPipe := 1;
    S.StdIn := spNull;
    If LogOut And (LogFd >= 0) Then
      Begin
      S.StdOut := LogFd;
      S.StdErr := LogFd;
      End
    Else
      Begin
      S.StdOut := spNull;
      If LogFd >= 0 Then
        S.StdErr := LogFd
      Else
        S.StdErr := spNull;
      End;
    SpawnEvent := spStart(S);
    If SpawnEvent < 0 Then
      Log('events: ' + spError);
  Finally
    Args.Free;
    EnvS.Free;
  End;
  End;


Function RunCapture(Const Prog: String; Parm: Array Of String; Secs: Integer; Var Output: String): Integer;
  {Runs a tool of the BBS and collects what it prints; -1 = could not run / took too long}
  Var
    S: TSpawn;
    Args, EnvS: TStringList;
    Rd, Wr: LongInt;
    Pid, Status: LongInt;
    i, N: Integer;
    Buf: Array[0..4095] Of Char;
    T: LongInt;
    W: String;
    Cl: TFdArr;

  Begin
  RunCapture := -1;
  Output := '';
  If Not spPipe(Rd, Wr) Then
    Exit;
  Args := TStringList.Create;
  EnvS := TStringList.Create;
  Try
    Args.Add(Prog);
    For i := 0 To High(Parm) Do
      Args.Add(Parm[i]);
    BuildEnvFor(EnvS, EvConfig, []);
    spInit(S);
    S.Prog := Prog;
    S.Args := Args;
    S.Env := EnvS;
    S.Dir := WorkDir;
    Cl := PortFds;
    SetLength(Cl, Length(Cl) + 1);
    Cl[High(Cl)] := Rd;                        {the program must not hold the read end}
    S.CloseFds := Cl;
    S.StdOut := Wr;
    If LogFd >= 0 Then
      S.StdErr := LogFd;
    Pid := spStart(S);
  Finally
    Args.Free;
    EnvS.Free;
  End;
  fdClose(Wr);
  If Pid < 0 Then
    Begin
    fdClose(Rd);
    Log('events: ' + spError);
    Exit;
    End;
  T := Now_ + Secs;
  Repeat
    Beat;
    If fdWait(Rd, 200) Then
      Begin
      N := fdRead(Rd, @Buf, SizeOf(Buf));
      If N <= 0 Then
        Break;
      SetLength(W, N);
      Move(Buf[0], W[1], N);
      Output := Output + W;
      End;
  Until Now_ > T;
  fdClose(Rd);
  Case spPoll(Pid, Status) Of
    0: Begin
       If Now_ > T Then
         Begin
         spStop(Pid, True);
         Log('events: ' + Prog + ' took more than ' + IntToStr(Secs) + ' seconds and was stopped');
         End;
       spWait(Pid, Status);
       End;
    1: ;
    Else Exit;
    End;
  If Now_ > T Then
    Exit;
  If Status >= 0 Then
    RunCapture := Status
  Else
    RunCapture := 128 - Status;
  End;


Function EvSock(Const Path: String): LongInt;
  {A connected Unix socket, -1 when there is none}
  Begin
  EvSock := skUnixConnect(Path);
  End;


Function SockLine(S: LongInt; Var Buf: String; Secs: Integer; Var Line: String): Boolean;
  {The next line from a socket; Buf holds what was read ahead}
  Var
    N, K: Integer;
    Tmp: Array[0..1023] Of Char;
    W: String;
    T: LongInt;

  Begin
  SockLine := False;
  T := Now_ + Secs;
  Repeat
    K := Pos(#10, Buf);
    If K > 0 Then
      Begin
      Line := Copy(Buf, 1, K - 1);
      Delete(Buf, 1, K);
      SockLine := True;
      Exit;
      End;
    If fdWait(S, 200) Then
      Begin
      N := fdRead(S, @Tmp, SizeOf(Tmp));
      If N <= 0 Then
        Exit;
      SetLength(W, N);
      Move(Tmp[0], W[1], N);
      Buf := Buf + W;
      End;
  Until Now_ > T;
  End;


Function MailerDo(Const Verb, Arg: String; Var Msg: String): Integer;
  {POLL / HOLD / FREE through the control socket of the mailer.  Arg * is every link for HOLD and FREE (POLL * is the
   mailer's own).  0 = the mailer said ACK, 1 = ERR or no mailer}
  Var
    S: LongInt;
    Buf, Line, Reply: String;
    Addrs: TStringList;
    i, K: Integer;
    C: String;

  Begin
  MailerDo := 1;
  Msg := 'the mailer is not running (no ' + RunDir + '/mailer.sock)';
  S := EvSock(RunDir + '/mailer.sock');
  If S < 0 Then
    Exit;
  Buf := '';
  Addrs := TStringList.Create;
  Try
    If (Arg = '*') And (Verb <> 'POLL') Then
      Begin
      {the links are in the first state frame: LINK <address><TAB>...}
      While SockLine(S, Buf, 5, Line) Do
        Begin
        If Copy(Line, 1, 5) = 'LINK ' Then
          Begin
          K := Pos(#9, Line);
          If K = 0 Then K := Length(Line) + 1;
          Addrs.Add(Copy(Line, 6, K - 6));
          End
        Else If Line = 'END' Then
          Break;
        End;
      End
    Else
      Addrs.Add(Arg);
    MailerDo := 0;
    Msg := '';
    For i := 0 To Addrs.Count - 1 Do
      Begin
      C := Verb + ' ' + Addrs[i] + #10;
      skSend(S, @C[1], Length(C));
      Reply := '';
      While SockLine(S, Buf, 5, Line) Do
        If (Copy(Line, 1, 3) = 'ACK') Or (Copy(Line, 1, 3) = 'ERR') Then
          Begin
          Reply := Line;
          Break;
          End;
      If Copy(Reply, 1, 3) <> 'ACK' Then
        Begin
        MailerDo := 1;
        If Reply = '' Then Reply := 'no answer from the mailer';
        End;
      If Msg <> '' Then Msg := Msg + '; ';
      Msg := Msg + Reply;
      End;
    If Addrs.Count = 0 Then
      Msg := 'no links';
  Finally
    Addrs.Free;
    fdClose(S);
  End;
  End;


Function EvField(L: TStringList; K: Integer): Integer;
  Begin
  If K < L.Count Then
    EvField := StrToIntDef(L[K], 0)
  Else
    EvField := 0;
  End;


Procedure EvWriteState;
  {events.run in the BBS directory: what the daemon remembers (UNIX times); read by mkmon, never by mkconfig}
  Var
    L: TStringList;
    i: Integer;
    D: Int64;

  Begin
  EvStateDirty := False;
  If EvBbsDir = '' Then
    Exit;
  L := TStringList.Create;
  Try
    L.Add('# written by mklisten: event, last occurrence dealt with, last start, last result (UNIX times)');
    For i := 1 To MaxEv Do
      If EvDefs[i].Defined And EvDefs[i].Seen Then
        Begin
        D := EvReal(EvDefs[i].LastDue);
        L.Add(IntToStr(i) + #9 + IntToStr(D) + #9 + IntToStr(EvDefs[i].LastRun) + #9 + IntToStr(EvDefs[i].LastResult));
        End;
    Try
      mfSaveList(L, EvBbsDir + 'events.run.new');
      mfRenameFile(EvBbsDir + 'events.run.new', EvBbsDir + 'events.run');
    Except
      Log('events: cannot write ' + EvBbsDir + 'events.run');
    End;
  Finally
    L.Free;
  End;
  End;


Procedure EvReadState;
  Var
    L, F: TStringList;
    i, N: Integer;

  Begin
  If (EvBbsDir = '') Or (Not mfFileExists(EvBbsDir + 'events.run')) Then
    Exit;
  L := TStringList.Create;
  F := TStringList.Create;
  Try
    F.Delimiter := #9;
    F.StrictDelimiter := True;
    Try
      mfLoadList(L, EvBbsDir + 'events.run');
    Except
      Exit;
    End;
    For i := 0 To L.Count - 1 Do
      If (L[i] <> '') And (L[i][1] <> '#') Then
        Begin
        F.DelimitedText := L[i];
        N := EvField(F, 0);
        If (N >= 1) And (N <= MaxEv) And (F.Count >= 4) Then
          Begin
          EvDefs[N].LastDue := EvLocal(StrToInt64Def(F[1], 0));
          EvDefs[N].LastRun := StrToInt64Def(F[2], 0);
          EvDefs[N].LastResult := EvField(F, 3);
          EvDefs[N].Seen := EvDefs[N].LastDue > 86400;
          End;
        End;
  Finally
    L.Free;
    F.Free;
  End;
  End;


Procedure EvLoad;
  {Run mkevents and take the definitions; what the daemon remembers (LastDue ...) stays}
  Var
    Out_, Line: String;
    Rc, i, N, K: Integer;
    L, F: TStringList;
    Seen: Array[1..MaxEv] Of Boolean;

  Begin
  Rc := RunCapture(EvTool, [], 20, Out_);
  If Rc <> 0 Then
    Begin
    If Not EvLoadFailed Then
      Log('events: mkevents failed (' + IntToStr(Rc) + '); keeping the events as they were.  To see why run   MK=' + EvBbsDir + ' ' + EvTool + '   by hand (the events are those of mkconfig, Events; the "events" section of ' + CfgFile + ' names the folder)');
    EvLoadFailed := True;
    Exit;
    End;
  EvLoadFailed := False;
  FillChar(Seen, SizeOf(Seen), 0);
  L := TStringList.Create;
  F := TStringList.Create;
  Try
    F.Delimiter := #9;
    F.StrictDelimiter := True;
    L.Text := Out_;
    For i := 0 To L.Count - 1 Do
      Begin
      Line := L[i];
      F.DelimitedText := Line;
      If (F.Count >= 2) And (F[0] = 'BBS') Then
        Begin
        If EvBbsDir = '' Then
          Begin
          EvBbsDir := F[1];
          EvReadState;
          End
        Else
          EvBbsDir := F[1];
        End
      Else If (F.Count >= 3) And (F[0] = 'MAP') Then
        Begin
        N := EvField(F, 1);
        If (N >= 1) And (N <= MaxEv) Then
          Begin
          EvDefs[N].MapFile := F[2];
          For K := 3 To F.Count - 1 Do
            EvDefs[N].MapFile := EvDefs[N].MapFile + #9 + F[K];
          End;
        End
      Else If (F.Count >= 13) And (F[0] = 'EVENT') Then
        Begin
        N := EvField(F, 1);
        If (N >= 1) And (N <= MaxEv) Then
          Begin
          Seen[N] := True;
          EvDefs[N].Defined := True;
          EvDefs[N].Status := EvField(F, 2);
          EvDefs[N].Minutes := EvField(F, 3);
          EvDefs[N].Days := EvField(F, 4);
          EvDefs[N].EL := EvField(F, 5);
          EvDefs[N].Forced := EvField(F, 6);
          EvDefs[N].Action := EvField(F, 7);
          EvDefs[N].Flags := EvField(F, 8);
          EvDefs[N].Late := EvField(F, 9);
          EvDefs[N].LateMin := EvField(F, 10);
          EvDefs[N].LateMax := EvField(F, 11);
          EvDefs[N].Timeout := EvField(F, 12);
          If F.Count > 13 Then
            Begin
            EvDefs[N].Cmd := F[13];
            For K := 14 To F.Count - 1 Do
              EvDefs[N].Cmd := EvDefs[N].Cmd + #9 + F[K];
            End
          Else
            EvDefs[N].Cmd := '';
          End;
        End;
      End;
  Finally
    L.Free;
    F.Free;
  End;
  For i := 1 To MaxEv Do
    If Not Seen[i] Then
      EvDefs[i].Defined := False;
  End;


Function EvSig: String;
  Var
    SR: TSearchRec;
    N: String;

  Begin
  EvSig := '';
  If mfFindFirst(WithSlash(EvConfig) + '*', faAnyFile, SR) = 0 Then
    Begin
    Repeat
      N := SR.Name;
      If (N = 'config.mk') Or (N = 'events.mk') Or (N = 'bbsconfig.json') Then
        EvSig := EvSig + N + ':' + IntToStr(SR.Size) + ':' + IntToStr(SR.Time) + ' ';
    Until mfFindNext(SR) <> 0;
    mfFindClose(SR);
    End;
  End;


Function CallerCount: Integer;
  Var
    i: Integer;

  Begin
  CallerCount := 0;
  For i := 0 To High(Children) Do
    If Children[i].Node > 0 Then
      Inc(CallerCount);
  End;


Function EvTimeout(N: Integer): Integer;
  Begin
  EvTimeout := EvDefs[N].Timeout;
  If EvTimeout <= 0 Then
    EvTimeout := 60;
  End;


Function EvIsExclusive(N: Integer): Boolean;
  Begin
  EvIsExclusive := (EvDefs[N].Flags And 1) <> 0;
  End;


Function EvMinutesToExclusive: LongInt;
  {Minutes to the next occurrence of an enabled exclusive event, -1 when there is none}
  Var
    n: Integer;
    M: LongInt;
    T: Int64;

  Begin
  EvMinutesToExclusive := -1;
  If (Not EvOn) Or (Not EvLoaded) Then
    Exit;
  T := EvNowLocal;
  For n := 1 To MaxEv Do
    If EvDefs[n].Defined And (EvDefs[n].Status = 1) And EvIsExclusive(n) Then
      Begin
      M := MKEvent.MinutesToNext(EvDefs[n].Minutes, EvDefs[n].Days, T);
      If (M >= 0) And ((EvMinutesToExclusive < 0) Or (M < EvMinutesToExclusive)) Then
        EvMinutesToExclusive := M;
      End;
  End;


Function EventsBlockLogins: Boolean;
  {An exclusive event is waiting or running: no one logs on}
  Var
    i: Integer;

  Begin
  EventsBlockLogins := False;
  If Not EvOn Then
    Exit;
  For i := 0 To High(EvQueue) Do
    If EvIsExclusive(EvQueue[i].N) Then
      EventsBlockLogins := True;
  For i := 0 To High(EvRuns) Do
    If EvIsExclusive(EvRuns[i].N) Then
      EventsBlockLogins := True;
  If (EvLead > 0) And (Not EventsBlockLogins) Then
    Begin                              {the lead time: the BBS is closed to new callers shortly before the event}
    i := EvMinutesToExclusive;
    If (i >= 0) And (i <= EvLead) Then
      EventsBlockLogins := True;
    End;
  End;


Function EvRunning(N: Integer): Boolean;
  Var
    i: Integer;

  Begin
  EvRunning := False;
  For i := 0 To High(EvRuns) Do
    If EvRuns[i].N = N Then
      EvRunning := True;
  End;


Function EvName(N: Integer): String;
  Begin
  EvName := 'event ' + IntToStr(N);
  Case EvDefs[N].Action Of
    1: EvName := EvName + ' (' + EvDefs[N].Cmd + ')';
    3: EvName := EvName + ' (hub ' + EvDefs[N].Cmd + ')';
    4: EvName := EvName + ' (poll ' + EvDefs[N].Cmd + ')';
    5: EvName := EvName + ' (hold ' + EvDefs[N].Cmd + ')';
    6: EvName := EvName + ' (free ' + EvDefs[N].Cmd + ')';
  End;
  End;


Function HubSetting(N: Integer; Const Key, Default: String): String;
  {A word or line of the map file of the hub of event N: "retry 300", "onfail /path/command" ...}
  Var
    L: TStringList;
    i, P: Integer;
    Line, K: String;

  Begin
  HubSetting := Default;
  If (EvDefs[N].MapFile = '') Or (Not mfFileExists(EvDefs[N].MapFile)) Then
    Exit;
  L := TStringList.Create;
  Try
    Try
      mfLoadList(L, EvDefs[N].MapFile);
    Except
      Exit;
    End;
    For i := 0 To L.Count - 1 Do
      Begin
      Line := L[i];
      P := Pos(';', Line);
      If P > 0 Then Line := Copy(Line, 1, P - 1);
      P := Pos('#', Line);
      If P > 0 Then Line := Copy(Line, 1, P - 1);
      Line := Trim(Line);
      P := Pos(' ', Line);
      If P = 0 Then P := Pos(#9, Line);
      If P > 0 Then
        Begin
        K := LowerCase(Copy(Line, 1, P - 1));
        If K = Key Then
          Begin
          HubSetting := Trim(Copy(Line, P + 1, MaxInt));
          Exit;
          End;
        End;
      End;
  Finally
    L.Free;
  End;
  End;


Procedure EvEndRun(Idx: Integer);
  Var
    N: Integer;

  Begin
  N := EvRuns[Idx].N;
  EvDefs[N].LastRun := EvRuns[Idx].Started;
  EvDefs[N].LastResult := EvRuns[Idx].Result;
  Log('events: ' + EvName(N) + ' ended (' + IntToStr(EvRuns[Idx].Result) + ')');
  Delete(EvRuns, Idx, 1);
  EvStateDirty := True;
  End;


Procedure EvStartScript(Idx: Integer);
  {After the action of an event with an errorlevel: events.sh in the BBS directory, with the errorlevel, the event
   number and the result of the action}
  Var
    N: Integer;
    Path: String;
    P: TStringList;
    Pid: LongInt;

  Begin
  N := EvRuns[Idx].N;
  Path := EvBbsDir + 'events.sh';
  If mfFpAccess(Path, X_OK) <> 0 Then
    Begin
    If Not EvScriptWarned Then
      Log('events: ' + Path + ' is missing or not executable: the errorlevel of ' + EvName(N) + ' (and any other) is ignored');
    EvScriptWarned := True;
    EvEndRun(Idx);
    Exit;
    End;
  P := TStringList.Create;
  Try
    P.Add(IntToStr(EvDefs[N].EL));
    P.Add(IntToStr(N));
    P.Add(IntToStr(EvRuns[Idx].Result));
    Pid := SpawnEvent(Path, P, ['MKEVENT=' + IntToStr(N), 'MKERRORLEVEL=' + IntToStr(EvDefs[N].EL),
      'MKRESULT=' + IntToStr(EvRuns[Idx].Result)], True);
  Finally
    P.Free;
  End;
  If Pid <= 0 Then
    Begin
    EvEndRun(Idx);
    Exit;
    End;
  Log('events: ' + EvName(N) + ': events.sh ' + IntToStr(EvDefs[N].EL) + ' ' + IntToStr(N) + ' ' + IntToStr(EvRuns[Idx].Result));
  EvRuns[Idx].Pid := Pid;
  EvRuns[Idx].Phase := 2;
  EvRuns[Idx].Deadline := Now_ + Int64(EvTimeout(N)) * 60;
  EvRuns[Idx].TermAt := 0;
  End;


Function HubFailed(Idx: Integer; Rc: Integer): Boolean;
  {A hub pass (mk -G<id>) failed.  Codes 5 (hub not reached), 6 (login or transfer) and 7 (reply packet refused) are tried
   again after "retry" seconds (default 300, doubled each time, at most "retry-max", default 3600), up to "retries" times
   (default 3); then, or for another code, the "onfail" command of the map file runs with the id, the result and the number
   of tries.  True when a new try is waiting.}
  Var
    N, Retries, Wait, RetryMax, Retry, K: Integer;
    Job: Integer;
    Cmd: String;
    P: TStringList;
    Pid: LongInt;
    Prog: String;

  Begin
  HubFailed := False;
  N := EvRuns[Idx].N;
  Retries := StrToIntDef(HubSetting(N, 'retries', '3'), 3);
  Retry := StrToIntDef(HubSetting(N, 'retry', '300'), 300);
  RetryMax := StrToIntDef(HubSetting(N, 'retry-max', '3600'), 3600);
  If (Rc >= 5) And (Rc <= 7) And (EvRuns[Idx].Attempt < Retries) Then
    Begin
    Wait := Retry;
    For K := 1 To EvRuns[Idx].Attempt Do
      Wait := Wait * 2;
    If (Wait > RetryMax) Or (Wait < 1) Then
      Wait := RetryMax;
    Job := Length(EvQueue);
    SetLength(EvQueue, Job + 1);
    EvQueue[Job].N := N;
    EvQueue[Job].Due := EvNowLocal;
    EvQueue[Job].Expires := 0;
    EvQueue[Job].Kicked := 0;
    EvQueue[Job].Termed := False;
    EvQueue[Job].Warned := 0;
    EvQueue[Job].NotBefore := Now_ + Wait;
    EvQueue[Job].Attempt := EvRuns[Idx].Attempt + 1;
    Log('events: ' + EvName(N) + ' failed (' + IntToStr(Rc) + '), trying again in ' + IntToStr(Wait) + ' seconds (try ' +
      IntToStr(EvRuns[Idx].Attempt + 2) + ' of ' + IntToStr(Retries + 1) + ')');
    HubFailed := True;
    Exit;
    End;
  Log('events: ' + EvName(N) + ' failed (' + IntToStr(Rc) + ') after ' + IntToStr(EvRuns[Idx].Attempt + 1) + ' tr' +
    Copy('ies', 1, 3 * Ord(EvRuns[Idx].Attempt > 0)) + Copy('y', 1, Ord(EvRuns[Idx].Attempt = 0)));
  Cmd := HubSetting(N, 'onfail', '');
  If Cmd <> '' Then
    Begin
    P := TStringList.Create;
    Try
      SplitCmd(Cmd, P);
      If P.Count > 0 Then
        Begin
        Prog := P[0];
        P.Delete(0);
        If (Not HasDir(Prog)) And (EvBbsDir <> '') And mfFileExists(EvBbsDir + Prog) Then
          Prog := EvBbsDir + Prog
        Else If Not HasDir(Prog) Then
          Prog := ResolveProg(Prog);
        P.Add(Trim(EvDefs[N].Cmd));
        P.Add(IntToStr(Rc));
        P.Add(IntToStr(EvRuns[Idx].Attempt + 1));
        Pid := SpawnEvent(Prog, P, ['MKEVENT=' + IntToStr(N), 'MKRESULT=' + IntToStr(Rc)], True);
        Log('events: ' + EvName(N) + ': onfail ' + Prog + ' ' + Trim(EvDefs[N].Cmd) + ' ' + IntToStr(Rc));
        End;
    Finally
      P.Free;
    End;
    End;
  End;


Procedure EvActionDone(Idx: Integer; Rc: Integer);
  Begin
  EvRuns[Idx].Result := Rc;
  EvRuns[Idx].Pid := 0;
  If (EvDefs[EvRuns[Idx].N].Action = 3) And (Rc <> 0) And (EvRuns[Idx].Phase = 1) Then
    If HubFailed(Idx, Rc) Then
      Begin
      EvEndRun(Idx);                     {a new try is queued: no events.sh yet}
      Exit;
      End;
  If (EvDefs[EvRuns[Idx].N].EL > 0) And (EvRuns[Idx].Phase = 1) Then
    EvStartScript(Idx)
  Else
    EvEndRun(Idx);
  End;


Procedure EvStart(N: Integer; Attempt: Integer);
  Var
    Idx: Integer;
    P: TStringList;
    Prog, Msg: String;
    Pid: LongInt;
    Rc: Integer;

  Begin
  Idx := Length(EvRuns);
  SetLength(EvRuns, Idx + 1);
  EvRuns[Idx].N := N;
  EvRuns[Idx].Pid := 0;
  EvRuns[Idx].Phase := 1;
  EvRuns[Idx].Started := EvNowReal;
  EvRuns[Idx].Deadline := Now_ + Int64(EvTimeout(N)) * 60;
  EvRuns[Idx].TermAt := 0;
  EvRuns[Idx].Result := 0;
  EvRuns[Idx].Attempt := Attempt;
  Log('events: starting ' + EvName(N) + Copy(' (exclusive: the BBS is closed)', 1, 32 * Ord(EvIsExclusive(N))));
  Case EvDefs[N].Action Of
    1: Begin
       P := TStringList.Create;
       Try
         SplitCmd(EvDefs[N].Cmd, P);
         If P.Count = 0 Then
           Begin
           Log('events: ' + EvName(N) + ' has no command (give it one in mkconfig, Events)');
           EvActionDone(Idx, 1);
           Exit;
           End;
         Prog := P[0];
         P.Delete(0);
         If Not HasDir(Prog) Then
           Begin
           If HasDir(MkPath) And mfFileExists(ExtractFilePath(MkPath) + Prog) Then
             Prog := ExtractFilePath(MkPath) + Prog
           Else
             Prog := ResolveProg(Prog);
           End;
         Pid := SpawnEvent(Prog, P, ['MKEVENT=' + IntToStr(N), 'MKERRORLEVEL=' + IntToStr(EvDefs[N].EL)],
           (EvDefs[N].Flags And 2) <> 0);
       Finally
         P.Free;
       End;
       If Pid <= 0 Then
         EvActionDone(Idx, 127)
       Else
         EvRuns[Idx].Pid := Pid;
       End;
    4, 5, 6:
       Begin
       Rc := MailerDo(Copy('POLL HOLD FREE', 1 + 5 * (EvDefs[N].Action - 4), 4), Trim(EvDefs[N].Cmd), Msg);
       If Msg <> '' Then
         Log('events: ' + EvName(N) + ': ' + Msg);
       EvActionDone(Idx, Rc);
       End;
    3: Begin
       If Trim(EvDefs[N].Cmd) = '' Then
         Begin
         Log('events: ' + EvName(N) + ' has no hub (the id of its map file: set it in mkconfig, Events)');
         EvActionDone(Idx, 1);
         Exit;
         End;
       P := TStringList.Create;
       Try
         P.Add('-G' + Trim(EvDefs[N].Cmd));
         Pid := SpawnEvent(MkPath, P, ['MKEVENT=' + IntToStr(N)], True);
       Finally
         P.Free;
       End;
       If Pid <= 0 Then
         EvActionDone(Idx, 127)
       Else
         EvRuns[Idx].Pid := Pid;
       End;
    Else
      EvActionDone(Idx, 0);
  End;
  End;


Function EventPidEnded(Pid: LongInt; Status: LongInt): Boolean;
  {ReapChildren asks: was it the program of an event?}
  Var
    i, Rc: Integer;

  Begin
  EventPidEnded := False;
  For i := 0 To High(EvRuns) Do
    If (EvRuns[i].Pid = Pid) And (Pid > 0) Then
      Begin
      EventPidEnded := True;
      If Status >= 0 Then
        Rc := Status
      Else
        Rc := -1;
      If (EvRuns[i].TermAt > 0) And (Rc <> 0) Then
        Rc := -1;
      If EvRuns[i].Phase = 2 Then
        Begin
        Log('events: ' + EvName(EvRuns[i].N) + ': events.sh ended (' + IntToStr(Rc) + ')');
        EvRuns[i].Pid := 0;
        EvEndRun(i);
        End
      Else
        EvActionDone(i, Rc);
      Exit;
      End;
  End;


Procedure KickNode(Node: Integer);
  {The sysop's K of mkmon: the caller is disconnected}
  Var
    S: LongInt;
    C: Char;

  Begin
  S := EvSock(RunDir + '/node' + IntToStr(Node) + '.snoop');
  If S < 0 Then
    Exit;
  C := 'K';
  skSend(S, @C, 1);
  fdClose(S);
  End;


Procedure WarnNode(Node: Integer; Minutes: Integer);
  {An exclusive event waits for the callers: the caller is told (0 = only that; 1..255 = the call ends in that many minutes)}
  Var
    S: LongInt;
    B: Array[0..1] Of Char;
    Buf, Line: String;
    N: Integer;
    T: LongInt;
    Tmp: Array[0..1023] Of Char;

  Begin
  S := EvSock(RunDir + '/node' + IntToStr(Node) + '.snoop');
  If S < 0 Then
    Exit;
  B[0] := 'E';
  B[1] := Chr(Minutes);
  skSend(S, @B, 2);
  Buf := '';
  T := Now_ + 2;                        {stay until the node has answered: a monitor that leaves at once is dropped with its commands}
  While (Pos('Caller told', Buf) = 0) And (Now_ <= T) Do
    Begin
    If fdWait(S, 200) Then
      Begin
      N := fdRead(S, @Tmp, SizeOf(Tmp));
      If N <= 0 Then
        Break;
      SetLength(Line, N);
      Move(Tmp[0], Line[1], N);
      Buf := Copy(Buf + Line, Length(Buf + Line) - 300, 400);
      End;
    End;
  fdClose(S);
  End;


Procedure EvWriteInfo(RealNow: Int64);
  {events.info in the run directory: what mkmon shows (rewritten when it changed)}
  Var
    L: TStringList;
    n, k: Integer;
    St, Cmd, Info: String;
    Nx: LongInt;
    T: Int64;
    F: Text;

  Begin
  T := EvNowLocal;
  L := TStringList.Create;
  Try
    L.Add('# written by mklisten for mkmon');
    L.Add('now=' + IntToStr(EvNowReal));
    L.Add('blocked=' + IntToStr(Ord(EventsBlockLogins)));
    L.Add('queue=' + IntToStr(Length(EvQueue)));
    L.Add('running=' + IntToStr(Length(EvRuns)));
    L.Add('callers=' + IntToStr(CallerCount));
    For n := 1 To MaxEv Do
      If EvDefs[n].Defined Then
        Begin
        St := 'idle';
        If EvDefs[n].Status <> 1 Then
          St := 'disabled';
        For k := 0 To High(EvQueue) Do
          If EvQueue[k].N = n Then
            Begin
            If EvQueue[k].NotBefore > RealNow Then St := 'retry' Else St := 'waiting';
            End;
        If EvRunning(n) Then
          St := 'running';
        Cmd := EvDefs[n].Cmd;
        Case EvDefs[n].Action Of
          1: Cmd := 'run ' + Cmd;
          3: Cmd := 'hub ' + Cmd;
          4: Cmd := 'poll ' + Cmd;
          5: Cmd := 'hold ' + Cmd;
          6: Cmd := 'free ' + Cmd;
          Else
            If EvDefs[n].EL > 0 Then Cmd := 'errorlevel only' Else Cmd := '';
        End;
        Nx := -1;
        If EvDefs[n].Status = 1 Then
          Nx := MKEvent.MinutesToNext(EvDefs[n].Minutes, EvDefs[n].Days, T);
        L.Add('E' + #9 + IntToStr(n) + #9 + IntToStr(EvDefs[n].Status) + #9 + IntToStr(EvDefs[n].Minutes) + #9 + IntToStr(EvDefs[n].Days) +
          #9 + St + #9 + IntToStr(Ord(EvIsExclusive(n))) + #9 + IntToStr(Nx) + #9 + IntToStr(EvDefs[n].LastRun) + #9 +
          IntToStr(EvDefs[n].LastResult) + #9 + IntToStr(EvDefs[n].EL) + #9 + StringReplace(Cmd, #9, ' ', [rfReplaceAll]));
        End;
    Info := L.Text;
  Finally
    L.Free;
  End;
  If Info = EvLastInfo Then
    Exit;
  EvLastInfo := Info;
  mfAssign(F, RunDir + '/events.info.new');
  {$I-}
  mfRewrite(F);
  If IoResult = 0 Then
    Begin
    Write(F, Info);
    Close(F);
    mfRenameFile(RunDir + '/events.info.new', RunDir + '/events.info');
    End;
  {$I+}
  If IoResult <> 0 Then;
  End;


Procedure EvReadCommands;
  {events.cmd in the run directory: "RUN n" lines from mkmon (run an event now); the file is taken away}
  Var
    L: TStringList;
    i, n, Job: Integer;
    Line: String;

  Begin
  If Not mfFileExists(RunDir + '/events.cmd') Then
    Exit;
  L := TStringList.Create;
  Try
    Try
      mfLoadList(L, RunDir + '/events.cmd');
    Except
    End;
    mfDeleteFile(RunDir + '/events.cmd');
    For i := 0 To L.Count - 1 Do
      Begin
      Line := Trim(L[i]);
      If Copy(UpperCase(Line), 1, 4) = 'RUN ' Then
        Begin
        n := StrToIntDef(Trim(Copy(Line, 5, 10)), 0);
        If (n >= 1) And (n <= MaxEv) And EvDefs[n].Defined Then
          Begin
          Log('events: ' + EvName(n) + ' is run now (asked for by the sysop monitor)');
          Job := Length(EvQueue);
          SetLength(EvQueue, Job + 1);
          EvQueue[Job].N := n;
          EvQueue[Job].Due := EvNowLocal;
          EvQueue[Job].Expires := 0;
          EvQueue[Job].Kicked := 0;
          EvQueue[Job].Termed := False;
          EvQueue[Job].Warned := 0;
          EvQueue[Job].NotBefore := 0;
          EvQueue[Job].Attempt := 0;
          End;
        End;
      End;
  Finally
    L.Free;
  End;
  End;


Procedure EventsTick;
  Var
    T, RealNow: Int64;
    i, n, k: Integer;
    Runs: Word;
    NewDue, Latest: Int64;
    Sig: String;
    Idx: Integer;
    Stop: Boolean;
    Msg: String;

  Begin
  If Not EvOn Then
    Exit;
  RealNow := Now_;
  If (RealNow >= EvNextLoad) Or SyncNow Then
    Begin
    EvNextLoad := RealNow + EvInterval;
    Sig := EvSig;
    If (Sig <> EvLastSig) Or EvLoadFailed Or (Not EvLoaded) Then
      Begin
      EvLastSig := Sig;
      EvLoad;
      If Not EvLoadFailed Then
        EvLoaded := True;
      End;
    End;
  If Not EvLoaded Then
    Exit;
  EvReadCommands;
  T := EvNowLocal;
  { new occurrences }
  For n := 1 To MaxEv Do
    If EvDefs[n].Defined Then
      Begin
      If (EvDefs[n].Status <> 1) Or (Not EvDefs[n].Seen) Then
        Begin
        EvDefs[n].LastDue := T;               {nothing counts as missed before it was seen enabled}
        EvDefs[n].Seen := EvDefs[n].Status = 1;
        If EvDefs[n].Status = 1 Then EvStateDirty := True;
        Continue;
        End;
      MKEvent.Decide(EvDefs[n].Late, EvDefs[n].LateMin, EvDefs[n].LateMax, EvDefs[n].Minutes, EvDefs[n].Days,
        EvDefs[n].LastDue, T, Runs, NewDue, Latest);
      If NewDue <> EvDefs[n].LastDue Then
        Begin
        EvDefs[n].LastDue := NewDue;
        EvStateDirty := True;
        End;
      If Runs > 0 Then
        Begin
        Msg := 'events: ' + EvName(n) + ' is due';
        If T - Latest > MKEvent.OnTimeSecs Then
          Msg := Msg + ' (late)';
        If Runs > 1 Then
          Msg := Msg + ', ' + IntToStr(Runs) + ' runs for the missed times';
        Log(Msg);
        For k := 1 To Runs Do
          Begin
          SetLength(EvQueue, Length(EvQueue) + 1);
          EvQueue[High(EvQueue)].N := n;
          EvQueue[High(EvQueue)].Due := Latest;
          EvQueue[High(EvQueue)].Expires := MKEvent.ExpiresAt(EvDefs[n].Late, EvDefs[n].LateMin, Latest);
          EvQueue[High(EvQueue)].Kicked := 0;
          EvQueue[High(EvQueue)].Termed := False;
          EvQueue[High(EvQueue)].Warned := 0;
          EvQueue[High(EvQueue)].NotBefore := 0;
          EvQueue[High(EvQueue)].Attempt := 0;
          End;
        End;
      End;
  { runs that took too long }
  For i := High(EvRuns) DownTo 0 Do
    If (EvRuns[i].Pid > 0) And (RealNow > EvRuns[i].Deadline) Then
      Begin
      If EvRuns[i].TermAt = 0 Then
        Begin
        Log('events: ' + EvName(EvRuns[i].N) + ' took more than ' + IntToStr(EvTimeout(EvRuns[i].N)) + ' minutes, stopping it');
        spStop(EvRuns[i].Pid, False);
        EvRuns[i].TermAt := RealNow;
        End
      Else If RealNow - EvRuns[i].TermAt > 10 Then
        Begin
        spStop(EvRuns[i].Pid, True);
        EvRuns[i].TermAt := RealNow;
        End;
      End;
  { what has waited too long is dropped }
  For i := High(EvQueue) DownTo 0 Do
    If (EvQueue[i].Expires > 0) And (T > EvQueue[i].Expires) Then
      Begin
      Log('events: ' + EvName(EvQueue[i].N) + ' could not start in time and is skipped');
      Delete(EvQueue, i, 1);
      End;
  { start what can start, in order }
  i := 0;
  Stop := False;
  While (i <= High(EvQueue)) And (Not Stop) Do
    Begin
    n := EvQueue[i].N;
    If EvQueue[i].NotBefore > RealNow Then
      Inc(i)                                   {a hub pass waiting to try again}
    Else If EvIsExclusive(n) Then
      Begin
      If (Length(EvRuns) > 0) Then
        Stop := True                           {it waits for the others; nothing behind it starts}
      Else If CallerCount > 0 Then
        Begin
        If EvQueue[i].Warned = 0 Then
          Begin                                {the callers who are online are told}
          For k := 0 To High(Children) Do
            If Children[k].Node > 0 Then
              If (EvDefs[n].Forced = 1) And (EvWarn > 0) Then
                WarnNode(Children[k].Node, EvWarn)
              Else
                WarnNode(Children[k].Node, 0);
          EvQueue[i].Warned := RealNow;
          Log('events: ' + EvName(n) + ' is waiting: the callers are told');
          End;
        If EvDefs[n].Forced = 1 Then
          Begin
          If (EvQueue[i].Kicked = 0) And (RealNow - EvQueue[i].Warned >= EvWarn * 60) Then
            Begin
            Log('events: ' + EvName(n) + ' is forced: disconnecting the callers');
            For k := 0 To High(Children) Do
              If Children[k].Node > 0 Then
                KickNode(Children[k].Node);
            EvQueue[i].Kicked := RealNow;
            End
          Else If (EvQueue[i].Kicked > 0) And (Not EvQueue[i].Termed) And (RealNow - EvQueue[i].Kicked > 15) Then
            Begin
            For k := 0 To High(Children) Do
              If Children[k].Node > 0 Then
                spStop(Children[k].Pid, False);
            EvQueue[i].Termed := True;
            End;
          End;
        Stop := True;
        End
      Else If EvRunning(n) Then
        Stop := True
      Else
        Begin
        Idx := EvQueue[i].Attempt;
        Delete(EvQueue, i, 1);
        EvStart(n, Idx);
        Stop := True;
        End;
      End
    Else
      Begin
      If EvRunning(n) Then
        Inc(i)                                 {an event never overlaps itself}
      Else If (Length(EvRuns) >= EvParallel) Then
        Stop := True
      Else
        Begin
        k := 0;
        Idx := 0;
        While Idx <= High(EvRuns) Do
          Begin
          If EvIsExclusive(EvRuns[Idx].N) Then k := 1;
          Inc(Idx);
          End;
        If k = 1 Then
          Stop := True
        Else
          Begin
          Idx := EvQueue[i].Attempt;
          Delete(EvQueue, i, 1);
          EvStart(n, Idx);
          End;
        End;
      End;
    End;
  If EvStateDirty Then
    EvWriteState;
  EvWriteInfo(RealNow);
  End;


Procedure NoteFailedLogon(Const Addr: String); Forward;


Procedure ReapChildren;
  Var
    Pid, Status: LongInt;
    i, j: Integer;
    How: String;

  Begin
  Repeat
    If Not spReap(Pid, Status) Then
      Exit;
    If (Pid = ScanPid) And (ScanPid > 0) Then
      Begin
      ScanPid := 0;
      Continue;
      End;
    If EventPidEnded(Pid, Status) Then
      Continue;
    If (Pid = MailerPid) And (MailerPid > 0) Then
      Begin
      MailerEnded(HowEnded(Status));
      Continue;
      End;
    For i := 0 To High(Children) Do
      If Children[i].Pid = Pid Then
        Begin
        How := HowEnded(Status);
        If Children[i].Node > 0 Then
          Begin
          Log('node ' + IntToStr(Children[i].Node) + ' ended (' + How + ') ' +
            Children[i].Addr);
          If (Status = 88) And (Not Ports[Children[i].PortNo].Sysop) Then
            NoteFailedLogon(Children[i].Addr);
          mfDeleteFile(RunDir + '/node' + IntToStr(Children[i].Node) + '.info');
          mfDeleteFile(RunDir + '/node' + IntToStr(Children[i].Node) + '.snoop');
          End
        Else If Ports[Children[i].PortNo].Api Then
          Begin
          Log('api request ended (' + How + ') ' + Children[i].Addr);
          If Status = 88 Then
            NoteFailedLogon(Children[i].Addr);      {a token that was not good counts as a failed log-on}
          End
        Else
          Log('sysop monitor ended (' + How + ') ' + Children[i].Addr);
        For j := i To High(Children) - 1 Do
          Children[j] := Children[j + 1];
        SetLength(Children, Length(Children) - 1);
        Break;
        End;
  Until False;
  End;


Procedure StartChild(Client: LongInt; PortNo, Node: Integer; Const Addr: String);
  Var
    P: TPort;
    S: TSpawn;
    Args, EnvS, L: TStringList;
    Pid: LongInt;
    i, j, k: Integer;
    Name: String;
    W: String;
    Over: Boolean;

  Begin
  P := Ports[PortNo];
  Args := TStringList.Create;
  EnvS := TStringList.Create;
  L := TStringList.Create;
  Try
    If P.Sysop Then
      Args.Add(MonPath)
    Else If P.Api Then
      Args.Add(ApiPath)
    Else
      Begin
      Args.Add(MkPath);
      Args.Add('-N' + IntToStr(Node));
      i := EvMinutesToExclusive;                 {the call ends before the next exclusive event (mk -T)}
      If (i >= 1) And (i <= 1440) Then
        Args.Add('-T' + IntToStr(i));
      End;
    If Not P.Api Then
      Args.Add('-S' + UpperCase(P.SType));
    If (P.Baud > 0) And (Not P.Sysop) And (Not P.Api) Then
      Args.Add('-B' + IntToStr(P.Baud));
    If P.Proxy Then
      Args.Add('-H');
    If P.Tls Then
      Args.Add('-Y');
    If (Not P.Sysop) And (Not P.Api) And (P.Charset <> 'auto') Then
      Args.Add('-U' + UpperCase(P.Charset));
    Args.Add('-A' + Addr);
    W := Trim(P.Args);
    While W <> '' Do
      Begin
      k := Pos(' ', W);
      If k = 0 Then
        k := Length(W) + 1;
      Args.Add(Copy(W, 1, k - 1));
      W := Trim(Copy(W, k + 1, 1000));
      End;
    spEnvironment(L);                         {our environment, overridden by the port's}
    For i := 0 To L.Count - 1 Do
      Begin
      W := L[i];
      Over := False;
      Name := Copy(W, 1, Pos('=', W));
      For j := 0 To P.Env.Count - 1 Do
        If EnvIs(P.Env[j], Name) Then
          Over := True;
      If Not Over Then
        EnvS.Add(W);
      End;
    For j := 0 To P.Env.Count - 1 Do
      EnvS.Add(P.Env[j]);
    EnvS.Add('MKRUN=' + RunDir);
    EnvS.Add('MKPORT=' + IntToStr(P.Port));
    If P.Label_ <> '' Then
      EnvS.Add('MKLABEL=' + P.Label_)
    Else If P.Sysop Then
      EnvS.Add('MKLABEL=sysop')
    Else If P.Api Then
      EnvS.Add('MKLABEL=api' + Copy('-tls', 1, 4 * Ord(P.Tls)))
    Else If P.Tls Then
      EnvS.Add('MKLABEL=' + P.SType + '-tls')
    Else
      EnvS.Add('MKLABEL=' + P.SType);
    If P.Tls Then
      Begin
      EnvS.Add('MK_TLS_CERT=' + TlsCert);
      EnvS.Add('MK_TLS_KEY=' + TlsKey);
      End;
    If P.Sysop Then
      Begin
      EnvS.Add('MKMON_PASSWORD=' + P.Password);
      EnvS.Add('MKMON_MK=' + MkPath);                {for the L key: mk -L on this node}
      If LocalNode > 0 Then
        EnvS.Add('MKMON_NODE=' + IntToStr(LocalNode));
      End;
    spInit(S);
    If P.Sysop Then
      S.Prog := MonPath
    Else If P.Api Then
      S.Prog := ApiPath
    Else
      S.Prog := MkPath;
    S.Args := Args;
    S.Env := EnvS;
    S.Dir := WorkDir;
    S.CloseFds := PortFds;
    S.NewSession := True;
    S.StdIn := Client;
    S.StdOut := Client;
    If LogFd >= 0 Then
      S.StdErr := LogFd;
    Pid := spStart(S);
  Finally
    Args.Free;
    EnvS.Free;
    L.Free;
  End;
  fdClose(Client);
  If Pid < 0 Then
    Begin
    Log(spError);
    Exit;
    End;
  SetLength(Children, Length(Children) + 1);
  Children[High(Children)].Pid := Pid;
  Children[High(Children)].Node := Node;
  Children[High(Children)].PortNo := PortNo;
  Children[High(Children)].Addr := Addr;
  Children[High(Children)].Started := MKUnixTime;
  If Node > 0 Then
    WriteNodeInfo(Children[High(Children)]);
  If P.Sysop Then
    Log('sysop monitor on port ' + IntToStr(P.Port) + ' from ' + Addr + ' pid ' + IntToStr(Pid))
  Else If P.Api Then
    Log('api request on port ' + IntToStr(P.Port) + ' from ' + Addr + ' pid ' + IntToStr(Pid))
  Else
  Log('node ' + IntToStr(Node) + ' ' + P.SType + ':' + IntToStr(P.Port) + ' from ' +
    Addr + ' pid ' + IntToStr(Pid));
  End;


Procedure Refuse(Client: LongInt; Const Why: String; Const Addr: String; Const Msg: String = '');
  Var
    M: String;

  Begin
  Log('refused ' + Addr + ': ' + Why);
  If Msg <> '' Then
    M := #13#10 + Msg + #13#10
  Else
    M := #13#10 + BusyMsg + #13#10;
  fdWrite(Client, @M[1], Length(M));
  fdShutdown(Client);
  fdClose(Client);
  End;


Function GuardAllowed(Const Addr: String): Boolean;
  {the address is one that is never counted: listed in "allow", exactly or as a net (a.b.c.d/n, an IPv6 address and /n)}
  Var
    i: Integer;

  Begin
  GuardAllowed := False;
  For i := 0 To GuardAllow.Count - 1 Do
    If NetMatch(Addr, GuardAllow[i]) Then
      Exit(True);
  End;


Function Blocked(Const Addr: String): Boolean;
  {the address is blocked now; blocks that are over are dropped}
  Var
    i, j: Integer;
    Now: LongInt;

  Begin
  Blocked := False;
  Now := MKUnixTime;
  i := 0;
  While i <= High(BlockIp) Do
    Begin
    If BlockTo[i] <= Now Then
      Begin
      For j := i To High(BlockIp) - 1 Do
        Begin
        BlockIp[j] := BlockIp[j + 1];
        BlockTo[j] := BlockTo[j + 1];
        End;
      SetLength(BlockIp, Length(BlockIp) - 1);
      SetLength(BlockTo, Length(BlockTo) - 1);
      End
    Else
      Begin
      If BlockIp[i] = Addr Then
        Blocked := True;
      Inc(i);
      End;
    End;
  End;


Procedure NoteFailedLogon(Const Addr: String);
  {a caller from Addr failed to log on (mk ended with the errorlevel 88): counted; at "fails" of them within "window" seconds the address is blocked}
  Var
    i, j, n: Integer;
    Now: LongInt;

  Begin
  If (GuardFails <= 0) Or (Addr = '') Or GuardAllowed(Addr) Then
    Exit;
  Now := MKUnixTime;
  {what is older than the window goes}
  i := 0;
  While i <= High(GuardIp) Do
    If Now - GuardAt[i] > GuardWindow Then
      Begin
      For j := i To High(GuardIp) - 1 Do
        Begin
        GuardIp[j] := GuardIp[j + 1];
        GuardAt[j] := GuardAt[j + 1];
        End;
      SetLength(GuardIp, Length(GuardIp) - 1);
      SetLength(GuardAt, Length(GuardAt) - 1);
      End
    Else
      Inc(i);
  If Length(GuardIp) >= 2000 Then
    Exit;                              {a flood from many addresses: no more is kept}
  SetLength(GuardIp, Length(GuardIp) + 1);
  SetLength(GuardAt, Length(GuardAt) + 1);
  GuardIp[High(GuardIp)] := Addr;
  GuardAt[High(GuardAt)] := Now;
  n := 0;
  For i := 0 To High(GuardIp) Do
    If GuardIp[i] = Addr Then
      Inc(n);
  If (n >= GuardFails) And (Not Blocked(Addr)) Then
    Begin
    SetLength(BlockIp, Length(BlockIp) + 1);
    SetLength(BlockTo, Length(BlockTo) + 1);
    BlockIp[High(BlockIp)] := Addr;
    BlockTo[High(BlockTo)] := Now + GuardBlock;
    Log('loginguard: ' + Addr + ' is blocked for ' + IntToStr(GuardBlock) + ' seconds after ' + IntToStr(n) + ' failed log-ons');
    j := 0;                            {what it had counted is forgotten: the next count starts when the block is over}
    For i := 0 To High(GuardIp) Do
      If GuardIp[i] <> Addr Then
        Begin
        GuardIp[j] := GuardIp[i];
        GuardAt[j] := GuardAt[i];
        Inc(j);
        End;
    SetLength(GuardIp, j);
    SetLength(GuardAt, j);
    End;
  End;


Procedure PeekProxy(C: LongInt; Var Addr: String);
  {A port behind a front end ("proxy": true): the PROXY header comes first on the connection.  It is looked at (not read: mk reads it) to know the real
   address of the caller before a node is used, so that maxperip, the login guard, the log and mkmon have it.  Waits a second at most.}
  Var
    Buf: Array[0..255] Of Byte;
    N: LongInt;
    Tries: Integer;
    A: ShortString;
    R: Integer;

  Begin
  Tries := 0;
  Repeat
    If fdWait(C, 200) Then
      Begin
      N := skPeek(C, @Buf, SizeOf(Buf));
      If N <= 0 Then
        Exit;
      A := Addr;
      R := ProxyAddrFromBuf(Buf, N, A);
      If R = 1 Then
        Begin
        Addr := A;
        Exit;
        End;
      If R < 0 Then
        Exit;                            {not a PROXY header: mk refuses the connection}
      If N >= SizeOf(Buf) Then
        Exit;
      Sleep(20);                         {a part of the header: the rest follows}
      End;
    Inc(Tries);
  Until Tries >= 5;
  End;


Function BanLookup(Const Addr: String; Var Why: String): Boolean;
  {the address is on the ban list (banip.lst) and the entry is in force; the list is read again when the file has changed (looked at once a second)}
  Var
    Now: LongInt;
    St: Int64;
    Idx: LongInt;

  Begin
  Result := False;
  If BanPath = '' Then
    Exit;
  Now := MKUnixTime;
  If Now <> BanLastLook Then
    Begin
    BanLastLook := Now;
    St := BanFileStamp(BanPath);
    If St <> BanStamp Then
      Begin
      BanStamp := St;
      BanLoad(BanPath, BanEntries);
      Log('ban list ' + BanPath + ': ' + IntToStr(Length(BanEntries)) + ' entries');
      End;
    End;
  If BanFindIp(BanEntries, Addr, Idx) Then
    Begin
    Why := 'banned (' + BanEntries[Idx].Pattern + Copy(': ' + BanEntries[Idx].Reason, 1, 200 * Ord(BanEntries[Idx].Reason <> '')) + ')';
    Result := True;
    End;
  End;


Procedure Accept(PortNo: Integer);
  Var
    C: LongInt;
    Addr, BanWhy: String;
    Node: Integer;

  Begin
  C := skAccept(Ports[PortNo].Fd);
  If C < 0 Then
    Exit;
  skSetNonBlock(C, False);                {the program that gets it reads and writes in the plain way}
  Addr := NetPeer(C);
  If Ports[PortNo].Proxy Then
    Begin
    PeekProxy(C, Addr);
    Addr := NetNormalise(Addr);
    End;
  If (Not Ports[PortNo].Sysop) And BanLookup(Addr, BanWhy) Then
    Begin
    Refuse(C, BanWhy, Addr, BanMsg);
    Exit;
    End;
  If (Ports[PortNo].MaxPerIp > 0) And (CountFrom(PortNo, Addr) >= Ports[PortNo].MaxPerIp) Then
    Begin
    Refuse(C, 'too many callers from this address', Addr);
    Exit;
    End;
  If (GuardFails > 0) And (Not Ports[PortNo].Sysop) And Blocked(Addr) Then
    Begin
    Refuse(C, 'blocked after failed log-ons', Addr, GuardMsg);
    Exit;
    End;
  If (Not Ports[PortNo].Sysop) And (Not Ports[PortNo].Api) And EventsBlockLogins Then
    Begin
    Refuse(C, 'closed for an event', Addr, EvClosedMsg);
    Exit;
    End;
  If Ports[PortNo].Sysop Or Ports[PortNo].Api Then
    Node := 0
  Else
    Node := FreeNode(Ports[PortNo]);
  If (Node = 0) And (Not Ports[PortNo].Sysop) And (Not Ports[PortNo].Api) Then
    Begin
    Refuse(C, 'no free node on port ' + IntToStr(Ports[PortNo].Port), Addr);
    Exit;
    End;
  StartChild(C, PortNo, Node, Addr);
  End;


Procedure OnStop;
  Begin
  Stopping := True;
  End;


Procedure OnHup;
  Begin
  SyncNow := True;
  End;


Procedure MainLoop;
  Var
    Fds: TFdArr;
    Ready: Array Of Boolean;
    i: Integer;
    R: LongInt;
    LastStat, Tick: Int64;
    Status, LastStatus: String;

  Begin
  SetLength(Fds, Length(Ports));
  SetLength(Ready, Length(Ports));
  WdMs := SdWatchdogMs;
  LastBeat := 0;
  LastStat := 0;
  LastStatus := '';
  If SdActive Then
    Begin
    SdNotify('READY=1' + #10 + 'STATUS=listening on ' + IntToStr(Length(Ports)) + ' port(s)');
    If WdMs > 0 Then
      Log('systemd watchdog: a heartbeat every ' + IntToStr(WdMs Div 2000) + ' s or less')
    Else
      Log('systemd notified: ready');
    End;
  sigHandle(@OnStop, @OnHup);
  While Not Stopping Do
    Begin
    For i := 0 To High(Ports) Do
      Fds[i] := Ports[i].Fd;
    R := skWaitAny(Fds, Ready, 1000);
    ReapChildren;
    MailerTick;
    EventsTick;
    If SdActive Then
      Begin
      Beat;
      Tick := GetTickCount64;
      If Tick - LastStat >= 10000 Then
        Begin
        LastStat := Tick;
        Status := 'STATUS=' + IntToStr(Length(Children)) + ' caller(s) on ' + IntToStr(Length(Ports)) + ' port(s)';
        If Status <> LastStatus Then
          SdNotify(Status);
        LastStatus := Status;
        End;
      End;
    If R > 0 Then
      For i := 0 To High(Ports) Do
        If Ready[i] Then
          Accept(i);
    End;
  If SdActive Then
    SdNotify('STOPPING=1');
  StopMailer;
  Log('stopping (' + IntToStr(Length(Children)) + ' callers stay connected)');
  For i := 0 To High(Ports) Do
    If Ports[i].Fd >= 0 Then
      fdClose(Ports[i].Fd);
  End;


Var
  i: Integer;
  S, Why: String;
  F: Text;

Begin
  i := 1;
  While i <= ParamCount Do
    Begin
    S := ParamStr(i);
    If S = '-c' Then
      Begin
      Inc(i);
      If i > ParamCount Then
        Die('-c needs a file name');
      CfgFile := ParamStr(i);
      End
    Else If S = '-f' Then Foreground := True
    Else If S = '-d' Then Foreground := False
    Else If S = '-t' Then TestOnly := True
    Else
      Begin
      WriteLn('usage: mklisten [-f] [-d] [-t] [-c configfile]');
      Halt(2);
      End;
    Inc(i);
    End;
  GuardAllow := TStringList.Create;
  GuardAllow.Add('127.0.0.1');
  GuardAllow.Add('::1');
  LoadConfig;
  If TestOnly Then
    Begin
    WriteLn('mklisten: ', CfgFile, ' ok, ', Length(Ports), ' port(s)');
    WriteLn('  mk:    ', MkPath, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(MkPath)), 11));
    For i := 0 To High(Ports) Do
      If Ports[i].Bind = '::' Then
        WriteLn('  port ', Ports[i].Port, ': IPv4 and IPv6', Copy(' (this system has no IPv6: IPv4 only)', 1, 36 * Ord(Not NetHasIPv6)))
      Else
        Begin
        WriteLn('  port ', Ports[i].Port, ': ', Ports[i].Bind, ' only (IPv', NetFamily(Ports[i].Bind), ')');
        If (NetFamily(Ports[i].Bind) = 6) And (Not NetHasIPv6) Then
          WriteLn('  WARNING: port ', Ports[i].Port, ' is bound to the IPv6 address ', Ports[i].Bind, ' and this system has no IPv6: the port cannot be opened');
        End;
    For i := 0 To High(Ports) Do
      If Ports[i].Api Then
        Begin
        WriteLn('  mkapi: ', ApiPath, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(ApiPath)), 11));
        Break;
        End;
    For i := 0 To High(Ports) Do
      If Ports[i].Sysop Then
        Begin
        WriteLn('  mkmon: ', MonPath, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(MonPath)), 11));
        Break;
        End;
    If MailerOn Then
      Begin
      WriteLn('  mailer: ', MailBink, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(MailBink)), 11));
      WriteLn('          ', MailCfgTool, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(MailCfgTool)), 11));
      WriteLn('          settings ', MailSettings, ' (made from ', MailConfig, ')');
      If MailScan > 0 Then
        WriteLn('          tosser scan every ', MailScan, ' s: ', MailToss, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(MailToss)), 11));
      End;
    For i := 0 To High(Ports) Do
      If Ports[i].Tls Then
        Begin
        If TlsCheckServer(TlsCert, TlsKey, Why) Then
          WriteLn('  TLS: native TLS is ready (', TlsCert, '), used by port ', Ports[i].Port)
        Else
          WriteLn('  TLS: port ', Ports[i].Port, ' would NOT be opened: ', TlsWhere(Why));
        End;
    If GuardFails > 0 Then
      Begin
      WriteLn('  login guard: ', GuardFails, ' failed log-ons within ', GuardWindow, ' s block the address for ', GuardBlock, ' s; never blocked: ', Trim(StringReplace(GuardAllow.Text, #10, ' ', [rfReplaceAll])));
      End
    Else
      WriteLn('  login guard: off');
    If EvOn Then
      Begin
      WriteLn('  events: ', EvTool, ' ', Copy('(NOT FOUND)', 1 + 11 * Ord(mfFileExists(EvTool)), 11));
      WriteLn('          configuration ', EvConfig, ', at most ', EvParallel, ' at once');
      End;
    Halt(0);
    End;
  If MailLogPath <> '' Then
    Begin
    MailLogFd := mfFpOpen(MailLogPath, mfO_WRONLY Or mfO_CREAT Or mfO_APPEND, &640);
    If MailLogFd < 0 Then
      Die('cannot open log file ' + MailLogPath);
    {$IFDEF UNIX}
    If (fpGetUid = 0) And (RunUser <> '') Then
      mfFpChown(MailLogPath, GetUserID(RunUser), TGid(-1));
    {$ENDIF}
    End;
  If LogPath <> '' Then
    Begin
    LogFd := mfFpOpen(LogPath, mfO_WRONLY Or mfO_CREAT Or mfO_APPEND, &640);
    If LogFd < 0 Then
      Die('cannot open log file ' + LogPath + ' (the "logfile" setting of ' + CfgFile + '): its folder must exist and be writable by the user that starts mklisten');
    {$IFDEF UNIX}
    If (fpGetUid = 0) And (RunUser <> '') Then
      mfFpChown(LogPath, GetUserID(RunUser), TGid(-1));
    {$ENDIF}
    End;
  OpenListeners;
  {$IFDEF UNIX}
  If Not Foreground Then
    Daemonize;
  {$ENDIF}
  If PidPath <> '' Then
    Begin
    mfAssign(F, PidPath);
    {$I-}
    mfRewrite(F);
    WriteLn(F, MKProcessID);
    Close(F);
    {$I+}
    If IOResult <> 0 Then ;
    End;
  {$IFDEF UNIX}
  DropPrivileges;
  {$ENDIF}
  CheckTlsPorts;
  PrepareRunDir;
  MainLoop;
  If PidPath <> '' Then
    mfDeleteFile(PidPath);
End.
