{ What both menu editors do with a menu file: save (asks for the name), save changes?, load, the file of the command line (included by MKMenu.pas and MKMenuTui.pas; needs MKString, MKFile, MKMenuCf, CfgBox, Dos) }

Function  SaveMenuFile: Boolean;
  {Asks for the name, saves.  False when it was not saved.}
  Var
    TmpStr: ShortString;
    Dest: ShortString;

  Begin
  SaveMenuFile := False;
  TmpStr := CurrFile;
  If IsWild(TmpStr) Then
    TmpStr := MenuDir(TmpStr);
  If Not AskFileName('FileName: ', TmpStr) Then
    Exit;
  TmpStr := StripBoth(TmpStr, ' ');
  If TmpStr = '' Then
    Exit;
  If Not HasExt(TmpStr) Then
    TmpStr := TmpStr + '.mnu';
  If Pos('/', TmpStr) = 0 Then
    TmpStr := MenuDir(CurrFile) + TmpStr;  {no directory: next to the file being edited}
  Dest := TmpStr;
  If FileExist(Dest) And (Dest <> CurrFile) Then
    If DoYesNo('[ Overwrite File ]', True) <> 1 Then
      Exit;
  If MenuSave(Dest) Then
    Begin
    CurrFile := Dest;
    SaveMenuFile := True;
    End
  Else
    MsgBox('Error saving ' + Dest);
  End;


Function SaveChanges: Boolean;
  Begin
  SaveChanges := True;
  If Modified Then
    Case DoYesNo('[ Save Changes ]', True) Of
      1: If Not SaveMenuFile Then
           SaveChanges := False;
      0: SaveChanges := False;
      End;
  End;


Procedure LoadFile;
  Var
    TmpName: ShortString;

  Begin
  If Not SaveChanges Then
    Exit;
  TmpName := MenuDir(CurrFile) + '*.mnu';
  If AskFileName('FileName: ', TmpName) Then
    Begin
    TmpName := StripBoth(TmpName, ' ');
    If (Pos('/', TmpName) = 0) And (Not IsWild(TmpName)) Then
      TmpName := MenuDir(CurrFile) + TmpName;
    If IsWild(TmpName) Then
      Begin
      If Not PickMenuFile(TmpName, TmpName) Then
        TmpName := '';
      End;
    If TmpName <> '' Then
      Begin
      If FileExist(TmpName) Then
        Begin
        CurrFile := TmpName;
        If Not MenuLoad(CurrFile) Then
          MsgBox('Error reading ' + CurrFile);
        End
      Else
        MsgBox('File not found: ' + TmpName);
      End;
    End;
  End;


Procedure StartFile;
  {The file named on the command line, or a list of the menus to choose from}
  Var
    TmpStr: ShortString;

  Begin
  If ParamCount > 0 Then
    Begin
    CurrFile := ParamStr(1);
    If Not HasExt(CurrFile) Then
      CurrFile := CurrFile + '.mnu';
    If FileExist(CurrFile) Then
      CurrFile := FExpand(CurrFile)
    Else If Pos('/', CurrFile) = 0 Then
      CurrFile := MenuPath + CurrFile;
    End
  Else
    Begin
    TmpStr := MenuPath + '*.mnu';
    If Not PickMenuFile(TmpStr, CurrFile) Then
      CurrFile := MenuPath + 'new.mnu';      {nothing chosen: a new menu}
    End;
  If FileExist(CurrFile) Then
    Begin
    If Not MenuLoad(CurrFile) Then
      MsgBox('Error reading ' + CurrFile);
    End
  Else
    Begin
    FillChar(MA, SizeOf(MA), 0);
    Modified := False;
    End;
  End;


