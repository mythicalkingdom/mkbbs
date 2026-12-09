{ SPDX-License-Identifier: GPL-3.0-or-later }
program extcolortest;
{$mode tp}
{ Pipe codes (MKPipe): the code table, ExpandPipes for the prompts and the display of screens (MKCodes) on a scripted session; off unless the configuration says so. }
uses Dos, MKString, MKComAbs, MKDoor, MKExtColor, MKSgr, MKAvatar, MKVCrt;

Type
  TermCom = Object(AbsComObj)
    Inp: String;
    Outp: String;
    Term: String;
    Constructor Init;
    Function  GetCarrier: Boolean; Virtual;
    Function  InEmpty: Boolean; Virtual;
    Function  GetChar: Char; Virtual;
    Function  PeekChar: Char; Virtual;
    Procedure SendChar(Ch: Char); Virtual;
    Function  GetTermType: String; Virtual;
    Function  GetCommInfo: String; Virtual;
    End;

Constructor TermCom.Init; begin Inherited Init; Inp := ''; Outp := ''; Term := 'ansi'; end;
Function TermCom.GetCarrier: Boolean; begin GetCarrier := True; end;
Function TermCom.InEmpty: Boolean; begin InEmpty := Length(Inp) = 0; end;
Function TermCom.GetChar: Char;
  begin if Length(Inp) > 0 then begin GetChar := Inp[1]; Delete(Inp, 1, 1); end else GetChar := #0; end;
Function TermCom.PeekChar: Char; begin if Length(Inp) > 0 then PeekChar := Inp[1] else PeekChar := #0; end;
Procedure TermCom.SendChar(Ch: Char); begin Outp := Outp + Ch; end;
Function TermCom.GetTermType: String; begin GetTermType := Term; end;
Function TermCom.GetCommInfo: String; begin GetCommInfo := 'Pipe test'; end;


function Hex(S: String): String;
const D: String = '0123456789ABCDEF';
var i: Integer; R: String;
begin R := ''; for i := 1 to Length(S) do R := R + D[Ord(S[i]) shr 4 + 1] + D[Ord(S[i]) and 15 + 1] + ' '; Hex := R; end;

var
  Fails: Integer;
  L: TermCom;
  F: ExtSgrFilter;
  G: SgrGuardObj;
  R, Gc, B: Byte;
  i: Integer;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name); Inc(Fails); end;
  Flush(Output);
end;

function Run(Depth: Byte; S: String): String;     { S through the filter }
var i: Integer; R: String;
begin
  F.Init(Depth); R := '';
  for i := 1 to Length(S) do R := R + F.Feed(S[i]);
  Run := R + F.Flush;
end;

function Run1(var Fl: ExtSgrFilter; S: String): String;
var i: Integer; R: String;
begin R := ''; for i := 1 to Length(S) do R := R + Fl.Feed(S[i]); Run1 := R + Fl.Flush; end;

function Guarded(S: String): String;
var i: Integer; R: String;
begin
  G.Init; R := '';
  for i := 1 to Length(S) do R := R + S[i] + G.Feed(S[i]);
  Guarded := R;
end;

function Sent(Term: String; Utf8: Boolean; S: String): String;      { S as the BBS sends it to a caller }
begin
  User.Done; User.Init;
  L.Init; L.Term := Term; ComSession := @L;
  if Utf8 then CharsetMode := 2 else CharsetMode := 1;
  L.Outp := '';
  User.DisplayStr(S);
  User.EndScreen;
  Sent := L.Outp;
end;

begin
  Check('TermColors: ansi 16, xterm 16, xterm-256color 256, xterm-direct and WEBSOCKET 24 bit',
    (TermColors('ansi') = 0) and (TermColors('xterm') = 0) and (TermColors('xterm-256color') = 1) and (TermColors('xterm-direct') = 2) and (TermColors('WEBSOCKET') = 2) and (TermColors('') = 0));
  Index256Rgb(196, R, Gc, B);
  Check('Index256Rgb: 196 is 255,0,0; 232 is 8,8,8; 255 is 238', (R = 255) and (Gc = 0) and (B = 0));
  Index256Rgb(232, R, Gc, B); Check('... 232', (R = 8) and (Gc = 8) and (B = 8));
  Index256Rgb(255, R, Gc, B); Check('... 255', R = 238);
  Check('Nearest16: red-ish is 9 (bright red), dark red 1, 0,0,0 is 0, 250,250,250 is 15, 60,60,60 is 8',
    (Nearest16(255, 40, 40) = 9) and (Nearest16(160, 0, 0) = 1) and (Nearest16(0, 0, 0) = 0) and (Nearest16(250, 250, 250) = 15) and (Nearest16(60, 60, 60) = 8));
  Check('RgbTo256: 255,0,0 is 196; 128,128,128 is a gray (244); 0,0,0 is 16', (RgbTo256(255, 0, 0) = 196) and (RgbTo256(128, 128, 128) = 244) and (RgbTo256(0, 0, 0) = 16));

  Check('filter: text passes', Run(0, 'abc'#13#10) = 'abc'#13#10);
  Check('filter: 16 colour sequences pass', Run(0, #27'[0;1;33;44mX') = #27'[0;1;33;44mX');
  Check('filter 16: 38;5;196 -> 91 (bright red)', Run(0, #27'[38;5;196mX') = #27'[91mX');
  Check('filter 16: 48;5;21 (0,0,255) -> 104 (bright blue)', Run(0, #27'[48;5;21mX') = #27'[104mX');
  Check('filter 16: other parameters stay around it', Run(0, #27'[1;38;5;2;4mX') = #27'[1;32;4mX');
  Check('filter 16: truecolour 38;2;255;255;0 -> 93, 48;2;0;0;0 -> 40', Run(0, #27'[38;2;255;255;0;48;2;0;0;0mX') = #27'[93;40mX');
  Check('filter 16: colon form 38:2::255:0:0 -> 91 and 38:5:196 -> 91', (Run(0, #27'[38:2::255:0:0mX') = #27'[91mX') and (Run(0, #27'[38:5:196mX') = #27'[91mX'));
  Check('filter 256: 38;5 stays, truecolour becomes 38;5;n', (Run(1, #27'[38;5;196mX') = #27'[38;5;196mX') and (Run(1, #27'[38;2;255;0;0mX') = #27'[38;5;196mX'));
  Check('filter 24 bit: everything as it is', Run(2, #27'[38;2;1;2;3;48;5;9mX') = #27'[38;2;1;2;3;48;5;9mX');
  Check('filter: other sequences as they are (cursor, ?25l, a lone ESC and text)', Run(0, #27'[2;5H'#27'[?25l'#27'Z') = #27'[2;5H'#27'[?25l'#27'Z');
  Check('filter: a broken 38 is left or kept (38 at the end)', Run(0, #27'[1;38mX') = #27'[1;38mX');
  F.Init(0);
  Check('filter: held while the sequence is open', (F.Feed(#27) = '') and (F.Feed('[') = '') and (F.Feed('3') = '') and (F.Feed('8') = '') and (F.Feed('m') <> ''));
  F.Init(0); for i := 1 to 6 do F.Feed(#27'[?33h'[i]); Check('iCE: ESC[?33h sets Ice', F.Ice);
  F.Feed(#27); F.Feed('['); F.Feed('?'); F.Feed('3'); F.Feed('3'); F.Feed('l'); Check('iCE: ESC[?33l clears it', not F.Ice);

  Check('guard: 38;5;40 does not count as a background (the foreground is, the reset adds the background)', Guarded(#27'[0;38;5;40mX') = #27'[0;38;5;40m'#27'[40mX');
  Check('guard: 0;38;5;40;48;5;7: foreground and background set: nothing added', Guarded(#27'[0;38;5;40;48;5;7mX') = #27'[0;38;5;40;48;5;7mX');
  Check('guard: truecolour with colons keeps the rest of the numbers out of it', Guarded(#27'[0;38:2::0:40:0;48:5:1mX') = #27'[0;38:2::0:40:0;48:5:1mX');
  Check('guard: plain reset still gets 37;40', Guarded(#27'[0mX') = #27'[0m'#27'[37;40mX');

  { through the BBS: DisplayStr }
  User.Init; User.SetUserBbsType(1); User.SetUserAnsi(True);
  Check('BBS: an ansi terminal gets 16 colours', Pos('38;5', Sent('ansi', False, 'a' + #27'[38;5;196mb')) = 0);
    Check('BBS: ... as 91', Sent('ansi', False, 'a' + #27'[38;5;196mb') = 'a' + #27'[91mb');
  Check('BBS: xterm-256color keeps 38;5', Sent('xterm-256color', True, 'a' + #27'[38;5;196mb') = #27'[37;40ma' + #27'[38;5;196mb');
  Check('BBS: WEBSOCKET keeps truecolour', Sent('WEBSOCKET', True, #27'[38;2;1;2;3mb') = #27'[38;2;1;2;3mb'); {the colour guard has started already}
  Check('BBS: iCE is switched off at the end of a screen', Sent('xterm', False, #27'[?33hx') = #27'[?33hx' + #27'[?33l');
  Check('BBS: no iCE sent when there was none', Sent('xterm', False, 'x') = 'x');
  Check('BBS: a CP437 character after a held ESC releases it', Sent('ansi', False, #27#$B0) = #27#$B0);

  Check('BBS: ANSI music (ESC[MFT120O3L8CDE^N) reaches an ansi caller as it is', Sent('ansi', False, 'a' + #27'[MFT120O3L8CDE'#14'b') = 'a' + #27'[MFT120O3L8CDE'#14'b');
  Check('BBS: ... and a UTF-8 caller', Sent('xterm', True, 'a' + #27'[MFT120O3L8CDE'#14'b') = 'a' + #27'[MFT120O3L8CDE'#14'b');
  Check('BBS: ... also after a colour code and an escape that was not one', Sent('ansi', False, #27'[91m' + #27'[MBCDE'#14) = #27'[91m' + #27'[MBCDE'#14);

  F.Init(0); F.Syncterm := True;
  Check('SyncTERM: ESC[M (music) gets ESC[=2M before it', Run1(F, #27'[MFT120CDE'#14) = #27'[=2M'#27'[MFT120CDE'#14);
  Check('SyncTERM: ESC[3M (delete lines) is left alone', Run1(F, #27'[3M') = #27'[3M');
  F.Init(0);
  Check('other terminals: ESC[M as it is', Run1(F, #27'[MFT120CDE'#14) = #27'[MFT120CDE'#14);
  Check('BBS: a SyncTERM caller: ESC[=2M before the music, ESC[=0M at the end of the screen', Sent('syncterm', False, 'a' + #27'[MFCDE'#14'b') = 'a' + #27'[=2M' + #27'[MFCDE'#14'b' + #27'[=0M');
  Check('BBS: a SyncTERM caller without music: nothing added', Sent('syncterm', False, 'ab') = 'ab');
  Check('BBS: SyncTERM has 24 bit colour', Sent('syncterm', False, #27'[38;2;1;2;3mb') = #27'[38;2;1;2;3mb');

  writeln('failures: ', Fails);
  if Fails > 0 then Halt(1);
end.
