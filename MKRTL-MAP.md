# MKRTL map: the units of `src/` and who uses whom

Made by `tools/depmap.py` (run it again to refresh; `--check` tests that the seed list uses nothing outside itself).  271 units, 175710 lines of Pascal.

## The seed list of MKRTL

| unit | lines | project units it uses | compiler units that mark a platform | used by (units) |
|---|---|---|---|---|
| Crc16 | 67 | - | - | 1 |
| Crc32 | 113 | - | - | 9 |
| MKCp437 | 131 | MKString | - | 17 |
| MKDos | 98 | - | Dos | 27 |
| MKExtColor | 344 | MKString | - | 7 |
| MKFFile | 335 | MKFile | - | 2 |
| MKFdIO | 870 | - | BaseUnix, Sockets, Termio, Unix, WinSock2, Windows | 28 |
| MKFile | 1744 | MKFileWin, MKPlat, MKString | BaseUnix, Dos | 155 |
| MKFileWin | 231 | - | Windows | 1 |
| MKFold | 126 | MKCp437 | - | 2 |
| MKFtp | 590 | MKFile, MKNet, MKSock, MKTlsLib | ctypes | 1 |
| MKHttp | 438 | MKFile, MKNet, MKSha256, MKSock, MKTlsLib | ctypes | 2 |
| MKJsonSafe | 143 | - | - | 3 |
| MKNet | 597 | MKSock | Sockets, ctypes | 11 |
| MKPlat | 330 | - | BaseUnix, Unix, Windows | 51 |
| MKSgr | 162 | - | - | 4 |
| MKSha256 | 245 | - | - | 6 |
| MKSignal | 89 | - | BaseUnix, Windows, ctypes | 4 |
| MKSock | 506 | MKFile | BaseUnix, Sockets, WinSock2, ctypes | 11 |
| MKString | 794 | - | Dos | 150 |
| MKTls | 260 | MKSock, MKTlsLib | ctypes | 3 |
| MKTlsLib | 103 | - | ctypes | 3 |

**Blockers** (a seed unit that uses a unit outside the list): none

Include files that travel with them: MKB.Def (Crc16), MKB.Def (Crc32), MKB.Def (MKCp437), MKB.Def (MKDos), MKB.Def (MKExtColor), MKB.Def (MKFFile), MKB.Def (MKFile), MKB.Def (MKFold), MKFoldTab.Inc (MKFold), MKB.Def (MKSgr), MKB.Def (MKSha256), MKB.Def (MKString); `MKB.Def` (the compiler switches every unit includes), `MKFoldTab.Inc` and `tools/gen-fold-table.py`.

## Units that use the seed list but are small and general (candidates to follow)

CfgForm (938 lines, used by 30), CfgGlob (64 lines, used by 14), CfgPal (120 lines, used by 5), MKBanList (447 lines, used by 3), MKComAbs (671 lines, used by 40), MKDoorCfg (322 lines, used by 4), MKDupe (253 lines, used by 3), MKExtCfg (284 lines, used by 3), MKFileList (342 lines, used by 8), MKKbd (524 lines, used by 6), MKMisc (345 lines, used by 14), MKProc (619 lines, used by 22), MKSandbox (167 lines, used by 4), MKTic (538 lines, used by 3), MKU8Cell (554 lines, used by 10), MKUpCfg (447 lines, used by 4), MKVCrt (498 lines, used by 20), MKWild (76 lines, used by 3)

## Leaf units (they use no project unit): 24

CfgBox, CfgList, CompDt, Crc16*, Crc32*, MKApiScope, MKDos*, MKEvent, MKFdIO*, MKFileWin*, MKJsonSafe*, MKLogHook, MKPipe, MKPlat*, MKPromptEsc, MKReadO, MKSdNotify, MKSgr*, MKSha256*, MKSignal*, MKString*, MKTlsLib*, MKTuiCp, MKU8Line

(* = in the seed list)

## Cycles

MKCmd, MKCodes, MKLogOn, MKMiscB, MKOffExt, MKOfflin, MKQuest

## The most used units (the ones that are hardest to move)

| unit | lines | used by | layer |
|---|---|---|---|
| MKFile* | 1744 | 155 | 1 |
| MKString* | 794 | 150 | 0 |
| MKGlobT | 621 | 144 | 2 |
| MKCfgAbs | 2328 | 130 | 3 |
| MKPlat* | 330 | 51 | 0 |
| MKMsgAbs | 706 | 41 | 3 |
| MKComAbs | 671 | 40 | 1 |
| MKDoor | 4619 | 39 | 6 |
| MKRCfgMK | 2403 | 38 | 4 |
| CfgForm | 938 | 30 | 1 |
| MKFdIO* | 870 | 28 | 0 |
| MKCfgNew | 33 | 27 | 6 |
| MKDos* | 98 | 27 | 0 |
| CfgList | 389 | 26 | 0 |
| MKCfgQB | 2819 | 24 | 4 |
| MKCfgSB | 2883 | 24 | 4 |
| MKProc | 619 | 22 | 2 |
| MKRCfgRA | 1880 | 22 | 4 |
| MKVCrt | 498 | 20 | 2 |
| MKLogEnt | 152 | 19 | 4 |
| MKOpen | 137 | 17 | 6 |
| MKCp437* | 131 | 17 | 1 |
| MKPwd | 274 | 16 | 5 |
| CfgGlob | 64 | 14 | 1 |
| MKMisc | 345 | 14 | 1 |

## Layers

Layer 0 is a unit that uses no project unit; layer N uses at most layer N-1.  The seed list should come out as layers 0 to 2 with nothing above it.

| layer | units |
|---|---|
| 0 | 24 units: CfgBox, CfgList, CompDt, **Crc16**, **Crc32**, MKApiScope, **MKDos**, MKEvent, **MKFdIO**, **MKFileWin**, **MKJsonSafe**, MKLogHook, MKPipe, **MKPlat**, MKPromptEsc, MKReadO, MKSdNotify, **MKSgr**, **MKSha256**, **MKSignal**, **MKString**, **MKTlsLib**, MKTuiCp, MKU8Line |
| 1 | 11 units: CfgEPack, CfgForm, CfgGlob, CfgPal, MKComAbs, **MKCp437**, **MKExtColor**, **MKFile**, MKMisc, MKTuiKeys, MKTuiScr |
| 2 | 33 units: CfgColor, MKApiLimit, MKBTF, MKCat, MKComFd, MKComTelnet, MKComWS, MKDoorCfg, MKDrawCf, MKDupe, MKExtCfg, **MKFFile**, MKFileList, **MKFold**, MKGlobT, MKHubReplay, MKHubScr, MKKbd, MKLC, MKPack, MKProc, MKSandbox, **MKSock**, MKStatsRead, MKStatsRep, MKStr, MKTarGz, MKTic, MKU8Cell, MKUpCfg, MKVCrt, MKWild, MkTagLn |
| 3 | 17 units: CfgSec2, MKCfgAbs, MKChatCore, MKComStd, MKHubExec, MKHubTalk, MKMsgAbs, MKMusic, **MKNet**, MKPty, MKScrn, MKSnoop, MKSpawn, **MKTls**, MKU8File, MKU8Key, MKU8Sub |
| 4 | 61 units: CCvt, CfgAddr, CfgChat, CfgDoor, CfgEl, CfgEopt, CfgEvent, CfgFEcho, CfgFast, CfgFile, CfgGen, CfgLang ... |
| 5 | 22 units: CfgESys, CfgFArea, CfgPAddr, CfgPLan, CfgPPack, Default, MKBFile, MKBbsSsh, MKCfgJs, MKDraw, MKListen, MKLower ... |
| 6 | 14 units: CfgMsg, CfgPSys, MKApiDupe, MKApiTok, MKCfgCvt, MKCfgNew, MKConnCrypt, MKDoor, MKName, MKNodeHost, MKOpen, MKPwConv ... |
| 7 | 39 units: CfgMArea, MKAllFiles, MKApiData, MKApiIdem, MKApiSelf, MKApiTokTool, MKBackup, MKBan, MKBinkCfg, MKCFile, MKCallerIO, MKChat ... |
| 8 | 17 units: CfgMenu, MKApiMetrics, MKBasicRun, MKConnCall, MKDosDoor, MKHostW, MKLuaRun, MKMenu, MKMon, MKOffBwv, MKOffDL, MKOffTxt ... |
| 9 | 8 units: MKApiAct, MKConfig, MKConnUi, MKDraw8, MKHost, MKOffExt, MKOffQwk, MKQwkG |
| 10 | 5 units: CfgQwk, MKConnect, MKOfflin, MKQwkO, MKScript |
| 11 | 6 units: MKCodes, MKQwk, MKQwkApi, MKQwkCfg, MKQwkLog, MKQwkNet |
| 12 | 4 units: MKApi, MKCD, MKExtRun, MKQuest |
| 13 | 2 units: MKEnter, MKUpload |
| 14 | 3 units: HdrEnt, MKMRead, MKPage |
| 15 | 2 units: MKMiscB, MKRead |
| 16 | 1 units: MKLogOn |
| 17 | 1 units: MKCmd |
| 18 | 1 units: MK |

## Who uses the seed units (how far a move reaches)

* **Crc16**: MKProt
* **Crc32**: MKApiAct, MKGlobT, MKMisc, MKMsgEzy, MKMsgJam, MKProt, MKQwkImp, MKTic, MKToss
* **MKCp437**: MKAllFiles, MKApiAct, MKApiData, MKCat, MKCfgJs, MKConnCall, MKConnect, MKDoor, MKExtRun, MKFold, MKHost, MKKbd, MKMonMail, MKMsgPkt, MKMsgQwk, MKU8Ans, MKUpCore
* **MKDos**: MKCFile, MKCmd, MKCodes, MKDoor, MKEnter, MKHostW, MKLogEnt, MKLogOn, MKMRead, MKMiscB, MKMsgEzy, MKMsgFid, MKMsgJam, MKMsgMer, MKMsgSqu, MKMsgSyn, MKOffQwk, MKOffXfer, MKOfflin, MKProt, MKQuest, MKQwkG, MKQwkO, MKRead, MKShell, MKUserFm, MKUsrAbs
* **MKExtColor**: MKAvatar, MKDoor, MKU8Ans, MKU8Cell, MKU8File, MKU8Scr, MKU8Ui
* **MKFFile**: MKMsgFid, MKQwkG
* **MKFdIO**: CfgPal, MKApi, MKApiAct, MKApiDupe, MKApiIdem, MKApiLimit, MKApiTok, MKBbsSsh, MKCat, MKChatCore, MKComFd, MKComStd, MKConnCall, MKConnUi, MKConnect, MKHatch, MKHubTalk, MKListen, MKMon, MKMsgQwk, MKQwkApi, MKQwkNet, MKScript, MKShell, MKSpawn, MKStats, MKToss, MKTuiKeys
* **MKFile**: CfgQwk, HdrEnt, MK, MKAllFiles, MKApi, MKApiAct, MKApiData, MKApiDupe, MKApiIdem, MKApiLimit, MKApiTok, MKApiTokTool, MKBFile, MKBTF, MKBackup, MKBan, MKBanList, MKBbsSsh, MKBinkCfg, MKBinkQ, MKCD, MKCFile, MKCallerIO, MKCat, MKCfgAbs, MKCfgCvt, MKCfgJs, MKCfgMK, MKCfgQB, MKCfgRA, MKCfgSB, MKCfgTxt, MKChat, MKChatCore, MKChatCtl, MKCheck, MKCmd, MKCodes, MKConnBook, MKConnCall ... (115 more)
* **MKFileWin**: MKFile
* **MKFold**: MKDoor, MKU8Ans
* **MKFtp**: MKQwkNet
* **MKHttp**: MKMcp, MKQwkNet
* **MKJsonSafe**: MKApi, MKApiAct, MKMcp
* **MKNet**: MKBan, MKBanList, MKCheck, MKComClient, MKFtp, MKHttp, MKListen, MKMonMail, MKNodeHost, MKProxy, MKQwkNet
* **MKPlat**: MKAllFiles, MKApi, MKApiAct, MKApiData, MKApiDupe, MKApiIdem, MKApiTok, MKApiTokTool, MKBTF, MKBackup, MKBan, MKBanList, MKChatCore, MKCheck, MKComAbs, MKComFd, MKComTelnet, MKComWS, MKConnCall, MKDosDoor, MKDraw, MKFile, MKFileCheck, MKFileIdx, MKGlobT, MKHubReplay, MKHubScr, MKHubTalk, MKListen, MKMaint, MKMon, MKMonMail, MKMsgConv, MKMsgMer, MKMsgPkt, MKMsgQwk, MKMsgSyn, MKProt, MKProxy, MKPwd ... (11 more)
* **MKSgr**: MKCat, MKConnCall, MKDoor, MKDraw
* **MKSha256**: MKApiDupe, MKApiIdem, MKApiTok, MKConnCrypt, MKHttp, MKPwd
* **MKSignal**: MKBbsSsh, MKConnCall, MKListen, MKTuiKeys
* **MKSock**: MKApiAct, MKApiData, MKFtp, MKHostW, MKHttp, MKListen, MKMon, MKMonMail, MKNet, MKSnoop, MKTls
* **MKString**: CCvt, CfgAddr, CfgChat, CfgDoor, CfgEPack, CfgESys, CfgEl, CfgEopt, CfgEvent, CfgFArea, CfgFEcho, CfgFast, CfgFile, CfgForm, CfgGen, CfgGlob, CfgLang, CfgMArea, CfgMail, CfgMenu, CfgMsg, CfgNuser, CfgOffp, CfgOrig, CfgPAddr, CfgPLan, CfgPPack, CfgPSys, CfgPack, CfgPage, CfgPath, CfgProt, CfgQwk, CfgResp, CfgSec, CfgXfer, Default, HdrEnt, MK, MKApiAct ... (110 more)
* **MKTls**: MKComClient, MKListen, MKSess
* **MKTlsLib**: MKFtp, MKHttp, MKTls

## Programs (units no other unit uses)

CfgEPack, MK, MKAllFiles, MKApi, MKApiTokTool, MKBackup, MKBan, MKBbsSsh, MKBinkCfg, MKCat, MKCfgCvt, MKChatCtl, MKCheck, MKConfig, MKConnect, MKDraw, MKDraw8, MKEvents, MKFileCheck, MKFreq, MKHatch, MKLC, MKListMsgArea, MKListen, MKLower, MKMaint, MKMcp, MKMenu, MKMon, MKMsgConv, MKNodeIdx, MKNodeList, MKPwConv, MKQwk, MKQwkCfg, MKRead, MKSetup, MKStatsRep, MKToss, MKUserEd, MKUserPack, MKUserPurge, MKUsrAbs

## Outside the compiler: what else the seed units reach

* Tests that would move with them: `tests/filecalls.py`, and the Pascal tests that only use seed units (see below).
* Pascal tests that use only seed units: none
