{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKDrawSt;   {MKDraw: what the program and its screen (Free Vision: MKDraw.pas, mktui: MKDrawTui.pas) share}

{$I MKB.Def}

Interface

Const
  ScrW = 80;
  ScrH = 23;
  BannerName = '  MKDraw v1.01 Copyright 1992,1995 by Mark May         Press Alt-H for Help';

  {commands that are not in MKDrawCf}
  ccQuit = 5001;
  ccLeft = 5002;
  ccRight = 5003;
  ccUp = 5004;
  ccDown = 5005;
  ccHome = 5006;
  ccEnd = 5007;
  ccPgUp = 5008;
  ccPgDn = 5009;
  ccTab = 5010;
  ccBackTab = 5011;
  ccSelect = 5012;
  ccBack = 5013;
  ccDel = 5014;
  ccIns = 5015;
  ccChar = 5016;
  ccMouseSel = 5017;
  ccSlot = 5100;                         {+ 1..10: enter a special character}
  ccSet = 5200;                          {+ 1..15: select a character set}

Var
  InsertMode: Boolean;
  DrawSet: Word;                         {1..4 a line set, 5 normal}
  StatusMsg: String;                     {what the top line says (the banner when empty)}
  Finished: Boolean;

Implementation

End.
