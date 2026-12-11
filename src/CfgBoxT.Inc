
{$I Tui.Def}

{
     The small boxes over mktui (TuiUi): see CfgBoxF.Inc for the Free Vision ones.  The screen is CfgTui.CfgUi.
}

Interface

Function DoYesNo(Hdr: ShortString; DefChoice: Boolean): Word;  {0 = Escape, 1 = yes, 2 = no}

Var
  MsgBoxTitle: ShortString = 'MKRead';        {the title of MsgBox: the program that shows it}

Procedure MsgBox(Msg: ShortString);
Procedure ProcessBox(Msg: ShortString; Hdr: ShortString);
  {A "please wait" box; drawn at once, no event loop}
Procedure EndProcessBox;
Function InputLine(Title, Prompt: ShortString; MaxLen: Byte; Var S: ShortString): Boolean;
  {One line of text; False when cancelled}

Implementation

Uses SysUtils, CfgTui;

Var
  Waiting: Boolean;


Function Plain(Hdr: ShortString): ShortString;
  Begin
  While (Hdr <> '') And (Hdr[1] In ['[', ' ']) Do
    Delete(Hdr, 1, 1);
  While (Hdr <> '') And (Hdr[Length(Hdr)] In [']', ' ']) Do
    Delete(Hdr, Length(Hdr), 1);
  Plain := Hdr;
  End;


Function DoYesNo(Hdr: ShortString; DefChoice: Boolean): Word;
  Var
    D: Char;
  Begin
  If DefChoice Then D := 'Y' Else D := 'N';
  Case CfgUi.Ask(CfgToUi(Plain(Hdr)), 'YN', D) Of
    'Y': DoYesNo := 1;
    'N': DoYesNo := 2;
  Else
    DoYesNo := 0;
  End;
  End;


Procedure MsgBox(Msg: ShortString);
  Begin
  CfgUi.Message(CfgToUi(MsgBoxTitle), CfgToUi(Msg));
  End;


Procedure ProcessBox(Msg: ShortString; Hdr: ShortString);
  Begin
  CfgUi.Wait(CfgToUi(Msg));
  Waiting := True;
  End;


Procedure EndProcessBox;
  Begin
  If Waiting Then
    Begin
    Waiting := False;
    CfgUi.Draw;                          {the base layer without the box}
    CfgScreen.Flush;
    End;
  End;


Function InputLine(Title, Prompt: ShortString; MaxLen: Byte; Var S: ShortString): Boolean;
  Var
    T, Cap: String;
  Begin
  T := CfgToUi(S);
  Cap := CfgToUi(Plain(Title));
  If Prompt <> '' Then
    Begin
    If Cap <> '' Then Cap := Cap + ': ';
    Cap := Cap + CfgToUi(Prompt);
    End;
  InputLine := False;
  If CfgUi.Input(Cap, T, MaxLen) Then
    Begin
    S := CfgFromUi(T);
    InputLine := True;
    End;
  End;


Begin
  Waiting := False;
End.
