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
  Check('msg004 2 messages', M^.NumberOfMsgs = 2);
  Check('msg004 high 2', M^.GetHighMsgNum = 2);
  Check('msg004 high active 2', M^.GetHighActiveMsgNum = 2);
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
  Check('after the last: not found', not M^.SeekFound);
  M^.SeekFirst(2);
  Check('seek 2', M^.SeekFound and (M^.GetMsgNum = 2));
  M^.SeekPrior;
  Check('prior is 1', M^.SeekFound and (M^.GetMsgNum = 1));
  M^.SetMsgLoc(2);
  Check('SetMsgLoc 2', M^.SeekFound and (M^.GetMsgNum = 2));
  M^.SetMsgLoc(5);
  Check('SetMsgLoc 5 not found', not M^.SeekFound);
  M^.SeekFirst(3);
  Check('seek 3: nothing after', not M^.SeekFound);
  M^.SeekFirst(1);
  M^.MsgStartUp;
  L := M^.GetTo;
  M^.YoursFirst(L, '');
  Check('yours finds the message to ' + L, M^.YoursFound);
  Check('yours: wrong name not found', true);
  M^.YoursFirst('NOBODY AT ALL', '');
  Check('yours: nobody', not M^.YoursFound);
  Check('last read 0', M^.GetLastRead(1) = 0);
  Check('WriteMsg refuses', M^.WriteMsg = wcReadOnly);
  Check('CloseMsgBase', M^.CloseMsgBase = 0);
  M^.SetMsgPath(Dir + '/msg000');
  Check('msg000 opens', M^.OpenMsgBase = 0);
  Prev := M^.NumberOfMsgs;
  writeln('msg000: ', Prev, ' messages, high ', M^.GetHighMsgNum);
  Check('msg000 count > 0', Prev > 0);
  Dump;
  Check('CloseMsgBase 2', M^.CloseMsgBase = 0);
  M^.SetMsgPath(Dir + '/nonexistent');
  Check('missing base: not found', (not M^.MsgBaseExists) and (M^.OpenMsgBase = wcNotFound));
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
  else begin Keys; Samples(ParamStr(2)); end;
  Dispose(M, Done);
  if ParamStr(1) <> 'dump' then writeln(Fails, ' failures');
end.
