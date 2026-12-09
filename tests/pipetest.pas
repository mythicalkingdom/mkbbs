{ SPDX-License-Identifier: GPL-3.0-or-later }
program pipetest;
{$mode tp}
{ Pipe codes (MKPipe): the code table, ExpandPipes for the prompts and the display of screens (MKCodes) on a scripted session; off unless the configuration says so. }
uses Dos, MKString, MKFile, MKComAbs, MKDoor, MKCfgAbs, MKCodes, MKPipe, MKAvatar, MKVCrt, MKStr;

Type
  TermCom = Object(AbsComObj)
    Inp: String;
    Outp: String;
    Constructor Init;
    Function  GetCarrier: Boolean; Virtual;
    Function  InEmpty: Boolean; Virtual;
    Function  GetChar: Char; Virtual;
    Function  PeekChar: Char; Virtual;
    Procedure SendChar(Ch: Char); Virtual;
    Function  GetTermType: String; Virtual;
    Function  GetCommInfo: String; Virtual;
    End;

Constructor TermCom.Init; begin Inherited Init; Inp := ''; Outp := ''; end;
Function TermCom.GetCarrier: Boolean; begin GetCarrier := True; end;
Function TermCom.InEmpty: Boolean; begin InEmpty := Length(Inp) = 0; end;
Function TermCom.GetChar: Char;
  begin if Length(Inp) > 0 then begin GetChar := Inp[1]; Delete(Inp, 1, 1); end else GetChar := #0; end;
Function TermCom.PeekChar: Char; begin if Length(Inp) > 0 then PeekChar := Inp[1] else PeekChar := #0; end;
Procedure TermCom.SendChar(Ch: Char); begin Outp := Outp + Ch; end;
Function TermCom.GetTermType: String; begin GetTermType := 'ansi'; end;
Function TermCom.GetCommInfo: String; begin GetCommInfo := 'Pipe test'; end;

Type
  PipeCfg = Object(CfgObj)
    Pipes: Boolean;
    Function GetPipeCodes: Boolean; Virtual;
    End;

Function PipeCfg.GetPipeCodes: Boolean; begin GetPipeCodes := Pipes; end;

var
  Fails: Integer;
  L: TermCom;
  Cfg: PipeCfg;
  T: Text;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name); Inc(Fails); end;
  Flush(Output);
end;

function Hex(S: String): String;
const D: String = '0123456789ABCDEF';
var i: Integer; R: String;
begin R := ''; for i := 1 to Length(S) do R := R + D[Ord(S[i]) shr 4 + 1] + D[Ord(S[i]) and 15 + 1] + ' '; Hex := R; end;

procedure Fresh(Ansi: Boolean; Pipes: Boolean);
begin
  User.Done; User.Init;
  L.Init; ComSession := @L; CharsetMode := 1;
  User.SetUserBbsType(1);
  User.SetUserAnsi(Ansi); User.SetUserAvatar(False);
  Cfg.Pipes := Pipes;
  TextAttr := $07;
  BbsDisplay.ResetState;
end;

function Show(S: String): String;          { S through the display of screens }
begin
  L.Outp := '';
  BbsDisplay.DisplayStr(S);
  Show := L.Outp;
end;

var N: Word; S: String; i: Integer;
begin
  { the table }
  Check('PipeDigits: 00..23 are codes', PipeDigits('0', '0', N) and (N = 0) and PipeDigits('1', '5', N) and (N = 15) and PipeDigits('2', '3', N) and (N = 23));
  Check('PipeDigits: 24, 99 and non digits are not', (not PipeDigits('2', '4', N)) and (not PipeDigits('9', '9', N)) and (not PipeDigits('x', '1', N)) and (not PipeDigits('1', ' ', N)));
  Check('PipeAttr: |14 sets the foreground, keeps the background and blink', PipeAttr(14, $97) = $9E);
  Check('PipeAttr: |17 sets the background (blue), keeps the foreground and blink', PipeAttr(17, $8E) = $9E);
  Check('PipeAttr: |16 black and |23 light gray backgrounds', (PipeAttr(16, $4F) = $0F) and (PipeAttr(23, $0F) = $7F));
  Check('PipeAttr: all 24 codes', (PipeAttr(0, $77) = $70) and (PipeAttr(1, $70) = $71) and (PipeAttr(8, $70) = $78) and (PipeAttr(20, $07) = $47));

  Cfg.Init;
  BbsDisplay.Init;
  Config := @Cfg;

  { ExpandPipes (the prompts) }
  Fresh(True, True);
  Check('ExpandPipes: text without a bar is the same', ExpandPipes('Press Enter') = 'Press Enter');
  Check('ExpandPipes: |14 is the colour code of the caller', ExpandPipes('a|14b') = 'a' + User.GetAttrStr($0E) + 'b');
  Check('ExpandPipes: the codes build on each other (|15 then |17 keeps the white)', ExpandPipes('|15|17x') = User.GetAttrStr($0F) + User.GetAttrStr($1F) + 'x');
  Check('ExpandPipes: |24, |9x, a bar at the end and a lone bar are text', ExpandPipes('|24 |9x |1 a|b |') = '|24 |9x |1 a|b |');
  User.SetUserAnsi(False);
  Check('ExpandPipes: a caller without colours gets the text only', ExpandPipes('a|14b|17c') = 'abc');
  User.SetUserAnsi(False); User.SetUserAvatar(True);
  Check('ExpandPipes: an AVATAR caller gets AVATAR attribute codes', ExpandPipes('|14') = #22#1#$0E);
  User.SetUserAvatar(False); User.SetUserAnsi(True);
  S := '';
  for i := 1 to 40 do S := S + '|1' + Chr(48 + i mod 10) + 'x';
  Check('ExpandPipes: too long once expanded: left as it was', ExpandPipes(S) = S);

  { the display of screens }
  Fresh(True, True);
  Check('screen: |14 is a colour code, the bar and digits are not shown', Show('A|14B') = 'A' + User.GetAttrStr($0E) + 'B');
  Fresh(True, True);
  Check('screen: |17 then |15', Show('|17|15x') = User.GetAttrStr($17) + User.GetAttrStr($1F) + 'x');
  Fresh(True, True);
  Check('screen: a bar that is not a code is a bar (|x, |9x, |24, ||, a bar at the end)', Show('a|xb|9xc|24d||e|') = 'a|xb|9xc|24d||e|');
  Fresh(True, True);
  Check('screen: ||14 is a bar and a code', Show('||14x') = '|' + User.GetAttrStr($0E) + 'x');
  Fresh(True, False);
  Check('screen: with the switch off the code is text', Show('A|14B') = 'A|14B');
  Fresh(False, True);
  Check('screen: a caller without colours: the code is dropped, the text stays', Show('A|14B|17C') = 'ABC');
  Fresh(True, True);
  BbsDisplay.DInfo^.Streaming := True;              { the pieces of a file }
  S := Show('A|1');                       { two calls in one expression have no defined order }
  S := S + Show('4B');
  Check('screen: a code split between two pieces of a file (|1 then 4)', S = 'A' + User.GetAttrStr($0E) + 'B');
  BbsDisplay.DInfo^.Streaming := False;
  Fresh(True, True);
  Check('screen: one piece of text that ends inside a code: it was text', Show('A|1') = 'A|1');
  Check('... and the next text is not affected', Show('B') = 'B');

  { a file: the same, and a file that ends inside a code }
  Assign(T, 'pipe.asc'); Rewrite(T); Write(T, 'X|12Y|04Z|'); Close(T);
  Fresh(True, True);
  L.Outp := ''; BbsDisplay.DisplayBbsFile('pipe.asc', '');
  Check('file: codes in a file, and a bar at the end of the file is shown', L.Outp = 'X' + User.GetAttrStr($0C) + 'Y' + User.GetAttrStr($04) + 'Z|');
  Assign(T, 'pipe.asc'); {$I-} Erase(T); {$I+} if IoResult <> 0 then;

  writeln('failures: ', Fails);
  if Fails > 0 then Halt(1);
end.
