{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgColor;   {Colour (text attribute) picker}

{ MKTUI defined: the mktui version (CfgTui), else Free Vision.  Both have the same interface (the program builds with -dMKTUI when it has been moved to mktui; MKTUI-STEP6.md). }
{$IFDEF MKTUI}
{$I CfgColorT.Inc}
{$ELSE}
{$I CfgColorF.Inc}
{$ENDIF}
