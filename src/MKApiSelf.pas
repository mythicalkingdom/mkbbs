{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiSelf;   {Menu command 176: a caller makes, renews and takes away his own API token (API.md "A token of your own")}

{$MODE OBJFPC}
{$H+}

{
     The menu item's data (all optional, in any order, separated by blanks):

         max=1        how many tokens a caller may have (1 to 5)
         days=365     a token ends after this many days (0: no end)
         from=10.0.0.0/8,192.168.1.5     the addresses a token may be used from (none: anywhere)

     The token is of the profile user (what API.md says it can do: his own messages, files and mail, with the limits of the profile), for the caller's own name, made after he has typed his
     password again.  It is shown once; only its SHA-256 is kept.  A caller works only with the tokens that this command made (their note is "self-service"); those that the sysop made with mkapitoken
     are not his to change.  The sysop controls who has the command with the security of the menu item.
}

Interface

Procedure DoApiToken(Data: ShortString);

Implementation

Uses SysUtils, Classes, BaseUnix, Unix, MKGlobT, MKDoor, MKCfgAbs, MKString, MKLogEnt, MKApiTok;

Const
  Marker = 'self-service';


Function P(N: Word; Const Default: String): String;
  Var
    S: String;

  Begin
  S := Prompts.GetString(N);
  If S = '' Then
    S := Default;
  P := S;
  End;


Procedure Say(Const S: String);
  Begin
  User.DisplayStrLn(S);
  End;


Function Stamp: String;
  Var
    Off: Integer;

  Begin
  Off := -GetLocalTimeOffset;
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now) + Format('%s%.2d:%.2d', [Copy('-+', 1 + Ord(Off >= 0), 1), Abs(Off) Div 60, Abs(Off) Mod 60]);
  End;


Function Slug(Const Name: String): String;
  Var
    i: Integer;

  Begin
  Result := '';
  For i := 1 To Length(Name) Do
    If LowerCase(Name[i]) In ['a'..'z', '0'..'9'] Then
      Result := Result + LowerCase(Name[i]);
  If Result = '' Then
    Result := 'user';
  Result := Copy(Result, 1, 20);
  End;


Function Mine(Const Tk: TApiToken; Const Name: String): Boolean;
  Begin
  Result := (Tk.Profile = 'user') And (Tk.Note = Marker) And SameText(Tk.User, Name);
  End;


Function Confirm: Boolean;
  {the caller types his password again: a token is made, renewed and taken away only by him}
  Var
    Typed: String;

  Begin
  User.DisplayNewLine;
  User.DisplayAttr(Config^.GetSystemColor(1));
  User.DisplayStr(P(21, 'Password:') + ' ');
  Typed := User.InputPwd(User.UserPwdMaxLen);
  User.DisplayNewLine;
  Result := User.CheckUserPwd(Typed);
  If Not Result Then
    Begin
    Say(P(39, 'Incorrect password.'));
    LogEntry.WriteEntry('API token: wrong password for ' + User.GetUserName);
    End;
  End;


Procedure DoApiToken(Data: ShortString);
  Var
    FN, UseFn, Err, W, Key, Val, Tok, Id, A, Ans: String;
    Tokens: TApiTokens;
    Mine_: Array Of Integer;
    Max, Days, i, k, n, Pick: Integer;
    From_: String;
    Words: TStringList;
    Tk: TApiToken;
    S0: TStringList;
    Lock: LongInt;
    Done: Boolean;
    Wh, Ad: String;
    D: TDateTime;

  Function Ask(Const Prompt: String): String;
    Begin
    User.DisplayAttr(Config^.GetSystemColor(1));
    User.DisplayStr(Prompt + ' ');
    Result := Trim(User.InputStr('', 4));
    User.DisplayNewLine;
    End;

  Function Load: Boolean;
    Var
      j: Integer;

    Begin
    SetLength(Tokens, 0);
    Result := LoadTokens(FN, Tokens, Err);
    SetLength(Mine_, 0);
    If Result Then
      For j := 0 To High(Tokens) Do
        If Mine(Tokens[j], User.GetUserName) Then
          Begin
          SetLength(Mine_, Length(Mine_) + 1);
          Mine_[High(Mine_)] := j;
          End;
    End;

  Function Choose(Const What: String): Integer;
    {the number of the token (in Mine_) the caller means, -1 for none}
    Var
      S: String;

    Begin
    Result := -1;
    If Length(Mine_) = 0 Then
      Begin
      Say(P(588, 'You have no token.'));
      Exit;
      End;
    If Length(Mine_) = 1 Then
      Exit(0);
    S := Ask(What + ' (1-' + IntToStr(Length(Mine_)) + '):');
    Pick := StrToIntDef(S, 0);
    If (Pick >= 1) And (Pick <= Length(Mine_)) Then
      Result := Pick - 1;
    End;

  Begin
  Max := 1;
  Days := 0;
  From_ := '';
  Words := TStringList.Create;
  Words.Delimiter := ' ';
  Words.StrictDelimiter := True;
  Words.DelimitedText := Trim(Data);
  For i := 0 To Words.Count - 1 Do
    Begin
    W := Words[i];
    Key := LowerCase(Copy(W, 1, Pos('=', W + '=') - 1));
    Val := Copy(W, Pos('=', W + '=') + 1, 200);
    If Key = 'max' Then Max := StrToIntDef(Val, 1)
    Else If Key = 'days' Then Days := StrToIntDef(Val, 0)
    Else If Key = 'from' Then From_ := Val;
    End;
  Words.Free;
  If Max < 1 Then Max := 1;
  If Max > 5 Then Max := 5;
  If Days < 0 Then Days := 0;
  FN := TokenFileName(Config^.GetBbsPath);
  UseFn := ChangeFileExt(FN, '.use');
  User.SetMore(False);
  Done := False;
  While Not Done And User.Ok Do
    Begin
    Lock := TokensLock(FN);
    If Not Load Then
      Begin
      TokensUnlock(Lock);
      Say(P(587, 'The API is not set up on this system.'));
      LogEntry.WriteEntry('API token: ' + Err);
      Break;
      End;
    TokensUnlock(Lock);
    User.DisplayNewLine;
    User.DisplayAttr(Config^.GetSystemColor(1));
    Say(P(589, 'Your API access'));
    User.DisplayNewLine;
    If Length(Mine_) = 0 Then
      Say(P(588, 'You have no token.'))
    Else
      For n := 0 To High(Mine_) Do
        Begin
        Tk := Tokens[Mine_[n]];
        Wh := '';
        Ad := '';
        If LastUse(UseFn, Tk.Id, Wh, Ad) Then
          A := P(590, 'last used') + ' ' + Wh
        Else
          A := P(591, 'never used');
        If Tk.Expires <> '' Then
          Say(IntToStr(n + 1) + '. ' + Tk.Id + '  ' + P(592, 'ends') + ' ' + Tk.Expires + '  ' + A)
        Else
          Say(IntToStr(n + 1) + '. ' + Tk.Id + '  ' + A);
        End;
    User.DisplayNewLine;
    Ans := UpperCase(Ask(P(593, '(C)reate, (R)enew, (D)elete, (Q)uit:')));
    If (Ans = '') Or (Ans[1] = 'Q') Then
      Done := True
    Else If Ans[1] = 'C' Then
      Begin
      If Length(Mine_) >= Max Then
        Say(P(594, 'You have as many tokens as you may have: delete one first.'))
      Else If Confirm Then
        Begin
        Tk.Scopes := TStringList.Create;
        Tk.From_ := TStringList.Create;
        Tk.Limits := TStringList.Create;
        S0 := TStringList.Create;
        S0.Delimiter := ',';
        S0.StrictDelimiter := True;
        S0.DelimitedText := ProfileDefaults('user');
        Tk.Scopes.AddStrings(S0);
        S0.DelimitedText := From_;
        For i := 0 To S0.Count - 1 Do
          If Trim(S0[i]) <> '' Then
            Tk.From_.Add(Trim(S0[i]));
        S0.Free;
        Lock := TokensLock(FN);
        If Load Then
          Begin
          k := 1;
          Id := 'u-' + Slug(User.GetUserName);
          While True Do
            Begin
            n := -1;
            For i := 0 To High(Tokens) Do
              If Tokens[i].Id = Id Then
                n := i;
            If n < 0 Then
              Break;
            Inc(k);
            Id := 'u-' + Slug(User.GetUserName) + '-' + IntToStr(k);
            End;
          Tok := NewTokenText;
          Tk.Id := Id;
          Tk.Hash := HashToken(Tok);
          Tk.Created := Stamp;
          If Days > 0 Then
            Tk.Expires := FormatDateTime('yyyy-mm-dd', Now + Days)
          Else
            Tk.Expires := '';
          Tk.Note := Marker;
          Tk.User := User.GetUserName;
          Tk.Profile := 'user';
          Tk.Dupes := '';
          SetLength(Tokens, Length(Tokens) + 1);
          Tokens[High(Tokens)] := Tk;
          If SaveTokens(FN, Tokens, Err) Then
            Begin
            TokensUnlock(Lock);
            User.DisplayNewLine;
            Say(P(595, 'Your token (it is shown only now: write it down):'));
            User.DisplayNewLine;
            User.DisplayAttr(Config^.GetSystemColor(3));
            Say('  ' + Tok);
            User.DisplayAttr(Config^.GetSystemColor(1));
            User.DisplayNewLine;
            Say(P(596, 'Send it as   Authorization: Bearer <token>'));
            LogEntry.WriteEntry('API token ' + Id + ' made for ' + User.GetUserName);
            User.PressEnter;
            End
          Else
            Begin
            TokensUnlock(Lock);
            Say(P(597, 'The token could not be saved.'));
            LogEntry.WriteEntry('API token: ' + Err);
            End;
          End
        Else
          TokensUnlock(Lock);
        End;
      End
    Else If (Ans[1] = 'R') Or (Ans[1] = 'D') Then
      Begin
      k := Choose(P(598, 'Which token'));
      If k >= 0 Then
        If Confirm Then
          Begin
          Lock := TokensLock(FN);
          If Load And (k <= High(Mine_)) Then
            Begin
            n := Mine_[k];
            Id := Tokens[n].Id;
            If Ans[1] = 'D' Then
              Begin
              For i := n To High(Tokens) - 1 Do
                Tokens[i] := Tokens[i + 1];
              SetLength(Tokens, Length(Tokens) - 1);
              If SaveTokens(FN, Tokens, Err) Then
                Begin
                Say(P(599, 'The token is deleted.'));
                LogEntry.WriteEntry('API token ' + Id + ' deleted by ' + User.GetUserName);
                End
              Else
                Say(P(597, 'The token could not be saved.'));
              TokensUnlock(Lock);
              End
            Else
              Begin
              Tok := NewTokenText;
              Tokens[n].Hash := HashToken(Tok);
              Tokens[n].Created := Stamp;
              If SaveTokens(FN, Tokens, Err) Then
                Begin
                TokensUnlock(Lock);
                User.DisplayNewLine;
                Say(P(600, 'Your new token (the old one no longer works; shown only now):'));
                User.DisplayNewLine;
                User.DisplayAttr(Config^.GetSystemColor(3));
                Say('  ' + Tok);
                User.DisplayAttr(Config^.GetSystemColor(1));
                User.DisplayNewLine;
                LogEntry.WriteEntry('API token ' + Id + ' renewed by ' + User.GetUserName);
                User.PressEnter;
                End
              Else
                Begin
                TokensUnlock(Lock);
                Say(P(597, 'The token could not be saved.'));
                End;
              End;
            End
          Else
            TokensUnlock(Lock);
          End;
      End;
    End;
  End;


End.
