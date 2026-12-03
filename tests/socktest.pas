{ SPDX-License-Identifier: GPL-3.0-or-later }
Program SockTest;
{ MKSock and MKNet over the loopback: a TCP connection (IPv4 and IPv6 when the computer has it), a Unix-domain socket, time-outs, a refused connection.
  Built for Linux and for Windows (under wine); the same results are expected on both.  usage: socktest <work dir> }

{$MODE OBJFPC}
{$H+}

Uses SysUtils, MKSock, MKNet, MKFile;

Var
  Fails: Integer = 0;

Procedure Check(Ok: Boolean; Const What: String);
  Begin
  If Ok Then
    WriteLn('ok   ', What)
  Else
    Begin
    WriteLn('FAIL ', What);
    Inc(Fails);
    End;
  End;


Function Pair(Const Bind, Host: String; Port: Word; Var L, C, S: LongInt): Boolean;
  { a listening socket, a client connected to it and the accepted socket }
  Var
    Err: String;
    N: Integer;

  Begin
  Pair := False;
  L := -1; C := -1; S := -1;
  If Not NetListen(Bind, Port, L, Err) Then
    Begin
    WriteLn('     (no listener on ', Bind, ': ', Err, ')');
    Exit;
    End;
  If Not NetConnect(Host, Port, 3000, C, Err) Then
    Begin
    WriteLn('     (no connection: ', Err, ')');
    skClose(L);
    Exit;
    End;
  N := 0;
  While (S < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      S := skAccept(L);
    Inc(N);
    End;
  Pair := S >= 0;
  End;


Procedure Talk(Const Name: String; L, C, S: LongInt);
  Var
    Buf: Array[0..63] Of Char;
    R: LongInt;
    M: String;

  Begin
  M := 'hello over ' + Name;
  Check(skSend(C, @M[1], Length(M)) = Length(M), Name + ': send');
  Check(skWait(S, False, 2000), Name + ': the accepted socket becomes readable');
  FillChar(Buf, SizeOf(Buf), 0);
  R := skRecv(S, @Buf[0], SizeOf(Buf));
  Check((R = Length(M)) And (StrPas(@Buf[0]) = M), Name + ': recv gets what was sent');
  Check(Not skWait(S, False, 100), Name + ': nothing more to read: skWait times out');
  skSetTimeouts(S, 200, 200);
  R := skRecv(S, @Buf[0], SizeOf(Buf));
  Check(R < 0, Name + ': a read with a time-out set fails when nothing comes');
  skSetTimeouts(S, 0, 0);
  skClose(C);
  Check(skWait(S, False, 2000), Name + ': the other end closed: readable');
  Check(skRecv(S, @Buf[0], SizeOf(Buf)) = 0, Name + ': the other end closed: recv gives 0');
  skClose(S);
  skClose(L);
  End;


Var
  L, C, S: LongInt;
  Port: Word;
  Work, P: String;
  Err: String;
  Hints: TSkAddrInfo;
  Res: PSkAddrInfo;
  B: Array[0..15] Of Byte;

Begin
If ParamCount < 1 Then
  Halt(2);
Work := ParamStr(1);
Port := 41000 + (GetProcessID Mod 2000);

If Pair('127.0.0.1', '127.0.0.1', Port, L, C, S) Then
  Talk('IPv4', L, C, S)
Else
  Check(False, 'IPv4 loopback connection');

If NetHasIPv6 Then
  Begin
  If Pair('::1', '::1', Port + 1, L, C, S) Then
    Talk('IPv6', L, C, S)
  Else
    Check(False, 'IPv6 loopback connection');
  End
Else
  WriteLn('skip IPv6 loopback (this computer has none)');

{ nothing listens: refused (or no answer) }
Check(Not NetConnect('127.0.0.1', Port + 2, 1500, C, Err), 'connect to a port nobody listens on fails');
Check(Err <> '', 'and says why: ' + Err);

{ Unix-domain sockets }
If Work[Length(Work)] <> DirectorySeparator Then
  Work := Work + DirectorySeparator;
P := Work + 's.sock';
L := skUnixListen(P, 2);
If (L < 0) And (skLastError = skEAfNoSupport) Then
  WriteLn('skip Unix-domain sockets (this system has none: Windows before 10, wine)')
Else
  Begin
  Check(L >= 0, 'unix socket: listen');
  If L >= 0 Then
    Begin
    C := skUnixConnect(P);
    Check(C >= 0, 'unix socket: connect');
    If C >= 0 Then
      Begin
      S := -1;
      If skWait(L, False, 2000) Then
        S := skAccept(L);
      Check(S >= 0, 'unix socket: accept');
      If S >= 0 Then
        Talk('unix', L, C, S)
      Else
        Begin
        skClose(C);
        skClose(L);
        End;
      End
    Else
      skClose(L);
    mfFpUnlink(P);
    End;
  End;
Check(skUnixConnect(Work + 'none.sock') < 0, 'unix socket: connect to a path nobody listens on fails');

{ the resolver and the address texts }
FillChar(Hints, SizeOf(Hints), 0);
Hints.ai_family := 0;
Hints.ai_socktype := 1;
Res := Nil;
Check((skGetAddrInfo('127.0.0.1', '80', @Hints, Res) = 0) And (Res <> Nil), 'getaddrinfo of a literal address');
If Res <> Nil Then
  skFreeAddrInfo(Res);
FillChar(B, SizeOf(B), 0);
Check((NetNormalise('::FFFF:1.2.3.4') = '1.2.3.4') Or (NetNormalise('::FFFF:1.2.3.4') = '::ffff:1.2.3.4'), 'address text of a mapped address: ' + NetNormalise('::FFFF:1.2.3.4'));
Check(NetNormalise('2001:DB8::1') = '2001:db8::1', 'address text in its short form');
WriteLn('failures: ', Fails);
If Fails > 0 Then
  Halt(1);
End.
