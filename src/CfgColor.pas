{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgColor;   {Colour (text attribute) picker}

{$I Tui.Def}

{ The colour picker over mktui (TuiPickAttr: the 16 x 8 grid of a DOS attribute byte). }

Interface

Procedure PickColor(Data: Pointer; Title: ShortString);

Implementation

Uses TuiAttr, CfgTui;

Procedure PickColor(Data: Pointer; Title: ShortString);
  Var
    A: Byte;
  Begin
  A := Byte(Data^);
  If TuiPickAttr(CfgUi, 'Select Color', A) Then
    Byte(Data^) := A;
  End;


End.
