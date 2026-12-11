{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit CfgForm;   {Data driven entry forms for the configuration editor (Free Vision)}

{ MKTUI defined: the mktui version (CfgTui), else Free Vision.  Both have the same interface (the program builds with -dMKTUI when it has been moved to mktui; MKTUI-STEP6.md). }
{$IFDEF MKTUI}
{$I CfgFormT.Inc}
{$ELSE}
{$I CfgFormF.Inc}
{$ENDIF}
