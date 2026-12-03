{ SPDX-License-Identifier: GPL-3.0-or-later }
Program FdTest;
{ The comm session on descriptors (MKComFd, MKFdIO): over a TCP connection and over a pipe; a caller that hangs up; a read that has to wait.
  Built for Linux and for Windows (under wine); the same results are expected on both. }

{$MODE OBJFPC}
{$H+}

Uses SysUtils, MKFdIO, MKComFd, MKSock, MKNet
  {$IFDEF UNIX}, BaseUnix{$ELSE}, Windows{$ENDIF};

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


Function Send(Var C: FdComObj; Const Txt: String): Boolean;
  Var
    S: String;

  Begin
  S := Txt;
  Send := C.SendBlock(S[1], Length(S)) = Length(S);
  C.FlushOut;
  End;


Function Recv(Var C: FdComObj; N: Integer): String;
  { N characters, waiting up to 3 seconds for them }
  Var
    R: String;
    T: Integer;

  Begin
  R := '';
  T := 0;
  While (Length(R) < N) And (T < 60) Do
    Begin
    If C.WaitForChar(50) Then
      R := R + C.GetChar
    Else
      Inc(T);
    End;
  Recv := R;
  End;


Procedure Both(Const Name: String; InA, OutA, InB, OutB: LongInt; CloseThem: Boolean);
  Var
    A, B: FdComObj;
    T: Integer;
    Up: Boolean;

  Begin
  A.InitFd(InA, OutA);
  B.InitFd(InB, OutB);
  A.CloseFds := CloseThem;
  B.CloseFds := CloseThem;
  Check(A.OpenSession And B.OpenSession, Name + ': sessions open');
  Check(B.InEmpty, Name + ': nothing to read yet');
  Check(B.PeekChar = #0, Name + ': peek with nothing there');
  Check(Not B.WaitForChar(100), Name + ': WaitForChar times out');
  Check(Send(A, 'hello'), Name + ': send');
  Check(Recv(B, 5) = 'hello', Name + ': the other end reads what was sent');
  Check(Send(A, 'abc'), Name + ': send again');
  Check(B.WaitForChar(2000) And (B.PeekChar = 'a'), Name + ': peek sees the next character');
  Check(Recv(B, 3) = 'abc', Name + ': and it is not lost by the peek');
  Check(Send(B, 'back'), Name + ': the answer goes the other way');
  Check(Recv(A, 4) = 'back', Name + ': and arrives');
  Check(B.GetCarrier, Name + ': the caller is there');
  A.Hangup;
  Up := True;
  T := 0;
  While Up And (T < 60) Do
    Begin
    Up := B.GetCarrier;
    If Up Then
      Sleep(50);
    Inc(T);
    End;
  Check(Not Up, Name + ': the other end hung up: no carrier');
  B.Hangup;
  End;


Var
  L, C, S: LongInt;
  Err: String;
  Port: Word;
  N: Integer;
  PA, PB: LongInt;     { the two pipes: (read, write) }
  {$IFDEF UNIX}
  P1, P2: TFilDes;
  {$ELSE}
  R1, W1, R2, W2: THandle;
  {$ENDIF}

Begin
Port := 43000 + (GetProcessID Mod 2000);
If NetListen('127.0.0.1', Port, L, Err) And NetConnect('127.0.0.1', Port, 3000, C, Err) Then
  Begin
  S := -1;
  N := 0;
  While (S < 0) And (N < 50) Do
    Begin
    If skWait(L, False, 100) Then
      S := skAccept(L);
    Inc(N);
    End;
  Check(S >= 0, 'tcp: accepted');
  If S >= 0 Then
    Begin
    Both('tcp', C, C, S, S, True);
    End;
  skClose(L);
  End
Else
  Check(False, 'tcp: a connection on the loopback: ' + Err);

{ two pipes: what A writes B reads and the other way }
{$IFDEF UNIX}
If (fpPipe(P1) = 0) And (fpPipe(P2) = 0) Then
  Begin
  Both('pipe', P2[0], P1[1], P1[0], P2[1], True);   { A reads P2, writes P1; B reads P1, writes P2 }
  End
Else
  Check(False, 'pipe: made');
{$ELSE}
If CreatePipe(R1, W1, Nil, 0) And CreatePipe(R2, W2, Nil, 0) Then
  Both('pipe', LongInt(R2), LongInt(W1), LongInt(R1), LongInt(W2), True)
Else
  Check(False, 'pipe: made');
{$ENDIF}
WriteLn('failures: ', Fails);
If Fails > 0 Then
  Halt(1);
End.
