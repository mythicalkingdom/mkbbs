# Step 6: the configuration programs on mktui

Free Vision is replaced program by program. A program is built with `-dMKTUI` once it passes its tests.

## How it works

The facade units `CfgBox`, `CfgColor`, `CfgForm`, `CfgList` and `CfgMenu` are wrappers:
`{$IFDEF MKTUI}{$I XxxT.Inc}{$ELSE}{$I XxxF.Inc}{$ENDIF}`.
`F.Inc` is the old Free Vision code, `T.Inc` the mktui code. The interfaces are the same, so the Cfg* screen units are unchanged.
`CfgTui.pas` holds the screen and the UI object and the CP437 <-> UTF-8 conversion.
`CfgMenuC.Inc` is shared by both menu variants.
The old branch stays until the last program is converted; then the F.Inc files and Free Vision go from build.sh.

## Status

| Program | State |
|---|---|
| mkconfig | on mktui (tests: cfgedittest, fileechoedittest, eventsedittest, mailertest, pwlogintest) |
| mkusered | on mktui (usertest.py); the shell is MKUserTui.pas, the record lines MKUserEdC.Inc are shared with the Free Vision shell |
| mkqwkcfg | on mktui (qwkcfgtest.py); the shell is MKQwkTui.pas |
| mkmenu | on mktui (menutest.py); the shell is MKMenuTui.pas, saving and loading MKMenuEdC.Inc are shared. MKCONFIG_SCREEN (CfgPal) is Free Vision only |
| mkdraw | on mktui (drawtest.py); the screen is MKDrawTui.pas, the shared state MKDrawSt.pas |
| mkread | on mktui (readtest.py, memotest.pas); the screen and editor shell is MKReadTui.pas, the editor engine MKMemo.pas, the commands MKReadCm.Inc |

## Differences for the user (mkconfig)

- Enter in a form field = OK; Tab / Shift-Tab / Up / Down move between fields.
- Choice fields change with Left/Right/Space/+/-.
- Typing appends to a field (no select-all); Ctrl-U clears it.
- Menus are flat (no sub-menus): General, Security, Messages, Fast Options, Files, Events, Chat, EchoMail, Quit.
- Windows are at least 44 columns wide; a form that does not fit says so ("Terminal too small").
