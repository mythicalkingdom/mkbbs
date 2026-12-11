{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgBox;   {Small message boxes (replaces the CfgYN unit of the Object Professional programs)}

{ MKTUI defined: the mktui version (CfgTui), else Free Vision.  Both have the same interface (the program builds with -dMKTUI when it has been moved to mktui; MKTUI-STEP6.md). }
{$IFDEF MKTUI}
{$I CfgBoxT.Inc}
{$ELSE}
{$I CfgBoxF.Inc}
{$ENDIF}
