Const
  cmGeneral = 1000;
  cmPaths = 1001;
  cmLanguage = 1002;
  cmNewUsers = 1003;
  cmSecOptions = 1004;
  cmSecNewUser = 1005;
  cmSecAttach = 1006;
  cmSecRequest = 1007;
  cmSecCrash = 1008;
  cmSecForceCrash = 1009;
  cmSecDelete = 1010;
  cmSecUnReceive = 1011;
  cmAddresses = 1012;
  cmPaging = 1013;
  cmModemResp = 1014;
  cmErrorLevels = 1015;
  cmDoors = 1016;
  cmPackers = 1017;
  cmProtocols = 1100;
  cmOfflineType = 1018;
  cmMsgAreas = 1019;
  cmMsgOptions = 1020;
  cmOrigin = 1021;
  cmFastCombined = 1022;
  cmFastAnsi = 1023;
  cmFastHiBit = 1024;
  cmFastTaglines = 1025;
  cmFastFido = 1026;
  cmFastTear = 1027;
  cmFastOffline = 1028;
  cmFastForceOff = 1029;
  cmFastDefComb = 1030;
  cmFastReadOrig = 1031;
  cmFastImpPath = 1032;
  cmFastHidePath = 1033;
  cmFastImpSeen = 1034;
  cmFastHideSeen = 1035;
  cmOffCfg = 1036;
  cmFileAreas = 1037;
  cmFileOptions = 1038;
  cmEvents = 1039;
  cmEchoSys = 1040;
  cmEchoOpt = 1041;
  cmMailer = 1043;
  cmMailLinks = 1044;
  cmRoutes = 1045;
  cmFreq = 1046;
  cmFileEchoes = 1047;
  cmFileEchoOpts = 1048;
  cmFileEchoSys = 1049;
  cmChat = 1050;
  cmQuitCfg = 1042;
  cmQuitDlg = 2000;

Procedure EditConfigSec(Cmd: Word);
  Var
    Sec: SecType;

  Begin
  Case Cmd Of
    cmSecNewUser:    Begin Config^.GetNewUserSec(Sec); EnterSec(Sec, 'New User'); Config^.SetNewUserSec(Sec); End;
    cmSecAttach:     Begin Config^.GetAttachSec(Sec); EnterSec(Sec, 'File Attach'); Config^.SetAttachSec(Sec); End;
    cmSecRequest:    Begin Config^.GetRequestSec(Sec); EnterSec(Sec, 'File Request'); Config^.SetRequestSec(Sec); End;
    cmSecCrash:      Begin Config^.GetCrashNMSec(Sec); EnterSec(Sec, 'Crash NM'); Config^.SetCrashNMSec(Sec); End;
    cmSecForceCrash: Begin Config^.GetForceCrashNMSec(Sec); EnterSec(Sec, 'Force Crash NM'); Config^.SetForceCrashNMSec(Sec); End;
    cmSecDelete:     Begin Config^.GetDeleteSec(Sec); EnterSec(Sec, 'Msg Delete'); Config^.SetDeleteSec(Sec); End;
    cmSecUnReceive:  Begin Config^.GetUnRcvSec(Sec); EnterSec(Sec, 'Msg UnReceive'); Config^.SetUnRcvSec(Sec); End;
    End;
  End;



Function CmdHint(Cmd: Word): String;
  Begin
  CmdHint := '';
  Case Cmd Of
    cmGeneral: CmdHint := 'General Set-up';
    cmPaths: CmdHint := 'Set-up Paths and Directories';
    cmLanguage: CmdHint := 'Set-up Languages';
    cmNewUsers: CmdHint := 'Set-up new user defaults';
    cmSecOptions: CmdHint := 'Security Options';
    cmSecNewUser: CmdHint := 'New User Security';
    cmSecAttach: CmdHint := 'File Attach Security';
    cmSecRequest: CmdHint := 'File Request Security';
    cmSecCrash: CmdHint := 'Crash Netmail Security';
    cmSecForceCrash: CmdHint := 'Security to Force Crash Netmail';
    cmSecDelete: CmdHint := 'Security to Delete Msgs To/From Caller';
    cmSecUnReceive: CmdHint := 'Security to UnReceive a Message';
    cmAddresses: CmdHint := 'Set-up System Addresses';
    cmPaging: CmdHint := 'Set-up Paging options';
    cmModemResp: CmdHint := 'Modem connect response strings';
    cmErrorLevels: CmdHint := 'ErrorLevels for Baud rates';
    cmDoors: CmdHint := 'Doors available from Log-on';
    cmPackers: CmdHint := 'Archive compression setup';
    cmProtocols: CmdHint := 'File transfer protocols and their command lines';
    cmOfflineType: CmdHint := 'Offline Mail Packet Types';
    cmMsgAreas: CmdHint := 'Message area configuration';
    cmMsgOptions: CmdHint := 'Message Configuration Options';
    cmOrigin: CmdHint := 'Set Origin Line Text';
    cmFastCombined: CmdHint := 'Fast Allow Combined Access';
    cmFastAnsi: CmdHint := 'Fast Allow Ansi';
    cmFastHiBit: CmdHint := 'Fast Allow Hi-Bit Characters';
    cmFastTaglines: CmdHint := 'Fast Allow Offline Reader Taglines';
    cmFastFido: CmdHint := 'Fast Add Fido Info';
    cmFastTear: CmdHint := 'Fast Allow Offline Reader Tearlines';
    cmFastOffline: CmdHint := 'Fast Allow Offline Access';
    cmFastForceOff: CmdHint := 'Fast Force for Offline';
    cmFastDefComb: CmdHint := 'Fast Default Combined';
    cmFastReadOrig: CmdHint := 'Fast Use Offline Reader Origin';
    cmFastImpPath: CmdHint := 'Fast Import Path Line';
    cmFastHidePath: CmdHint := 'Fast Hide Imported Path Line';
    cmFastImpSeen: CmdHint := 'Fast Import Seen-By';
    cmFastHideSeen: CmdHint := 'Fast Hide Imported Seen-By';
    cmOffCfg: CmdHint := 'Offline mail options/settings';
    cmFileAreas: CmdHint := 'File Area Configuration';
    cmFileOptions: CmdHint := 'File Transfer Options Configuration';
    cmEvents: CmdHint := 'Setup Events';
    cmEchoSys: CmdHint := 'Systems Exchanging EchoMail';
    cmEchoOpt: CmdHint := 'EchoMail Options';
    cmMailer: CmdHint := 'Mailer (binkp) Settings';
    cmMailLinks: CmdHint := 'Systems the Mailer Calls and Answers';
    cmRoutes: CmdHint := 'Where Netmail for Other Systems is Sent';
    cmFreq: CmdHint := 'Answering File Requests from Other Systems';
    cmFileEchoes: CmdHint := 'File Echoes (TIC): the echoes, the file area of each and the systems they go to';
    cmFileEchoOpts: CmdHint := 'File Echo Options: the check command and the pass-through spool';
    cmFileEchoSys: CmdHint := 'File Echo Systems: TIC and FileFix passwords and groups';
    cmChat: CmdHint := 'Multi-node Chat: the switch (off by default) and the abuse controls';
    cmQuitCfg: CmdHint := 'Quit and Save Changes';
    End;
  End;


Function RunCommand(Cmd: Word): Boolean;
  {the screen of a menu item; False when the number is not one of them}
  Begin
  RunCommand := True;
  Case Cmd Of
      cmPaths: DoCfgPath;
      cmGeneral: DoCfgGen;
      cmLanguage: DoCfgPLan;
      cmNewUsers: DoCfgNUser;
      cmSecOptions: DoCfgSec;
      cmSecNewUser, cmSecAttach, cmSecRequest, cmSecCrash, cmSecForceCrash,
      cmSecDelete, cmSecUnReceive: EditConfigSec(Cmd);
      cmAddresses: DoCfgPAddr;
      cmPaging: DoCfgPage;
      cmModemResp: DoCfgResp;
      cmErrorLevels: DoCfgEL;
      cmDoors: DoPickDoor;
      cmPackers: DoCfgPPack;
      cmProtocols: DoCfgProt;
      cmOfflineType: DoCfgOffType;
      cmMsgAreas: DoCfgMArea;
      cmMsgOptions: ;                  {no screen in the original either}
      cmOrigin: DoCfgOrig;
      cmFastCombined: DoFastPick(1);
      cmFastAnsi: DoFastPick(2);
      cmFastHiBit: DoFastPick(3);
      cmFastTaglines: DoFastPick(4);
      cmFastFido: DoFastPick(5);
      cmFastTear: DoFastPick(6);
      cmFastOffline: DoFastPick(7);
      cmFastForceOff: DoFastPick(8);
      cmFastDefComb: DoFastPick(9);
      cmFastReadOrig: DoFastPick(10);
      cmFastImpPath: DoFastPick(11);
      cmFastHidePath: DoFastPick(12);
      cmFastImpSeen: DoFastPick(13);
      cmFastHideSeen: DoFastPick(14);
      cmOffCfg: EditOffCfgP;
      cmFileAreas: DoCfgFArea;
      cmFileOptions: DoCfgXfer;
      cmEvents: DoCfgEvent;
      cmEchoSys: DoCfgPSys;
      cmEchoOpt: DoCfgEOpt;
      cmMailer: DoCfgMailer;
      cmMailLinks: DoCfgMailLinks;
      cmRoutes: DoCfgRoutes;
      cmFreq: DoCfgFreq;
      cmFileEchoes: DoCfgFileEchoes;
      cmFileEchoOpts: DoCfgFileEchoOpts;
      cmFileEchoSys: DoCfgFileEchoSys;
      cmChat: DoCfgChat;
    Else RunCommand := False;
    End;
  End;

