{ SPDX-License-Identifier: GPL-3.0-or-later }
program foldtest;
{$mode tp}
{ MKFold: a UTF-8 screen shown to a CP437 caller. }
uses MKFold;

var
  Fails: Integer;
  F: Utf8Fold;

procedure Check(Name: String; Ok: Boolean);
begin
  if Ok then writeln('ok   ', Name) else begin writeln('FAIL ', Name); Inc(Fails); end;
end;

function Fold(S: String): String;          { the bytes of a UTF-8 text through Utf8Fold }
var F: Utf8Fold; i: Integer; R: String;
begin
  F.Init; R := '';
  for i := 1 to Length(S) do R := R + F.Feed(S[i]);
  Fold := R;
end;

begin
  Check('ASCII is the same', Fold('Hello, World 123') = 'Hello, World 123');
  Check('a CP437 character is its byte (a-umlaut E4 -> 84, a box drawing char 2500 -> C4, the full block -> DB)', Fold(#$C3#$A4) = #$84);
  Check('... 2500', Fold(#$E2#$94#$80) = #$C4);
  Check('... full block', Fold(#$E2#$96#$88) = #$DB);
  Check('rounded corner U+256D -> single corner (DA)', Fold(#$E2#$95#$AD) = #$DA);
  Check('heavy horizontal U+2501 -> C4, heavy vertical U+2503 -> B3, heavy cross U+254B -> C5', (Fold(#$E2#$94#$81) = #$C4) and (Fold(#$E2#$94#$83) = #$B3) and (Fold(#$E2#$95#$8B) = #$C5));
  Check('lower quadrant U+2596 -> a shade (B0)', Fold(#$E2#$96#$96) = #$B0);
  Check('sextant U+1FB00 (one cell of six) -> B0', Fold(#$F0#$9F#$AC#$80) = #$B0);
  Check('Braille blank U+2800 -> space, Braille full U+28FF -> a shade', (Fold(#$E2#$A0#$80) = ' ') and (Fold(#$E2#$A3#$BF) = #$B1));
  Check('an accented letter without the accent (U+0105 a with ogonek -> a; U+00E3 a with tilde -> a)', (Fold(#$C4#$85) = 'a') and (Fold(#$C3#$A3) = 'a'));
  Check('typographic quotes and dashes -> ASCII', Fold(#$E2#$80#$9C + 'x' + #$E2#$80#$9D + #$E2#$80#$93) = '"x"-');
  Check('a combining accent is dropped, a zero width space too', Fold('e' + #$CC#$81 + #$E2#$80#$8B + 'x') = 'ex');
  Check('a wide character (CJK) is two ?, an unknown one ?', (Fold(#$E4#$B8#$AD) = '??') and (Fold(#$D0#$96) = '?'));
  Check('a broken sequence does not stop the text (a lead byte, then ASCII, then a good character)', Fold(#$E2 + 'ab' + #$C3#$A4) = 'ab' + #$84);
  F.Init;
  Check('a character in pieces: nothing until it is complete, then its byte', (F.Feed(#$E2) = '') and (F.Feed(#$96) = '') and (F.Feed(#$88) = #$DB));
  writeln('failures: ', Fails);
  if Fails > 0 then Halt(1);
end.
