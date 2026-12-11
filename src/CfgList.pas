{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgList;   {Numbered lists of things to edit (languages, areas, addresses ...)}

{ MKTUI defined: the mktui version (CfgTui), else Free Vision.  Both have the same interface (the program builds with -dMKTUI when it has been moved to mktui; MKTUI-STEP6.md). }
{$IFDEF MKTUI}
{$I CfgListT.Inc}
{$ELSE}
{$I CfgListF.Inc}
{$ENDIF}
