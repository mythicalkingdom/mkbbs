{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKCodes;
{$I MKB.Def}

Interface

Uses MKFile, MKGlobT, MKComAbs;


Type DisplayInfoType = Record
  DFile: File;
  TmpStr : String;
  CharsRead: Word;
  NoAbort: Boolean;
  HotStop: Boolean;
  HotStr: String;
  KeyChar: Char;
  TChar: Char;
  FileName: String;
  DisplayError: Word;
  PipeD: Char;         {a pipe code: its first digit (state 6)}
  Streaming: Boolean;  {DisplayStr is called for the pieces of a file: a pipe code can go over from one piece to the next}
  Utf8: Boolean;       {the screen is a .utf file: its bytes from 128 on go to the caller as they are}
  State: Word;         {0=normal 1=^F 2=^K 3=^T, the period letter comes 4=^T<period>, the item letter comes, 5=a pipe code: its first digit comes, 6=its second digit comes}
  StatPeriod: Char;    {the period letter of a ^T code}
  Sec: SecType;
  End;


Type BbsDisplayObj = Object
  DInfo: ^DisplayInfoType;
  Procedure Init;
  Procedure Done;
  Function GetError: Word;
  Procedure LogError;                       {a screen that a menu item or a questionnaire names could not be displayed: said in the log}
  Function DisplayBbsFile(FileName: String; HotStr: String): Char;
  Function ScreenFileExpand(FileName: String): String;
  Procedure DisplayStr(Var DStr: String); {translate codes and display}
  Procedure ResetState; {reset state}
  End;


Var
  BbsDisplay: BbsDisplayObj;


Implementation

Uses
      MKVCrt,
  MKDoor, MKCfgAbs, MKString, MKSys, MKDos, MKAvatar, MKOfflin, MKLogHook, MKStatsRead, MKPipe;



Procedure BbsDisplayObj.Init;
  Begin
  New(DInfo);
  DInfo^.Utf8 := False;
  DInfo^.Streaming := False;
  ResetState;
  End;


Procedure BbsDisplayObj.LogError;
  Begin
  If DInfo^.DisplayError <> 0 Then
    BbsLog('Screen ' + DInfo^.FileName + ' could not be displayed (' + LoadWhy(DInfo^.DisplayError) + ')');
  End;


Procedure BbsDisplayObj.Done;
  Begin
  Dispose(DInfo);
  End;


Procedure BbsDisplayObj.ResetState;
  Begin
  DInfo^.State := 0;
  DInfo^.NoAbort := False;
  DInfo^.HotStop := False;
  DInfo^.HotStr := '';
  DInfo^.KeyChar := #0;
  DInfo^.DisplayError := 0;
  End;


Procedure BbsDisplayObj.DisplayStr(Var DStr: String);
  Type  ByteArray = Array[1..4] of Byte;
  Var
    i: Word;
    HotCount: Word;
    PipeN: Word;

  Const
    HotFreq = 16;

  Begin
  User.GetUserSec(DInfo^.Sec);
  HotCount := HotFreq;
  User.CheckInput;
  i := 1;
  While ((i <= Length(DStr)) and (User.Ok) and (Not DInfo^.HotStop)) Do
    Begin
    If InAvatar Then
      User.DisplayChr(DStr[i])
    Else
    Case DInfo^.State Of
      0: Begin
         Case DStr[i] Of
           '': User.WaitEnter;
           '': DInfo^.NoAbort := True;
           '': DInfo^.NoAbort := False;
           '': User.SetMore(True);
           '': User.SetMore(False);
           '': DInfo^.State := 1;
           #20: DInfo^.State := 3;                {^T: statistics, a period letter and an item letter follow (MKStatsRead)}
           #9 : User.DisplayStr('        ');
           #10: Begin
                User.DisplayChr(#10);
                User.CheckMore;
                If User.StopMore Then
                  DInfo^.HotStop := True;
                End;
           '': DInfo^.State := 2;
           '': User.ClearScreen;
           '': Delay(1000);
           #26: ;
           '|': If Config^.GetPipeCodes Then
                  DInfo^.State := 5
                Else
                  User.DisplayChr('|');
           Else
             If DInfo^.Utf8 And (DStr[i] >= #128) Then
               User.DisplayUtf8Byte(DStr[i])
             Else
               User.DisplayChr(DStr[i]);
           End;
         End;
      1: Begin                {^F}
         DInfo^.State := 0;
         Case UpCase(DStr[i]) Of
           '': Begin
                User.DisplayChr('');
                DInfo^.State := 1;
                End;
           '': Begin
                User.DisplayChr('');
                DInfo^.State := 2;
                End;
           'A': User.DisplayStr(User.GetUserName);
           'B': User.DisplayStr(User.GetUserCity);
           'C': User.DisplayStr(User.GetUserPwdShown);
           'D': User.DisplayStr(User.GetUserDataPhone);
           'E': User.DisplayStr(User.GetUserVoicePhone);
           'F': User.DisplayStr(User.GetUserLastDate);
           'G': User.DisplayStr(User.GetUserLastTime);
           'H': User.DisplayStr(Flag2Str(ByteArray(DInfo^.Sec.Flags)[1]));
           'I': User.DisplayStr(Flag2Str(ByteArray(DInfo^.Sec.Flags)[2]));
           'J': User.DisplayStr(Flag2Str(ByteArray(DInfo^.Sec.Flags)[3]));
           'K': User.DisplayStr(Flag2Str(ByteArray(DInfo^.Sec.Flags)[4]));
           'L': User.DisplayStr(CommaStr(User.GetUserCredit - User.GetUserPending));
           'M': User.DisplayStr(CommaStr(User.GetUserMsgsEntered));
           'N': User.DisplayStr(CommaStr(User.GetUserCombRead));
           'O': User.DisplayStr(CommaStr(DInfo^.Sec.Level));
           'P': User.DisplayStr(CommaStr(User.GetUserTimesCalled));
           'Q': User.DisplayStr(CommaStr(User.GetUserULFiles));
           'R': User.DisplayStr(CommaStr(User.GetUserULK));
           'S': User.DisplayStr(CommaStr(User.GetUserDLFiles));
           'T': User.DisplayStr(CommaStr(User.GetUserDLK));
           'U': User.DisplayStr(CommaStr(User.GetUserElapsed));
           'V': User.DisplayStr(CommaStr(User.GetUserScrLength));
           'W': User.DisplayStr(ExtractWord(User.GetUserName,1));
           'X': If User.GetUserAnsi Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           'Y': If User.GetUserMore Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           'Z': If User.GetUserScrnClr Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '0': If User.GetUserFullEd Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '8': If User.GetUserAvatar Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '!': User.DisplayStr(CommaStr(User.GetUserOffMax));
           '@': User.DisplayStr(CommaStr(User.GetUserOffConfMax));
           '#': If GetUserOffTypeNum > 0 Then
                  User.DisplayStr(Prompts.GetString(345 + GetUserOffTypeNum));
                  {offline mail packet type}
           '$': If GetUserProtNum > 0 Then
                  User.DisplayStr(Config^.GetProtName(GetUserProtNum));
                  {protocol type}
           '%': If GetUserPackerNum > 0 Then
                  User.DisplayStr(Config^.GetPackName(GetUserPackerNum));
                  {packer type}
           '^': User.DisplayStr(Prompts.GetString(370));
           '&': User.DisplayStr(Prompts.GetString(371));
           '*': User.DisplayStr(Prompts.GetString(372));
           '(': User.DisplayStr(Prompts.GetString(373));
           ')': User.DisplayStr(Prompts.GetString(374));
           '-': User.DisplayStr(Prompts.GetString(375));
           '=': User.DisplayStr(Prompts.GetString(376));
           ';': User.DisplayStr(Prompts.GetString(377));
           ':': User.DisplayStr(Prompts.GetString(378));
           '<': User.DisplayStr(Prompts.GetString(379));
           End;
         End;
      2: Begin                {^K}
         DInfo^.State := 0;
         Case UpCase(DStr[i]) Of
           '': Begin
                User.DisplayChr('');
                DInfo^.State := 1;
                End;
           '': Begin
                User.DisplayChr('');
                DInfo^.State := 2;
                End;
           'A': User.DisplayStr(CommaStr(User.GetSystemCalls));
           'B': User.DisplayStr(User.GetSystemLastCaller);
           'C': User.DisplayStr(CommaStr(SysStats.GetNumberOfMsgs));
           'D': User.DisplayStr(CommaStr(1));
           'E': User.DisplayStr(CommaStr(SysStats.GetNumberOfMsgs));
           'F': User.DisplayStr(CommaStr(User.GetUserPageTimes));
           'G': User.DisplayStr(DowStr(GetDow));
           'H': User.DisplayStr(CommaStr(SysStats.GetNumUsers));
           'I': User.DisplayStr(Copy(TimeStr(GetDosDate),1,5));
           'J': User.DisplayStr(FormattedDosDate(GetDosDate, Prompts.GetString(58)));
           'K': User.DisplayStr(CommaStr(User.GetUserSecondsOn Div 60));
           'L': User.DisplayStr(CommaStr(User.GetUserSecondsOn));
           'M': User.DisplayStr(CommaStr(
                 (User.GetUserElapsed + User.GetUserSecondsOn) Div 60));
           'N': User.DisplayStr(CommaStr(
                 User.GetUserElapsed + User.GetUserSecondsOn));
           'O': User.DisplayStr(CommaStr(User.TimeRemain Div 60));
           'P': User.DisplayStr(CommaStr(User.TimeRemain));
           'Q': User.DisplayStr(CommaStr(User.GetUserTimeLimit));
           'R': User.DisplayStr(CommaStr(User.GetUserBaud));
           'S': User.DisplayStr(DowShortStr(GetDow));
           'T': User.DisplayStr(CommaStr(User.GetUserDLLimit));
           'V': User.DisplayStr(User.GetNextEventStr);
           'Y': User.DisplayStr(Config^.GetMsgName(User.GetUserMsgTemplate));
           'Z': User.DisplayStr(Config^.GetFileAreaName(User.GetUserFileTemplate));
           '1': User.DisplayStr(CommaStr(User.GetUserMsgTemplate));
           '2': User.DisplayStr(CommaStr(User.GetUserFileTemplate));
           '!': If User.GetUserOffNew Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '@': If User.GetUserOffScrn Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '#': If User.GetUserOffBull Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '$': If User.GetUserOffVerify Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '^': If User.GetUserOffFlag Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '&': If User.GetUserOffOwn Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '*': If User.GetUserOffAllYour Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           '(': If User.GetUserOffZero Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           ')': If User.GetUserOffGate Then
                  User.DisplayStr(Prompts.GetString(18))
                Else
                  User.DisplayStr(Prompts.GetString(19));
           End;
         End;
      3: Begin                {^T<period>: a wrong period letter is taken with its item letter, nothing is shown}
         DInfo^.StatPeriod := UpCase(DStr[i]);
         DInfo^.State := 4;
         End;
      4: Begin                {^T<period><item>}
         DInfo^.State := 0;
         User.DisplayStr(StatCodeText(DInfo^.StatPeriod, DStr[i], User.GetUserName, WithBackSlash(Config^.GetBbsPath) + 'stats'));
         End;
      5: Begin                {| : a pipe code (MKPipe) needs a digit; anything else and the bar was just a bar}
         If DStr[i] In ['0'..'9'] Then
           Begin
           DInfo^.PipeD := DStr[i];
           DInfo^.State := 6;
           End
         Else
           Begin
           DInfo^.State := 0;
           User.DisplayChr('|');
           Dec(i);                {the character is looked at again, as the first of a new piece of text}
           End;
         End;
      6: Begin                {|<digit>}
         DInfo^.State := 0;
         If PipeDigits(DInfo^.PipeD, DStr[i], PipeN) Then
           User.DisplayAttr(PipeAttr(PipeN, TextAttr))
         Else
           Begin
           User.DisplayChr('|');
           User.DisplayChr(DInfo^.PipeD);
           Dec(i);
           End;
         End;
      End; {End Case}
    Dec(HotCount);
    If HotCount < 1 Then
      Begin
      HotCount := HotFreq;
      If User.InputChr(DInfo^.TChar) Then
        Begin
        DInfo^.TChar := UpCase(DInfo^.TChar);
        If ((DInfo^.TChar <> #0) And (Pos(DInfo^.TChar, DInfo^.HotStr) > 0)) Then
          Begin
          DInfo^.KeyChar := DInfo^.TChar;
          DInfo^.HotStop := True;
          CommFlushOut;
          End; {End Good char}
        End; {End If InputChar}
      End; {End If HotCount < 1}
    Inc(I);
    End;
  If (Not DInfo^.Streaming) And (DInfo^.State >= 5) Then
    Begin                        {a piece of text that ends inside a pipe code: it was not one}
    If DInfo^.State = 6 Then
      Begin
      User.DisplayChr('|');
      User.DisplayChr(DInfo^.PipeD);
      End
    Else
      User.DisplayChr('|');
    DInfo^.State := 0;
    End;
  End;


Function BbsDisplayObj.GetError: Word;
  Begin
  GetError := DInfo^.DisplayError;
  End;


Function BbsDisplayObj.ScreenFileExpand(FileName: String): String;
  Begin
  If (User.GetUserAnsi) And CallerUtf8 And
  (FileExist(Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.utf')) Then
    ScreenFileExpand := Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.utf'
  Else If (User.GetUserAnsi) And CallerUtf8 And
  (FileExist(Config^.GetTxtPath(1) + FileName + '.utf')) Then
    ScreenFileExpand := Config^.GetTxtPath(1) + FileName + '.utf'
  Else If ((User.GetUserAvatar) And
  (FileExist(Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.avt'))) Then
    ScreenFileExpand := Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.avt'
  Else If ((User.GetUserAvatar) And
  (FileExist(Config^.GetTxtPath(1) + FileName + '.avt'))) Then
    ScreenFileExpand := Config^.GetTxtPath(1) + FileName + '.avt'
  Else If ((User.GetUserAnsi) And
  (FileExist(Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.ans'))) Then
    ScreenFileExpand := Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.ans'
  Else If ((User.GetUserAnsi) And
  (FileExist(Config^.GetTxtPath(1) + FileName + '.ans'))) Then
    ScreenFileExpand := Config^.GetTxtPath(1) + FileName + '.ans'
  Else If ((User.GetUserAnsi) And
  (FileExist(Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.utf'))) Then
    ScreenFileExpand := Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.utf'      {no .avt or .ans: the UTF-8 screen, in CP437 (MKFold)}
  Else If ((User.GetUserAnsi) And
  (FileExist(Config^.GetTxtPath(1) + FileName + '.utf'))) Then
    ScreenFileExpand := Config^.GetTxtPath(1) + FileName + '.utf'
  Else If
  (FileExist(Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.asc')) Then
    ScreenFileExpand := Config^.GetTxtPath(User.GetUserLanguage) + FileName + '.asc'
  Else If
  (FileExist(Config^.GetTxtPath(1) + FileName + '.asc')) Then
    ScreenFileExpand := Config^.GetTxtPath(1) + FileName + '.asc'
  Else
    ScreenFileExpand := FileName;
  End;


Function BbsDisplayObj.DisplayBbsFile(FileName: String; HotStr: String): Char;
  Begin
  User.SetMore(True);
  User.ResetLines(1);
  User.SetStopMore(False);
  DInfo^.State := 0;
  DInfo^.NoAbort := False;
  DInfo^.HotStop := False;
  DInfo^.HotStr := Upper(HotStr);
  DInfo^.KeyChar := #0;
  DInfo^.TChar := #0;
  DInfo^.DisplayError := 0;
  DInfo^.FileName := ScreenFileExpand(FileName);
  DInfo^.Utf8 := IsUtf8Screen(DInfo^.FileName);
  User.ResetUtf8;
  If Not FileExist(DInfo^.FileName) Then
    DInfo^.DisplayError := 3000;
  If DInfo^.DisplayError = 0 Then
    Begin
    mfAssign(DInfo^.DFile, DInfo^.FileName);
    FileMode := fmReadOnly + fmDenyNone;
    If Not shReset(DInfo^.DFile, 1) Then
      DInfo^.DisplayError := 3010;
    End;
  If DInfo^.DisplayError = 0 Then
    Begin
    If Not shRead(DInfo^.DFile, DInfo^.TmpStr[1], 255,
      DInfo^.CharsRead) Then;
    DInfo^.TmpStr[0] := Chr(DInfo^.CharsRead);
    DInfo^.Streaming := True;
    While (Length(DInfo^.TmpStr) > 0) and (Not DInfo^.HotStop) and (User.Ok) Do
      Begin
      DisplayStr(DInfo^.TmpStr);
      If Not shRead(DInfo^.DFile, DInfo^.TmpStr[1], 255,
        DInfo^.CharsRead) Then;
      DInfo^.TmpStr[0] := Chr(DInfo^.CharsRead);
      End;
    End;
  Close(DInfo^.DFile);
  If IoResult <> 0 Then;
  DInfo^.Streaming := False;
  User.EndScreen;
  If (DInfo^.State >= 5) And User.Ok And (Not DInfo^.HotStop) Then
    Begin                        {the file ended inside a pipe code: it was not one}
    User.DisplayChr('|');
    If DInfo^.State = 6 Then
      User.DisplayChr(DInfo^.PipeD);
    End;
  If DInfo^.State >= 5 Then
    DInfo^.State := 0;
  DInfo^.Utf8 := False;
  DisplayBbsFile := DInfo^.KeyChar;
  End;


End.
