
{$I MKB.Def}

{
     The menu tree and hints are those of the Object Professional version.
     Screens that are converted are called from HandleEvent; the others show
     a "not converted yet" box.  DoMenu returns what the sysop chose when
     leaving: 1 = save the changes, 2 = leave them unsaved.
}

Interface

Function DoMenu: Word;

Implementation

Uses Objects, Drivers, Views, Menus, App, MsgBox, MKString, MKGlobT, MKCfgAbs,
  CfgPal, CfgPath, CfgGen, CfgNuser, CfgSec, CfgSec2, CfgPage, CfgResp, CfgEl,
  CfgXfer, CfgProt, CfgEopt, CfgPLan, CfgPAddr, CfgPPack, CfgFArea, CfgOff, CfgFast, CfgOrig, CfgPSys, CfgDoor, CfgOffp, CfgEvent, CfgMArea, CfgMail, CfgFEcho, CfgChat;

{$I CfgMenuC.Inc}

Type
  CfgApp = Object(TApplication)
    Chosen: Word;
    Constructor Init;
    Procedure InitMenuBar; Virtual;
    Procedure InitStatusLine; Virtual;
    Procedure HandleEvent(Var Event: TEvent); Virtual;
    Procedure NotYet(Name: String);
    Procedure AskQuit;
    End;

  PCfgStatus = ^CfgStatus;
  CfgStatus = Object(TStatusLine)
    Function Hint(AHelpCtx: Word): String; Virtual;
    End;


Function CfgStatus.Hint(AHelpCtx: Word): String;
  Begin
  Hint := CmdHint(AHelpCtx);
  End;


Constructor CfgApp.Init;
  Begin
  Inherited Init;
  Chosen := 0;
  End;


Procedure CfgApp.InitMenuBar;
  Var
    R: TRect;

  Begin
  GetExtent(R);
  R.B.Y := R.A.Y + 1;
  MenuBar := New(PMenuBar, Init(R, NewMenu(
      NewSubMenu('~G~eneral', hcNoContext,
        NewMenu(
          NewItem('~G~eneral', '', kbNoKey, cmGeneral, cmGeneral,
            NewItem('~B~bs Paths', '', kbNoKey, cmPaths, cmPaths,
            NewItem('~L~anguage', '', kbNoKey, cmLanguage, cmLanguage,
            NewItem('~N~ew Users', '', kbNoKey, cmNewUsers, cmNewUsers,
            NewSubMenu('~S~ecurity', hcNoContext,
            NewMenu(
              NewItem('~O~ptions', '', kbNoKey, cmSecOptions, cmSecOptions,
                NewItem('~N~ew User', '', kbNoKey, cmSecNewUser, cmSecNewUser,
                NewItem('~A~ttach', '', kbNoKey, cmSecAttach, cmSecAttach,
                NewItem('~R~equest', '', kbNoKey, cmSecRequest, cmSecRequest,
                NewItem('~C~rash NM', '', kbNoKey, cmSecCrash, cmSecCrash,
                NewItem('~F~orce Crash NM', '', kbNoKey, cmSecForceCrash, cmSecForceCrash,
                NewItem('~D~elete', '', kbNoKey, cmSecDelete, cmSecDelete,
                NewItem('~U~nReceive', '', kbNoKey, cmSecUnReceive, cmSecUnReceive,
                Nil))))))))),
            NewItem('~A~ddresses', '', kbNoKey, cmAddresses, cmAddresses,
            NewItem('~P~aging', '', kbNoKey, cmPaging, cmPaging,
            NewItem('~M~odem Resp', '', kbNoKey, cmModemResp, cmModemResp,
            NewItem('~E~rrorLevels', '', kbNoKey, cmErrorLevels, cmErrorLevels,
            NewItem('~D~oors', '', kbNoKey, cmDoors, cmDoors,
            NewItem('Pa~c~kers', '', kbNoKey, cmPackers, cmPackers,
            NewItem('~T~ransfer Protocols', '', kbNoKey, cmProtocols, cmProtocols,
            NewItem('~O~ffline Type', '', kbNoKey, cmOfflineType, cmOfflineType,
            Nil)))))))))))))),
        NewSubMenu('~M~essages', hcNoContext,
        NewMenu(
          NewItem('~A~reas', '', kbNoKey, cmMsgAreas, cmMsgAreas,
            NewItem('~M~sg Options', '', kbNoKey, cmMsgOptions, cmMsgOptions,
            NewItem('~O~rigin Lines', '', kbNoKey, cmOrigin, cmOrigin,
            NewSubMenu('~F~ast Options', hcNoContext,
            NewMenu(
              NewItem('~C~ombined', '', kbNoKey, cmFastCombined, cmFastCombined,
                NewItem('~A~nsi', '', kbNoKey, cmFastAnsi, cmFastAnsi,
                NewItem('~H~i-Bit Chars', '', kbNoKey, cmFastHiBit, cmFastHiBit,
                NewItem('~T~aglines', '', kbNoKey, cmFastTaglines, cmFastTaglines,
                NewItem('~F~ido Info', '', kbNoKey, cmFastFido, cmFastFido,
                NewItem('~R~eader Tearlines', '', kbNoKey, cmFastTear, cmFastTear,
                NewItem('~O~ffline', '', kbNoKey, cmFastOffline, cmFastOffline,
                NewItem('Forc~e~ Offline', '', kbNoKey, cmFastForceOff, cmFastForceOff,
                NewItem('~D~efault Combined', '', kbNoKey, cmFastDefComb, cmFastDefComb,
                NewItem('Reader Or~i~gin', '', kbNoKey, cmFastReadOrig, cmFastReadOrig,
                NewItem('I~m~port Path', '', kbNoKey, cmFastImpPath, cmFastImpPath,
                NewItem('Hide ~P~ath', '', kbNoKey, cmFastHidePath, cmFastHidePath,
                NewItem('Import ~S~een-By', '', kbNoKey, cmFastImpSeen, cmFastImpSeen,
                NewItem('Hide See~n~-By', '', kbNoKey, cmFastHideSeen, cmFastHideSeen,
                Nil))))))))))))))),
            NewItem('Off~l~ine', '', kbNoKey, cmOffCfg, cmOffCfg,
            Nil)))))),
        NewSubMenu('~F~iles', hcNoContext,
        NewMenu(
          NewItem('~A~reas', '', kbNoKey, cmFileAreas, cmFileAreas,
            NewItem('~O~ptions', '', kbNoKey, cmFileOptions, cmFileOptions,
            Nil))),
        NewItem('~E~vents', '', kbNoKey, cmEvents, cmEvents,
        NewItem('C~h~at', '', kbNoKey, cmChat, cmChat,
        NewSubMenu('E~c~hoMail', hcNoContext,
        NewMenu(
          NewItem('~S~ystems', '', kbNoKey, cmEchoSys, cmEchoSys,
            NewItem('~O~ptions', '', kbNoKey, cmEchoOpt, cmEchoOpt,
            NewItem('~M~ailer', '', kbNoKey, cmMailer, cmMailer,
            NewItem('Mailer ~L~inks', '', kbNoKey, cmMailLinks, cmMailLinks,
            NewItem('~R~outing', '', kbNoKey, cmRoutes, cmRoutes,
            NewItem('~F~ile Requests', '', kbNoKey, cmFreq, cmFreq,
            NewItem('File ~E~choes', '', kbNoKey, cmFileEchoes, cmFileEchoes,
            NewItem('File Echo O~p~tions', '', kbNoKey, cmFileEchoOpts, cmFileEchoOpts,
            NewItem('File Echo S~y~stems', '', kbNoKey, cmFileEchoSys, cmFileEchoSys,
            Nil)))))))))),
        NewItem('~Q~uit', '', kbNoKey, cmQuitCfg, cmQuitCfg,
        Nil)))))))
    )));
  End;


Procedure CfgApp.InitStatusLine;
  Var
    R: TRect;

  Begin
  GetExtent(R);
  R.A.Y := R.B.Y - 1;
  StatusLine := New(PCfgStatus, Init(R,
    NewStatusDef(0, $FFFF,
      NewStatusKey('~F10~ Menu', kbF10, cmMenu,
      NewStatusKey('~Alt-X~ Quit', kbAltX, cmQuitDlg, Nil)),
    Nil)));
  End;


Procedure CfgApp.NotYet(Name: String);
  Begin
  MessageBox('"' + Name + '" has not been converted to Free Vision yet.',
    Nil, mfInformation + mfOKButton);
  End;


Procedure CfgApp.AskQuit;
  Begin
  Case MessageBox('Save the changes to the configuration?', Nil,
    mfConfirmation + mfYesNoCancel) Of
    cmYes: Begin Chosen := 1; EndModal(cmQuit); End;
    cmNo: Begin Chosen := 2; EndModal(cmQuit); End;
    End;
  End;


Procedure CfgApp.HandleEvent(Var Event: TEvent);
  Begin
  Inherited HandleEvent(Event);
  If Event.What = evCommand Then
    Begin
    Case Event.Command Of
      cmQuitDlg, cmQuitCfg: AskQuit;
      Else If Not RunCommand(Event.Command) Then Exit;
      End;
    ClearEvent(Event);
    End;
  End;


Function DoMenu: Word;
  Var
    A: CfgApp;

  Begin
  MaroonOn;
  A.Init;
  A.Run;
  DoMenu := A.Chosen;
  A.Done;
  MaroonOff;
  End;


End.
