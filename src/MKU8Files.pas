{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Files;   {mkdraw8: a file chooser: folders and .utf files in a menu (MKDRAW8-PLAN.md, phase 4)}

{$MODE OBJFPC}
{$H+}

Interface

Uses MKU8Ui;

Function ChooseFile(Ui: TU8Ui; Const Title, StartDir, Exts: String; Var Path: String): Boolean;
{ A menu of the folder: "[ type a name ]", "..", the folders, the files with one of the extensions Exts (lower case, with the dot, separated by commas; '' is all files).  Enter on a folder goes in; on a file it is the answer; "[ type a name ]" asks for a path (for a save the name of a new file). }

Implementation

Uses SysUtils, Classes, MKFile;

Function ChooseFile(Ui: TU8Ui; Const Title, StartDir, Exts: String; Var Path: String): Boolean;
  Var
    Dir, T: String;
    Dirs, Files: TStringList;
    Items: Array Of String;
    SR: TSearchRec;
    I, N, Sel: Integer;
  Begin
  ChooseFile := False;
  Dir := mfExpand(StartDir);
  If Not mfDirExists(Dir) Then
    Dir := mfExpand('.');
  Dir := ExcludeTrailingPathDelimiter(Dir);
  Sel := 0;
  Dirs := TStringList.Create;
  Files := TStringList.Create;
  Try
    While True Do
      Begin
      Dirs.Clear;
      Files.Clear;
      If mfFindFirst(Dir + PathDelim + '*', faAnyFile, SR) = 0 Then
        Begin
        Repeat
          If (SR.Name <> '.') And (SR.Name <> '..') And (SR.Name[1] <> '.') Then
            Begin
            If SR.Attr And faDirectory <> 0 Then
              Dirs.Add(SR.Name)
            Else If (Exts = '') Or (Pos(',' + LowerCase(ExtractFileExt(SR.Name)) + ',', ',' + Exts + ',') > 0) Then
              Files.Add(SR.Name);
            End;
        Until mfFindNext(SR) <> 0;
        mfFindClose(SR);
        End;
      Dirs.Sort;
      Files.Sort;
      SetLength(Items, 2 + Dirs.Count + Files.Count);
      Items[0] := '[ type a name ]';
      Items[1] := '..';
      For I := 0 To Dirs.Count - 1 Do
        Items[2 + I] := Dirs[I] + PathDelim;
      For I := 0 To Files.Count - 1 Do
        Items[2 + Dirs.Count + I] := Files[I];
      T := Title + ': ' + Dir;
      If Length(T) > 50 Then
        T := Title + ': ...' + Copy(Dir, Length(Dir) - 40, 41);
      N := Ui.Menu(T, Items, Sel);
      If N < 0 Then
        Exit;
      Sel := 0;
      If N = 0 Then
        Begin
        T := Dir + PathDelim;
        If Ui.Input(Title, T, 250) And (T <> '') Then
          Begin
          Path := T;
          ChooseFile := True;
          End;
        Exit;
        End
      Else If N = 1 Then
        Begin
        T := ExtractFileDir(Dir);
        If (T <> '') And (T <> Dir) Then Dir := ExcludeTrailingPathDelimiter(T);
        End
      Else If N < 2 + Dirs.Count Then
        Dir := Dir + PathDelim + Dirs[N - 2]
      Else
        Begin
        Path := Dir + PathDelim + Files[N - 2 - Dirs.Count];
        ChooseFile := True;
        Exit;
        End;
      End;
  Finally
    Dirs.Free;
    Files.Free;
  End;
  End;


End.
