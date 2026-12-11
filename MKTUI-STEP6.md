# Step 6: the configuration programs on mktui

Done (2026-12-11): every program runs on mktui and Free Vision is gone.  There is no `-dMKTUI` switch any more, no `F.Inc`/`T.Inc` split (the facade units hold the mktui code), and `CfgPal` and `MKKbd` are deleted.  This file is the record of how the move went.

## How it works

The facade units `CfgBox`, `CfgColor`, `CfgForm`, `CfgList` and `CfgMenu` keep the interfaces of the Object Professional / Free Vision days, so the Cfg* screen units are unchanged; their code is mktui (TuiUi, TuiForm, TuiList, TuiMenuBar, TuiAttr).
`CfgTui.pas` holds the screen and the UI object and the CP437 <-> UTF-8 conversion.
`CfgMenuC.Inc` is shared by the menu variants.  Each program has a shell unit (`MKUserTui`, `MKQwkTui`, `MKMenuTui`, `MKDrawTui`, `MKReadTui`) for its screen and keys.
The multi-line editor engine of mkread is `TuiMemo` in mktui (v0.0.4).

## Status

| Program | State |
|---|---|
| mkconfig | on mktui (tests: cfgedittest, fileechoedittest, eventsedittest, mailertest, pwlogintest) |
| mkusered | on mktui (usertest.py); the shell is MKUserTui.pas, the record lines MKUserEdC.Inc are shared by the shell |
| mkqwkcfg | on mktui (qwkcfgtest.py); the shell is MKQwkTui.pas |
| mkmenu | on mktui (menutest.py); the shell is MKMenuTui.pas, saving and loading MKMenuEdC.Inc are shared. |
| mkdraw | on mktui (drawtest.py); the screen is MKDrawTui.pas, the shared state MKDrawSt.pas |
| mkread | on mktui (readtest.py, tuimemotest in mktui); the screen and editor shell is MKReadTui.pas, the editor engine TuiMemo (mktui), the commands MKReadCm.Inc |

## Differences for the user (mkconfig)

- A form: Enter goes to the next field (on OK it accepts); Ctrl+S or F10 accepts from any field; Esc asks before discarding changes (mktui v0.0.6). Tab / Shift-Tab / Up / Down move between fields.
- Choice fields change with Left/Right/Space/+/-.
- Typing appends to a field (no select-all); Ctrl-U clears it.
- Menus are flat (no sub-menus): General, Security, Messages, Fast Options, Files, Events, Chat, EchoMail, Quit.
- Windows are at least 44 columns wide; a form that does not fit says so ("Terminal too small").
