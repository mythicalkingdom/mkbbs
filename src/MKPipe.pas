{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKPipe;   {Pipe codes: |00..|15 set the foreground colour, |16..|23 the background colour (Renegade, Mystic)}

{$I MKB.Def}

{
     A pipe code is a vertical bar and two digits, 00 to 23, in the PC colour order (0 black, 1 blue, 2 green, 3 cyan, 4 red, 5 magenta, 6 brown, 7 light gray,
     8 dark gray, 9 light blue ... 15 white); 16 to 23 are the same eight colours as a background (16 black ... 23 light gray).  The code changes only the part of
     the colour it names.  A bar that is not followed by two digits of 00..23 is an ordinary character.

     Pipe codes are off unless the BBS configuration turns them on (Config^.GetPipeCodes): old screens may hold a bar and two digits that mean nothing of the sort.
     They work in display files (MKCodes) and in the prompts of the language file (MKDoor.ExpandPipes); not in what callers write.
}

Interface

Function PipeDigits(D1, D2: Char; Var N: Word): Boolean;     {D1 D2 are two digits that make a code 00..23: N is it}
Function PipeAttr(N: Word; Attr: Byte): Byte;                {the colour attribute after code N (0..23) applied to Attr (blink is kept)}

Implementation

Function PipeDigits(D1, D2: Char; Var N: Word): Boolean;
  Begin
  PipeDigits := False;
  If (D1 In ['0'..'9']) And (D2 In ['0'..'9']) Then
    Begin
    N := (Ord(D1) - 48) * 10 + (Ord(D2) - 48);
    PipeDigits := N <= 23;
    End;
  End;


Function PipeAttr(N: Word; Attr: Byte): Byte;
  Begin
  If N <= 15 Then
    PipeAttr := (Attr And $F0) Or N
  Else If N <= 23 Then
    PipeAttr := (Attr And $8F) Or ((N - 16) Shl 4)
  Else
    PipeAttr := Attr;
  End;


End.
