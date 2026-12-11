{ SPDX-License-Identifier: GPL-3.0-or-later }
Program MKMenu;

{$I MKB.Def}

{
     Menu editor for the MK BBS (mktui, text mode): edits the *.MNU files.

        mkmenu [menufile]        MK (or RA, QUICK, SBBS) names the BBS config directory

     Without a file name the *.MNU files of the BBS are listed to choose from;
     a name without a path is looked for in the menu directory.  Converted from
     the Object Professional MKMENU.

        Enter        edit the item         Ins / Alt-V   insert a line
        Del / Alt-Y  delete the line       Alt-P         menu prompt and colours
        Alt-L        load a menu file      Alt-S         save the menu file
        Alt-Z        clear (new menu)      F1 / Alt-H    help
        Esc / Alt-X  leave (asks to save)

     The DOS shell (Alt-J) and the mouse fast-action menu of the old version are
     gone; the menu bar has everything.
}

Uses
   Dos,
  MKString, MKFile, MKGlobT, MKMenuCf, CfgBox, CfgList, MKMenuTui;


Begin
InitMenuEditor;
Modified := False;

RunMenuTui;

DoneMenuEditor;
End.
