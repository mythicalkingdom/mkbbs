{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKApiScope;   {Scopes with a parameter: events:run=3+5, messages:post=1+4+7-9, mailer:poll=2:250/1, users:edit=level+flags}

{$mode objfpc}{$H+}

{
     A scope can say what it is for.  After the scope comes = and a list of values joined with +; a value is a number (an area, an event, a node), a range of numbers (7-9), or a word (a field name, a link
     address: 2:250/1).  The scope then works for those values only; without a parameter it works for all of them.  Any case; no blanks.
}

Interface

Function ScopeBase(Const S: String): String;           {events:run=3+5  ->  events:run}
Function ScopeParam(Const S: String): String;          {events:run=3+5  ->  3+5   ('' without one)}
Function ParamValid(Const P: String): Boolean;         {a list of values that is well made}
Function ParamMatch(Const P, Value: String): Boolean;  {the value is in the list: the same word (any case), the same number, or a number inside a range}

Implementation

Uses SysUtils;


Function ScopeBase(Const S: String): String;
  Var
    p: Integer;

  Begin
  p := Pos('=', S);
  If p = 0 Then
    Result := S
  Else
    Result := Copy(S, 1, p - 1);
  End;


Function ScopeParam(Const S: String): String;
  Var
    p: Integer;

  Begin
  p := Pos('=', S);
  If p = 0 Then
    Result := ''
  Else
    Result := Copy(S, p + 1, 400);
  End;


Function ParamValid(Const P: String): Boolean;
  Var
    i: Integer;
    Tok: String;

  Begin
  Result := P <> '';
  Tok := '';
  For i := 1 To Length(P) + 1 Do
    If (i > Length(P)) Or (P[i] = '+') Then
      Begin
      If Tok = '' Then
        Result := False;
      Tok := '';
      End
    Else
      Begin
      If (P[i] <= ' ') Or (P[i] = ',') Or (P[i] = '=') Or (P[i] > '~') Then
        Result := False;
      Tok := Tok + P[i];
      End;
  End;


Function ParamMatch(Const P, Value: String): Boolean;
  Var
    i, k: Integer;
    Tok: String;
    A, B, V: Int64;

  Function OneMatches(Const T: String): Boolean;
    Begin
    Result := SameText(T, Value);
    If Result Then
      Exit;
    V := StrToInt64Def(Value, -1);
    If V < 0 Then
      Exit;
    k := Pos('-', T);
    If k > 1 Then
      Begin
      A := StrToInt64Def(Copy(T, 1, k - 1), -1);
      B := StrToInt64Def(Copy(T, k + 1, 20), -1);
      If (A >= 0) And (B >= A) And (V >= A) And (V <= B) Then
        Result := True;
      End;
    End;

  Begin
  Result := False;
  Tok := '';
  For i := 1 To Length(P) + 1 Do
    If (i > Length(P)) Or (P[i] = '+') Then
      Begin
      If (Tok <> '') And OneMatches(Tok) Then
        Exit(True);
      Tok := '';
      End
    Else
      Tok := Tok + P[i];
  End;


End.
