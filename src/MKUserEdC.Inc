{ The lines of the user record on the screen: shared by the Free Vision and the mktui program (included by MKUserEd.pas and MKUserTui.pas; needs MKString, MKUserFm) }

Const
  MaxLines = 24;

Var
  Lines: Array[1..MaxLines] Of String[78];
  NLines: Word;


Function Pad2(S: String; N: Word): String;
  Begin
  Pad2 := PadRight(S, ' ', N);
  End;


Function StarStr(S: String): String;
  Begin
  If Length(S) = 0 Then
    StarStr := ''
  Else
    Begin
    FillChar(S[1], Length(S), '*');
    StarStr := S;
    End;
  End;


Function HashedOrStars(S: String): String;
  Begin
  If S = '*' Then
    HashedOrStars := '(hashed)'
  Else
    HashedOrStars := StarStr(S);
  End;


{------------------------------------------------ the record on the screen}


Procedure BuildLines;
  Var
    L: String;

  Procedure Add(T: String);
    Begin
    If NLines < MaxLines Then
      Begin
      Inc(NLines);
      Lines[NLines] := T;
      End;
    End;

  Begin
  NLines := 0;
  Add(' Name:      ' + Pad2(UR.Name, 36) + ' Password:  ' + HashedOrStars(UR.Password));
  Add(' Handle:    ' + Pad2(UR.Handle, 36) + ' Home Phone: ' + UR.HomePhone);
  Add(' Location:  ' + Pad2(UR.Location, 36) + ' Data Phone: ' + UR.DataPhone);
  Add('');
  Add(' Security: ' + Pad2(Long2Str(UR.Security.Level), 7) + 'Credit: ' + Pad2(Long2Str(UR.NM), 7) +
    'Pending: ' + Pad2(Long2Str(UR.Pending), 7) + 'Screen Length: ' + Long2Str(UR.ScrnLen));
  Add(' Msgs Entered: ' + Pad2(Long2Str(UR.Entered), 8) + 'Times Called: ' + Pad2(Long2Str(UR.Times), 8) +
    'Elapsed Time: ' + Long2Str(UR.Elapsed));
  Add(' UL #: ' + Pad2(Long2Str(UR.ULFiles), 7) + 'UL Kb: ' + Pad2(Long2Str(UR.ULK), 7) +
    'DL #: ' + Pad2(Long2Str(UR.DLFiles), 7) + 'DL Kb: ' + Pad2(Long2Str(UR.DLK), 7) +
    'Today Kb: ' + Long2Str(UR.TodayK));
  L := ' Deleted: ' + Pad2(YN(UR.Deleted), 4) + 'Screen Clear: ' + Pad2(YN(UR.ScrnClr), 4) +
    'More: ' + Pad2(YN(UR.More), 4) + 'Ansi: ' + Pad2(YN(UR.Ansi), 4) +
    'Avatar: ' + Pad2(YN(UR.Avatar), 4) + 'No Kill: ' + YN(UR.NoKill);
  Add(L);
  Add(' Ignore Hrs: ' + Pad2(YN(UR.IgnoreHrs), 5) + 'Full Screen Editor: ' + Pad2(YN(UR.FullScr), 4) + 'QWK Node: ' + YN(UR.QwkNode));
  Add('');
  Add(' Birthdate: ' + Pad2(UR.Birthdate, 10) + 'First Called: ' + Pad2(UR.FirstCall, 10) +
    'Expiration: ' + UR.Expire);
  Add(' Last Called: ' + UR.LastCall + ' ' + Pad2(UR.LastTime, 8) + 'New Files Date: ' + UR.NewDate);
  Add(' Page Tune: ' + Long2Str(UR.PageTune));
  Add(' Address: ' + Pad2(UR.Address, 42) + ' Zip Code: ' + UR.ZipCode);
  Add(' Comment: ' + UR.Comment);
  Add(' Protocol: ' + Pad2(UR.Protocol, 4) + 'Packer: ' + Pad2(UR.Packer, 4) +
    'Max Msgs: ' + Pad2(Long2Str(UR.MaxMsg), 7) + 'Max Per Area: ' + Pad2(Long2Str(UR.MaxArea), 7) +
    'Networks: ' + UR.NetStr);
  Add(' Off New Files: ' + Pad2(YN(UR.OffNew), 5) + 'Scrns: ' + Pad2(YN(UR.OffScrn), 5) +
    'Bulls: ' + Pad2(YN(UR.OffBull), 5) + 'Verify: ' + Pad2(YN(UR.OffVerify), 5) +
    'Flag: ' + YN(UR.OffFlag));
  Add(' Off Own Msg: ' + Pad2(YN(UR.OffOwn), 5) + 'All Your: ' + Pad2(YN(UR.OffAll), 5) +
    'Zero Pkt: ' + Pad2(YN(UR.OffZero), 5) + 'GateWay: ' + Pad2(YN(UR.OffGate), 5) +
    'Areas: ' + UR.OffCount);
  Add(' Time Bank Minutes: ' + Long2Str(UR.BankMin));
  If UR.PwdText <> '' Then
    Add(' Password: ' + UR.PwdText + Copy('   [LOCKED]', 1, 11 * Ord(UR.Locked)));
  End;
