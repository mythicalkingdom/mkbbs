{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgMenu;   {Main menu of the configuration editor (Free Vision)}

{ MKTUI defined: the mktui version (CfgTui), else Free Vision.  Both have the same interface (the program builds with -dMKTUI when it has been moved to mktui; MKTUI-STEP6.md). }
{$IFDEF MKTUI}
{$I CfgMenuT.Inc}
{$ELSE}
{$I CfgMenuF.Inc}
{$ENDIF}
