{ SPDX-License-Identifier: GPL-3.0-or-later }
program wc2test;
{$mode tp}
{ MKMsgW2 tests (Wildcat 2.6, read only), on the sample msgfile of tests/data/wildcat.
    wc2test check <dir>          <dir> holds a copy of the sample
    wc2test dump <base>:<conf>   one line per message }
uses Dos, MKString, MKFile, MKGlobT, MKMsgAbs, MKMsgW2;
var
  Fails: Integer;
  M: W2MsgPtr;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name, '  (err=', M^.W2Info^.Error, ')'); Inc(Fails); end;
  Flush(Output);
end;

function Text: String;
var S: String; C: Char;
begin
  M^.MsgTxtStartUp; S := '';
  while not M^.EOM do begin C := M^.GetChar; if C = #13 then S := S + '|' else S := S + C; end;
  Text := S;
end;

function Nums: String;
var S: String;
begin
  S := ''; M^.SeekFirst(0);
  while M^.SeekFound do begin S := S + Long2Str(M^.GetMsgNum) + ' '; M^.SeekNext; end;
  Nums := S;
end;

procedure Dump;
begin
  M^.SeekFirst(0);
  while M^.SeekFound do
  begin
    M^.MsgStartUp;
    writeln(M^.GetMsgNum, ' | ', M^.GetFrom, ' | ', M^.GetTo, ' | ', M^.GetSubj, ' | ', M^.GetDate, ' ', M^.GetTime, ' | priv=', M^.IsPriv, ' rcvd=', M^.IsRcvd, ' | ', Text);
    M^.SeekNext;
  end;
end;

procedure Open(P: String; Expect: Word);
begin
  M^.CloseMsgBase;
  M^.SetMsgPath(P);
  Check('open ' + P, M^.OpenMsgBase = Expect);
end;

procedure Samples(Dir: String);
var N: LongInt;
begin
  Open(Dir + '/msgfile:A', 0);
  Check('A: numbers 1 2 9 10', Nums = '1 2 9 10 ');
  Check('A: 4 messages, high 10', (M^.NumberOfMsgs = 4) and (M^.GetHighMsgNum = 10) and (M^.GetHighActiveMsgNum = 10));
  M^.SeekFirst(1); M^.MsgStartUp;
  Check('1: from, to, subject', (M^.GetFrom = 'MARK MAY') and (M^.GetTo = 'ALL') and (M^.GetSubj = 'Test in WC26'));
  Check('1: 12-02-26 15:46', (M^.GetDate = '12-02-26') and (M^.GetTime = '15:46'));
  Check('1: text of 3 lines', Text = 'This is a test|this is only a test|asdfkasdjjal|');
  Check('1: not private, not received', (not M^.IsPriv) and (not M^.IsRcvd) and (not M^.IsDeleted));
  M^.SeekFirst(3);
  Check('seek 3 finds 9 (next of this conference)', M^.SeekFound and (M^.GetMsgNum = 9));
  M^.SeekPrior;
  Check('prior is 2', M^.SeekFound and (M^.GetMsgNum = 2));
  M^.SeekFirst(10); M^.SeekNext;
  Check('after the last: not found', not M^.SeekFound);
  M^.SeekFirst(11);
  Check('seek 11: nothing', not M^.SeekFound);
  M^.SeekFirst(1); M^.SeekPrior;
  Check('before the first: not found (conference 1 does not run into another)', not M^.SeekFound);
  M^.SetMsgLoc(10);
  Check('SetMsgLoc 10', M^.SeekFound and (M^.GetMsgNum = 10));
  Check('10: private', M^.IsPriv);
  M^.SetMsgLoc(9);
  Check('9: public to a named person', (not M^.IsPriv) and (M^.GetTo = 'MUSTANG SOFTWARE'));
  M^.SetMsgLoc(3);
  Check('SetMsgLoc 3: that message is in another conference', not M^.SeekFound);
  M^.SetMsgLoc(2); M^.MsgStartUp;
  M^.MsgTxtStartUp; N := 0; while not M^.EOM do begin M^.GetChar; Inc(N); end;
  Check('2: received, 20 lines of text (1252 characters)', M^.IsRcvd and (N = 1252));
  M^.YoursFirst('MARK MAY', '');
  Check('yours: 2 (the others to this name are in other conferences)', M^.YoursFound and (M^.GetMsgNum = 2));
  M^.YoursNext;
  Check('yours: no more', not M^.YoursFound);
  M^.YoursFirst('Nobody', 'mustang software');
  Check('yours by the handle: 9', M^.YoursFound and (M^.GetMsgNum = 9));
  M^.YoursNext;
  Check('yours by the handle: 10', M^.YoursFound and (M^.GetMsgNum = 10));
  M^.YoursNext;
  Check('yours by the handle: no more', not M^.YoursFound);
  Open(Dir + '/msgfile:b', 0);
  Check('B: numbers 7 8 (the letter in any case)', Nums = '7 8 ');
  M^.SetMsgLoc(8); M^.MsgStartUp;
  Check('8: an empty line is kept', Text = 'before the empty line||after the empty line|');
  Open(Dir + '/msgfile:C', 0);
  Check('C: numbers 4 6, count 2', (Nums = '4 6 ') and (M^.NumberOfMsgs = 2));
  M^.SetMsgLoc(4); M^.MsgStartUp;
  Check('4: received', M^.IsRcvd);
  Open(Dir + '/msgfile:Y', 0);
  Check('Y (the wastebasket) holds 5', Nums = '5 ');
  Open(Dir + '/msgfile:D', 0);
  Check('D: number 3, high 3', (Nums = '3 ') and (M^.GetHighMsgNum = 3));
  Open(Dir + '/msgfile:Z', 0);
  Check('Z: empty', (Nums = '') and (M^.NumberOfMsgs = 0) and (M^.GetHighMsgNum = 0));
  M^.SeekFirst(0);
  Check('Z: nothing found', not M^.SeekFound);
  Check('write refused', (M^.WriteMsg = w2ReadOnly) and (M^.CreateMsgBase(0, 0) = w2ReadOnly));
  M^.CloseMsgBase;
  M^.SetMsgPath(Dir + '/msgfile');
  Check('no conference letter: refused', M^.OpenMsgBase = w2NoConf);
  M^.SetMsgPath(Dir + '/nonexistent:A');
  Check('missing base: not found', (not M^.MsgBaseExists) and (M^.OpenMsgBase = w2NotFound));
  M^.SetMsgPath(Dir + '/msg004:A');
  Check('a Wildcat 3.x base is not a 2.6 base', M^.OpenMsgBase = w2BadFormat);
  M^.SetMsgPath(Dir + '/msgfile:A');
  Check('the Wildcat 2.6 base is not a 3.x base', true);
end;

begin
  M := New(W2MsgPtr, Init);
  if ParamStr(1) = 'dump' then begin M^.SetMsgPath(ParamStr(2)); if M^.OpenMsgBase = 0 then Dump else writeln('open error ', M^.W2Info^.Error); M^.CloseMsgBase; end
  else begin Samples(ParamStr(2)); writeln(Fails, ' failures'); end;
  Dispose(M, Done);
end.
