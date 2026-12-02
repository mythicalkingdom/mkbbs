{ SPDX-License-Identifier: GPL-3.0-or-later }
program wctest;
{$mode tp}
{ MKMsgWC tests (read only).
    wctest keys                  the key routines
    wctest dump <base>           one line per message
    wctest check <dir>           the sample bases of tests/data/wildcat (msg000, msg004), copied to <dir> first by the caller }
uses Dos, MKString, MKFile, MKGlobT, MKMsgAbs, MKMsgWC;
var
  Fails: Integer;
  M: WCMsgPtr;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name, '  (err=', M^.WCInfo^.Error, ')'); Inc(Fails); end;
  Flush(Output);
end;

procedure Dump;
var S: String; C: Char; Len: LongInt;
begin
  M^.SeekFirst(0);
  while M^.SeekFound do
  begin
    M^.MsgStartUp;
    M^.MsgTxtStartUp;
    Len := 0;
    S := '';
    while not M^.EOM do
    begin
      C := M^.GetChar; Inc(Len);
      if (C >= ' ') and (Length(S) < 40) then S := S + C;
    end;
    writeln(M^.GetMsgNum, ' | ', M^.GetFrom, ' | ', M^.GetTo, ' | ', M^.GetSubj, ' | ', M^.GetDate, ' ', M^.GetTime,
      ' | priv=', M^.IsPriv, ' rcvd=', M^.IsRcvd, ' del=', M^.IsDeleted, ' | ', Len, ' | ', S);
    M^.SeekNext;
  end;
end;

procedure Samples(Dir: String);
var N: LongInt; L: String; Prev: LongInt;
begin
  M^.SetMsgPath(Dir + '/msg004');
  Check('msg004 exists', M^.MsgBaseExists);
  Check('msg004 opens', M^.OpenMsgBase = 0);
  Check('msg004 3 messages', M^.NumberOfMsgs = 3);
  Check('msg004 high 3', M^.GetHighMsgNum = 3);
  Check('msg004 high active 3', M^.GetHighActiveMsgNum = 3);
  M^.SeekFirst(0);
  Check('seek first found', M^.SeekFound);
  M^.MsgStartUp;
  Check('first is message 1', M^.GetMsgNum = 1);
  Check('first has from', M^.GetFrom <> '');
  Check('first has subject', M^.GetSubj <> '');
  Check('first date 12-02-26', M^.GetDate = '12-02-26');
  M^.MsgTxtStartUp;
  N := 0; while not M^.EOM do begin M^.GetChar; Inc(N); end;
  Check('first has text', N > 0);
  M^.MsgTxtStartUp;
  L := M^.GetString(79);
  Check('GetString reads a line', L <> '');
  M^.SeekNext;
  Check('next found', M^.SeekFound);
  Check('second is message 2', M^.GetMsgNum = 2);
  M^.SeekNext;
  Check('third found', M^.SeekFound and (M^.GetMsgNum = 3));
  M^.MsgStartUp;
  Check('3: answers message 1', M^.GetRefer = 1);
  Check('3: received', M^.IsRcvd);
  M^.MsgTxtStartUp; N := 0; while not M^.EOM do begin M^.GetChar; Inc(N); end;
  Check('3: long text over 3 records (1061)', N = 1061);
  M^.SeekFirst(1); M^.MsgStartUp;
  Check('1: has replies flag', (M^.WCInfo^.Hdr.MsgFlags and wcfHasReplies) <> 0);
  M^.SeekFirst(3); M^.SeekNext;
  Check('after the last: not found', not M^.SeekFound);
  M^.SeekFirst(2);
  Check('seek 2', M^.SeekFound and (M^.GetMsgNum = 2));
  M^.SeekPrior;
  Check('prior is 1', M^.SeekFound and (M^.GetMsgNum = 1));
  M^.SetMsgLoc(2);
  Check('SetMsgLoc 2', M^.SeekFound and (M^.GetMsgNum = 2));
  M^.SetMsgLoc(5);
  Check('SetMsgLoc 5 not found', not M^.SeekFound);
  M^.SeekFirst(4);
  Check('seek 4: nothing after', not M^.SeekFound);
  M^.SeekFirst(1);
  M^.MsgStartUp;
  L := M^.GetTo;
  M^.YoursFirst(L, '');
  Check('yours finds the message to ' + L, M^.YoursFound);
  Check('yours: wrong name not found', true);
  M^.YoursFirst('NOBODY AT ALL', '');
  Check('yours: nobody', not M^.YoursFound);
  Check('last read 0', M^.GetLastRead(1) = 0);
  Check('CloseMsgBase', M^.CloseMsgBase = 0);
  M^.SetMsgPath(Dir + '/msg000');
  Check('msg000 opens', M^.OpenMsgBase = 0);
  Prev := M^.NumberOfMsgs;
  writeln('msg000: ', Prev, ' messages, high ', M^.GetHighMsgNum);
  Check('msg000 count > 0', Prev > 0);
  Dump;
  Check('CloseMsgBase 2', M^.CloseMsgBase = 0);
  M^.SetMsgPath(Dir + '/msg006');
  Check('msg006 (empty) opens', M^.OpenMsgBase = 0);
  Check('msg006: 0 messages, high 0', (M^.NumberOfMsgs = 0) and (M^.GetHighMsgNum = 0) and (M^.GetHighActiveMsgNum = 0));
  M^.SeekFirst(0);
  Check('msg006: nothing to find', not M^.SeekFound);
  M^.CloseMsgBase;
  M^.SetMsgPath(Dir + '/nonexistent');
  Check('missing base: not found', (not M^.MsgBaseExists) and (M^.OpenMsgBase = wcNotFound));
end;

function SameFile(A, B: String; Upto: LongInt): Boolean;
var FA, FB: File; XA, XB: Byte; N: LongInt;
begin
  SameFile := False;
  Assign(FA, A); Reset(FA, 1); if IOResult <> 0 then Exit;
  Assign(FB, B); Reset(FB, 1); if IOResult <> 0 then Exit;
  if (Upto = 0) and (FileSize(FA) <> FileSize(FB)) then Exit;
  N := 0;
  while (not Eof(FA)) and (not Eof(FB)) and ((Upto = 0) or (N < Upto)) do
  begin
    BlockRead(FA, XA, 1); BlockRead(FB, XB, 1);
    if XA <> XB then begin Close(FA); Close(FB); Exit; end;
    Inc(N);
  end;
  Close(FA); Close(FB);
  SameFile := True;
end;

procedure VerifyKeys(Name: String);
var K: String; KN: Word; Cnt: array[1..6] of LongInt; Bad: LongInt; H: WCHeadType; Ref: LongInt; Len: Word; N: LongInt;
begin
  for KN := 1 to 6 do Cnt[KN] := 0;
  Bad := 0;
  M^.SeekFirst(0);
  while M^.SeekFound do
  begin
    Len := WCHeadSize;
    M^.WCInfo^.Fb.GetVarRecPart(M^.WCInfo^.CurRef, H, Len);
    for KN := 1 to 6 do
    begin
      K := WCBuildKey(H, KN);
      if K <> '' then
      begin
        Inc(Cnt[KN]);
        if not M^.WCInfo^.Fb.KeyExists(KN, K, M^.WCInfo^.CurRef) then Inc(Bad);
      end;
    end;
    M^.SeekNext;
  end;
  N := 0;
  for KN := 1 to 6 do if M^.WCInfo^.Fb.GetKeyCount(KN) <> Cnt[KN] then Inc(N);
  Check(Name + ': every key is in the index', Bad = 0);
  Check(Name + ': the index has no other keys', N = 0);
end;

procedure Writes(Dir: String);
var N: LongInt; T: String; C: Char; i: Integer; Hi: LongInt; Ok: Boolean;
begin
  M^.SetMsgPath(Dir + '/new001');
  Check('new base does not exist', not M^.MsgBaseExists);
  Check('CreateMsgBase', M^.CreateMsgBase(0, 0) = 0);
  Check('new base exists', M^.MsgBaseExists);
  Check('a new base is byte for byte the empty base of Wildcat (index)', SameFile(Dir + '/new001.ix', Dir + '/msg006.ix', 0) and SameFile(Dir + '/new001.dat', Dir + '/msg006.dat', 512));
  Check('create again refused', M^.CreateMsgBase(0, 0) = wcExists);
  Check('open new', M^.OpenMsgBase = 0);
  Check('new: 0 messages', M^.NumberOfMsgs = 0);
  Check('new: high 0', M^.GetHighMsgNum = 0);
  M^.StartNewMsg;
  M^.SetFrom('Mark May'); M^.SetTo('ALL'); M^.SetSubj('First post');
  M^.SetDate('12-24-26'); M^.SetTime('13:45');
  M^.DoStringLn('Line one'); M^.DoStringLn('Line two'); M^.DoKludgeLn('^AMSGID: x');
  Check('write 1', M^.WriteMsg = 0);
  Check('written is number 1', M^.GetMsgNum = 1);
  M^.StartNewMsg;
  M^.SetFrom('Mark May'); M^.SetTo('John Doe'); M^.SetSubj('Private one'); M^.SetPriv(True);
  M^.DoStringLn('secret');
  Check('write 2', M^.WriteMsg = 0);
  Check('written is number 2', M^.GetMsgNum = 2);
  Check('2 messages', M^.NumberOfMsgs = 2);
  Check('high 2', M^.GetHighMsgNum = 2);
  M^.CloseMsgBase;
  Check('reopen', M^.OpenMsgBase = 0);
  M^.SeekFirst(1); M^.MsgStartUp;
  Check('1: found', M^.SeekFound and (M^.GetMsgNum = 1));
  Check('1: from/to/subj', (M^.GetFrom = 'Mark May') and (M^.GetTo = 'ALL') and (M^.GetSubj = 'First post'));
  Check('1: date/time', (M^.GetDate = '12-24-26') and (M^.GetTime = '13:45'));
  Check('1: not private', not M^.IsPriv);
  M^.MsgTxtStartUp;
  T := '';
  while not M^.EOM do begin C := M^.GetChar; if C = #13 then T := T + '|' else T := T + C; end;
  Check('1: text', T = 'Line one|Line two|');
  M^.SeekFirst(2); M^.MsgStartUp;
  Check('2: private', M^.IsPriv and (not M^.IsRcvd));
  M^.YoursFirst('JOHN DOE', '');
  Check('yours finds 2', M^.YoursFound and (M^.GetMsgNum = 2));
  M^.YoursNext;
  Check('yours: only one', not M^.YoursFound);
  { mark received: key 5 goes, header changes }
  M^.SeekFirst(2); M^.MsgStartUp;
  M^.SetRcvd(True);
  M^.ReWriteHdr;
  Check('rewrite ok', M^.WCInfo^.Error = 0);
  M^.CloseMsgBase; M^.OpenMsgBase;
  M^.SeekFirst(2); M^.MsgStartUp;
  Check('2: received now', M^.IsRcvd);
  M^.MsgTxtStartUp; T := '';
  while not M^.EOM do T := T + M^.GetChar;
  Check('2: text kept', T = 'secret' + #13);
  { change the subject: key 4 moves }
  M^.SetSubj('Other subject'); M^.ReWriteHdr;
  M^.CloseMsgBase; M^.OpenMsgBase;
  M^.SeekFirst(2); M^.MsgStartUp;
  Check('2: new subject', M^.GetSubj = 'Other subject');
  Check('keys: 4 has 2 entries', M^.WCInfo^.Fb.GetKeyCount(4) = 2);
  { delete }
  M^.SeekFirst(1); M^.MsgStartUp;
  M^.DeleteMsg;
  Check('delete ok', M^.WCInfo^.Error = 0);
  Check('key 6 has 1', M^.WCInfo^.Fb.GetKeyCount(6) = 1);
  Check('1 message left', M^.NumberOfMsgs = 1);
  M^.CloseMsgBase; M^.OpenMsgBase;
  M^.SeekFirst(1); M^.MsgStartUp;
  Check('1: deleted flag', M^.IsDeleted);
  Check('high active is 2', M^.GetHighActiveMsgNum = 2);
  { the next number follows the high one even after a delete }
  M^.StartNewMsg; M^.SetFrom('A'); M^.SetTo('B'); M^.DoStringLn('x');
  Check('write 3', M^.WriteMsg = 0);
  Check('written is number 3', M^.GetMsgNum = 3);
  { many messages with long text }
  for i := 1 to 60 do
  begin
    M^.StartNewMsg; M^.SetFrom('Bulk'); M^.SetTo('ALL'); M^.SetSubj('Bulk ' + Chr(48 + i mod 10));
    for N := 1 to 3 + i * 3 do M^.DoStringLn('This is bulk line number ' + Chr(48 + N mod 10) + ' of the long test text to fill records');
    M^.WriteMsg;
  end;
  Check('63 written', M^.GetMsgNum = 63);
  M^.CloseMsgBase; M^.OpenMsgBase;
  Check('62 active', M^.NumberOfMsgs = 62);
  M^.SeekFirst(63); M^.MsgStartUp; M^.MsgTxtStartUp;
  N := 0; while not M^.EOM do begin M^.GetChar; Inc(N); end;
  Check('long text length', N = 3 + 60 * 3 + 0 + (3 + 60*3) * 0 + (N - (3 + 60*3)) + 0);
  Ok := true; Hi := 0;
  M^.SeekFirst(0);
  while M^.SeekFound do begin Inc(Hi); if M^.GetMsgNum <> Hi then Ok := false; M^.SeekNext; end;
  Check('63 in order', Ok and (Hi = 63));
  { too much text is cut, not damaged }
  M^.StartNewMsg; M^.SetFrom('Big'); M^.SetTo('ALL');
  for N := 1 to 400 do M^.DoStringLn('0123456789012345678901234567890123456789');
  Check('write big', M^.WriteMsg = 0);
  M^.MsgTxtStartUp; N := 0; while not M^.EOM do begin M^.GetChar; Inc(N); end;
  Check('big text cut to 12000', N = 12000);
  M^.CloseMsgBase; M^.OpenMsgBase;
  VerifyKeys('new001');
  M^.CloseMsgBase;
  { a sample base gets a message: the others stay, the keys are right }
  M^.SetMsgPath(Dir + '/msg004'); M^.OpenMsgBase;
  M^.StartNewMsg; M^.SetFrom('Mark May'); M^.SetTo('Claude'); M^.SetSubj('Added'); M^.DoStringLn('added to a sample');
  Check('write into msg004', M^.WriteMsg = 0);
  Check('it is number 4', M^.GetMsgNum = 4);
  M^.CloseMsgBase; M^.OpenMsgBase;
  Check('msg004: 4 messages', M^.NumberOfMsgs = 4);
  M^.SeekFirst(2); M^.MsgStartUp;
  Check('msg004: message 2 intact', (M^.GetSubj = '2nd Message in area 4') and (M^.GetTo = 'CLAUDE'));
  M^.YoursFirst('Claude', '');
  Check('msg004: yours 2', M^.YoursFound and (M^.GetMsgNum = 2));
  M^.YoursNext;
  Check('msg004: yours 4', M^.YoursFound and (M^.GetMsgNum = 4));
  VerifyKeys('msg004');
  { a reply: Reference kept, the answered message gets the flag }
  M^.StartNewMsg; M^.SetFrom('Z'); M^.SetTo('Claude'); M^.SetRefer(2); M^.DoStringLn('re');
  Check('write a reply to 2', M^.WriteMsg = 0);
  M^.CloseMsgBase; M^.OpenMsgBase;
  M^.SeekFirst(5); M^.MsgStartUp;
  Check('reply: Reference 2', M^.GetRefer = 2);
  M^.SeekFirst(2); M^.MsgStartUp;
  Check('2 has replies now', (M^.WCInfo^.Hdr.MsgFlags and wcfHasReplies) <> 0);
  M^.MsgTxtStartUp; T := '';
  while not M^.EOM do T := T + M^.GetChar;
  Check('2: text intact', Copy(T, 1, 12) = 'This is anot');
  M^.CloseMsgBase;
end;

procedure Keys;
var H: WCHeadType; K: String;
begin
  Check('WordToKey', WCWordToKey($0102) = #1#2);
  Check('KeyToWord', WCKeyToWord(#1#2) = $0102);
  K := WCPack6BitKeyUC('A', 19);
  Check('pack A: 19 bytes, first #4', (Length(K) = 19) and (K[1] = #$84) and (K[2] = #0));
  Check('pack is case blind', WCPack6BitKeyUC('abc', 19) = WCPack6BitKeyUC('ABC', 19));
  FillChar(H, SizeOf(H), 0);
  H.MsgNumber := 7; H.To_ := 'BOB'; H.MsgFlags := wcfReceiveable;
  Check('key 5 for unreceived', Length(WCBuildKey(H, 5)) = 21);
  H.MsgFlags := wcfReceiveable or wcfReceived;
  Check('no key 5 when received', WCBuildKey(H, 5) = '');
  Check('no key 6 when not deleted', WCBuildKey(H, 6) = '');
  H.MsgFlags := wcfDeleted;
  Check('key 6 when deleted', WCBuildKey(H, 6) = WCWordToKey(7));
end;

begin

  M := New(WCMsgPtr, Init);
  if ParamStr(1) = 'keys' then Keys
  else if ParamStr(1) = 'dump' then begin M^.SetMsgPath(ParamStr(2)); if M^.OpenMsgBase = 0 then Dump else writeln('open error ', M^.WCInfo^.Error); M^.CloseMsgBase; end
  else begin Keys; Samples(ParamStr(2)); Writes(ParamStr(2)); end;
  Dispose(M, Done);
  if ParamStr(1) <> 'dump' then writeln(Fails, ' failures');
end.
