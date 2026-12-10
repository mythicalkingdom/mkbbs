{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8Ui;   {mkdraw8: the small widgets: a line to type, a question, a menu, a colour picker, a page of text}

{$MODE OBJFPC}
{$H+}

{
     Every widget is a loop of its own: the base layer (the canvas and the status lines of the editor) is drawn by the Base procedure, the widget over it, the frame is written,
     a key is read.  A terminal that changes size is followed (the screen is made again, and what is open is drawn again).  The chrome uses the 16 palette colours (black on light
     grey) so it looks the same on every terminal.
}

Interface

Uses MKU8Cell, MKU8Key, MKU8Scr;

Type
  TBaseProc = Procedure Of Object;

  TU8Ui = Class
    S: TU8Screen;
    Base: TBaseProc;
    Gone: Boolean;                                                {the keyboard has ended (the terminal is gone)}
    Constructor Create(AScreen: TU8Screen; ABase: TBaseProc);
    Function  GetKey(Var K: TU8Key): Boolean;                     {waits; a resize is followed and given on as kkResize}
    Function  GetKeyTimed(Var K: TU8Key; Ms: Integer): Integer;   {0 a key, 1 nothing came in Ms milliseconds, 2 the keyboard has ended}
    Procedure Draw;                                               {the base layer into the frame}
    Procedure Box(X, Y, W, H: Integer; Const Title: String);      {a framed, filled window in the frame}
    Function  Input(Const Title: String; Var Text: String; MaxChars: Integer): Boolean;
    Function  Ask(Const Question, Keys: String): Char;            {one of Keys (capitals), Esc is #27}
    Function  Menu(Const Title: String; Const Items: Array Of String; Sel: Integer): Integer;   {the index of the item; -1 for Esc}
    Function  MenuTwo(Const Title: String; Const Cats: Array Of String; Const Items: Array Of String; Var Cat, Sel: Integer): Integer;
    Function  PickColour(Const Title: String; Var C: TU8Colour): Boolean;
    Procedure ShowText(Const Title: String; Const Lines: Array Of String);
    End;


Implementation

Uses SysUtils, MKExtColor;

Const
  Pw = 38;                                 {the colour picker}
  Ph = 22;


Constructor TU8Ui.Create(AScreen: TU8Screen; ABase: TBaseProc);
  Begin
  Inherited Create;
  S := AScreen;
  Base := ABase;
  Gone := False;
  End;


Function TU8Ui.GetKey(Var K: TU8Key): Boolean;
  Var
    C, R: Integer;
  Begin
  GetKey := False;
  If Gone Then
    Exit;
  If Not ReadKey(K, -1) Then
    Begin
    Gone := True;
    Exit;
    End;
  If K.Kind = kkResize Then
    If TerminalSize(C, R) Then
      S.Resize(C, R);
  GetKey := True;
  End;


Function TU8Ui.GetKeyTimed(Var K: TU8Key; Ms: Integer): Integer;
  Var
    C, R: Integer;
  Begin
  GetKeyTimed := 2;
  If Gone Then
    Exit;
  If Not ReadKey(K, Ms) Then
    Begin
    If KeyGone Then
      Gone := True
    Else
      GetKeyTimed := 1;
    Exit;
    End;
  If K.Kind = kkResize Then
    If TerminalSize(C, R) Then
      S.Resize(C, R);
  GetKeyTimed := 0;
  End;


Procedure TU8Ui.Draw;
  Begin
  If Assigned(Base) Then
    Base;
  End;


Procedure TU8Ui.Box(X, Y, W, H: Integer; Const Title: String);
  Var
    I: Integer;
    Fg, Bg: TU8Colour;
  Begin
  Fg := U8Index(0);
  Bg := U8Index(7);
  For I := 0 To H - 1 Do
    S.PutText(X, Y + I, StringOfChar(' ', W), Fg, Bg, 0);
  For I := 1 To W - 2 Do
    Begin
    S.Next.Put(X + I, Y, $2500, Fg, Bg, 0);
    S.Next.Put(X + I, Y + H - 1, $2500, Fg, Bg, 0);
    End;
  S.Next.Put(X, Y, $250C, Fg, Bg, 0);
  S.Next.Put(X + W - 1, Y, $2510, Fg, Bg, 0);
  S.Next.Put(X, Y + H - 1, $2514, Fg, Bg, 0);
  S.Next.Put(X + W - 1, Y + H - 1, $2518, Fg, Bg, 0);
  For I := 1 To H - 2 Do
    Begin
    S.Next.Put(X, Y + I, $2502, Fg, Bg, 0);
    S.Next.Put(X + W - 1, Y + I, $2502, Fg, Bg, 0);
    End;
  If Title <> '' Then
    S.PutText(X + 2, Y, ' ' + Title + ' ', Fg, Bg, cfBold);
  End;


{ ------------------------------------------------------------------ a line to type }

Function TU8Ui.Input(Const Title: String; Var Text: String; MaxChars: Integer): Boolean;
  Var
    Chars: Array Of LongWord;
    N, Pos, I, J, Left, W, X, Y, FieldW: Integer;
    K: TU8Key;
    R, Shown: String;
    Fg, Bg: TU8Colour;


  Procedure Ins(U: LongWord);
    Var
      T: Integer;
    Begin
    If N >= MaxChars Then
      Exit;
    SetLength(Chars, N + 1);
    For T := N DownTo Pos + 1 Do
      Chars[T] := Chars[T - 1];
    Chars[Pos] := U;
    Inc(N);
    Inc(Pos);
    End;


  Procedure Del(At: Integer);
    Var
      T: Integer;
    Begin
    If (At < 0) Or (At >= N) Then
      Exit;
    For T := At To N - 2 Do
      Chars[T] := Chars[T + 1];
    Dec(N);
    SetLength(Chars, N);
    End;


  Begin
  Input := False;
  Fg := U8Index(0);
  Bg := U8Index(7);
  N := 0;
  SetLength(Chars, 0);
  I := 1;
  While I <= Length(Text) Do
    Begin
    SetLength(Chars, N + 1);
    Chars[N] := U8Decode(Text, I);
    Inc(N);
    End;
  Pos := N;
  Left := 0;
  While True Do
    Begin
    Draw;
    W := S.Cols - 6;
    If W > 64 Then W := 64;
    If W < 20 Then W := 20;
    FieldW := W - 4;
    X := (S.Cols - W) Div 2;
    Y := S.Rows Div 2 - 2;
    If Y < 1 Then Y := 1;
    Box(X, Y, W, 5, Title);
    If Pos < Left Then Left := Pos;
    If Pos > Left + FieldW - 1 Then Left := Pos - FieldW + 1;
    Shown := '';
    For J := Left To N - 1 Do
      Begin
      If J - Left >= FieldW Then
        Break;
      Shown := Shown + U8Encode(Chars[J]);
      End;
    S.PutText(X + 2, Y + 2, StringOfChar(' ', FieldW), U8Index(0), U8Index(15), 0);
    S.PutText(X + 2, Y + 2, Shown, U8Index(0), U8Index(15), 0);
    S.PutText(X + 2, Y + 3, 'Enter ok   Esc cancel', Fg, Bg, 0);
    S.SetCursor(X + 2 + Pos - Left, Y + 2, True);
    S.Flush;
    If Not GetKey(K) Then
      Break;
    If K.Kind = kkChar Then
      Begin
      If K.Mods And (kmCtrl Or kmAlt) = 0 Then
        Ins(K.Ch)
      Else If (K.Mods = kmCtrl) And (K.Ch = Ord('u')) Then
        Begin N := 0; Pos := 0; SetLength(Chars, 0); End;
      End
    Else If K.Kind = kkPaste Then
      Begin
      J := 1;
      While J <= Length(K.Text) Do
        Begin
        I := Integer(U8Decode(K.Text, J));
        If I >= 32 Then
          Ins(I);
        End;
      End
    Else If K.Kind = kkKey Then
      Case K.Code Of
        kEnter:
          Begin
          R := '';
          For J := 0 To N - 1 Do
            R := R + U8Encode(Chars[J]);
          Text := R;
          Input := True;
          Break;
          End;
        kEsc: Break;
        kLeft: If Pos > 0 Then Dec(Pos);
        kRight: If Pos < N Then Inc(Pos);
        kHome: Pos := 0;
        kEnd: Pos := N;
        kBack: If Pos > 0 Then Begin Del(Pos - 1); Dec(Pos); End;
        kDel: Del(Pos);
      End;
    End;
  S.SetCursor(0, 0, False);
  End;


{ ------------------------------------------------------------------ a question }

Function TU8Ui.Ask(Const Question, Keys: String): Char;
  Var
    K: TU8Key;
    W, X, Y: Integer;
    C: Char;
  Begin
  Ask := #27;
  While True Do
    Begin
    Draw;
    W := Length(Question) + 6;
    If W < 30 Then W := 30;
    X := (S.Cols - W) Div 2;
    Y := S.Rows Div 2 - 2;
    If Y < 1 Then Y := 1;
    Box(X, Y, W, 5, '');
    S.PutText(X + 3, Y + 2, Question, U8Index(0), U8Index(7), 0);
    S.SetCursor(0, 0, False);
    S.Flush;
    If Not GetKey(K) Then
      Exit;
    If (K.Kind = kkKey) And (K.Code = kEsc) Then
      Exit;
    If (K.Kind = kkChar) And (K.Ch < 128) And (K.Mods And (kmCtrl Or kmAlt) = 0) Then
      Begin
      C := UpCase(Chr(K.Ch));
      If Pos(C, Keys) > 0 Then
        Begin
        Ask := C;
        Exit;
        End;
      End;
    End;
  End;


{ ------------------------------------------------------------------ a menu }

Function TU8Ui.Menu(Const Title: String; Const Items: Array Of String; Sel: Integer): Integer;
  Var
    K: TU8Key;
    I, W, X, Y, H, Top, Vis: Integer;
    Fg, Bg: TU8Colour;
  Begin
  Menu := -1;
  W := Length(Title) + 6;
  For I := 0 To High(Items) Do
    If Length(Items[I]) + 6 > W Then
      W := Length(Items[I]) + 6;
  If W > S.Cols - 2 Then
    W := S.Cols - 2;
  Vis := High(Items) + 1;
  If Vis > S.Rows - 6 Then
    Vis := S.Rows - 6;
  H := Vis + 4;
  Top := 0;
  If Sel < 0 Then Sel := 0;
  If Sel > High(Items) Then Sel := High(Items);
  While True Do
    Begin
    Draw;
    X := (S.Cols - W) Div 2;
    Y := (S.Rows - H) Div 2;
    If Y < 0 Then Y := 0;
    Box(X, Y, W, H, Title);
    If Sel < Top Then Top := Sel;
    If Sel >= Top + Vis Then Top := Sel - Vis + 1;
    For I := 0 To Vis - 1 Do
      Begin
      If I = Sel - Top Then
        Begin Fg := U8Index(15); Bg := U8Index(0); End
      Else
        Begin Fg := U8Index(0); Bg := U8Index(7); End;
      S.PutText(X + 2, Y + 2 + I, StringOfChar(' ', W - 4), Fg, Bg, 0);
      S.PutText(X + 3, Y + 2 + I, Items[Top + I], Fg, Bg, 0);
      End;
    S.SetCursor(0, 0, False);
    S.Flush;
    If Not GetKey(K) Then
      Exit;
    If K.Kind = kkKey Then
      Case K.Code Of
        kEsc: Exit;
        kEnter: Begin Menu := Sel; Exit; End;
        kUp: If Sel > 0 Then Dec(Sel);
        kDown: If Sel < High(Items) Then Inc(Sel);
        kHome: Sel := 0;
        kEnd: Sel := High(Items);
        kPgUp: Begin Dec(Sel, Vis); If Sel < 0 Then Sel := 0; End;
        kPgDn: Begin Inc(Sel, Vis); If Sel > High(Items) Then Sel := High(Items); End;
      End
    Else If (K.Kind = kkMouse) And (K.Act = maDown) And (K.MX >= X) And (K.MX < X + W) And (K.MY >= Y + 2) And (K.MY < Y + 2 + Vis) Then
      Begin
      Menu := Top + K.MY - Y - 2;
      Exit;
      End;
    End;
  End;


{ ------------------------------------------------------------------ a menu of groups: the groups on the left, the items of the group on the right }

Function Field(Const S: String; N: Integer): String;      {the N'th (0 based) field of a string with | between the fields}
  Var
    I, K, P: Integer;
  Begin
  K := 0;
  P := 1;
  For I := 1 To Length(S) + 1 Do
    If (I > Length(S)) Or (S[I] = '|') Then
      Begin
      If K = N Then
        Begin
        Field := Copy(S, P, I - P);
        Exit;
        End;
      Inc(K);
      P := I + 1;
      End;
  Field := '';
  End;


Function TU8Ui.MenuTwo(Const Title: String; Const Cats: Array Of String; Const Items: Array Of String; Var Cat, Sel: Integer): Integer;
  Var
    K: TU8Key;
    I, J, N, CatW, ItemW, W, H, X, Y, Rows, Top, Focus, KeyW, LabW: Integer;
    Idx: Array Of Integer;                      {the items of the group shown}
    Fg, Bg: TU8Colour;
    L, KeyT: String;

  Procedure Collect;
    Var
      JJ: Integer;
    Begin
    SetLength(Idx, 0);
    For JJ := 0 To High(Items) Do
      If StrToIntDef(Field(Items[JJ], 0), -1) = Cat Then
        Begin
        SetLength(Idx, Length(Idx) + 1);
        Idx[High(Idx)] := JJ;
        End;
    If Sel >= Length(Idx) Then Sel := Length(Idx) - 1;
    If Sel < 0 Then Sel := 0;
    End;

  Begin
  MenuTwo := -1;
  CatW := Length(Title);
  For I := 0 To High(Cats) Do
    If Length(Cats[I]) > CatW Then CatW := Length(Cats[I]);
  LabW := 0;
  KeyW := 0;
  Rows := High(Cats) + 1;
  For I := 0 To High(Items) Do
    Begin
    If Length(Field(Items[I], 2)) > LabW Then LabW := Length(Field(Items[I], 2));
    If Length(Field(Items[I], 3)) > KeyW Then KeyW := Length(Field(Items[I], 3));
    N := 0;
    For J := 0 To High(Items) Do
      If Field(Items[J], 0) = Field(Items[I], 0) Then Inc(N);
    If N > Rows Then Rows := N;
    End;
  ItemW := LabW + KeyW + 3;
  W := CatW + ItemW + 9;
  If W > S.Cols - 2 Then W := S.Cols - 2;
  If Rows > S.Rows - 6 Then Rows := S.Rows - 6;
  H := Rows + 4;
  If Cat < 0 Then Cat := 0;
  If Cat > High(Cats) Then Cat := High(Cats);
  Focus := 0;
  Top := 0;
  Collect;
  While True Do
    Begin
    Draw;
    X := (S.Cols - W) Div 2;
    Y := (S.Rows - H) Div 2;
    If Y < 0 Then Y := 0;
    Box(X, Y, W, H, Title);
    If Focus = 1 Then
      Begin
      If Sel < Top Then Top := Sel;
      If Sel >= Top + Rows Then Top := Sel - Rows + 1;
      End
    Else
      Top := 0;
    For I := 0 To Rows - 1 Do
      Begin
      S.PutText(X + CatW + 5, Y + 2 + I, #$E2#$94#$82, U8Index(0), U8Index(7), 0);        {a vertical line}
      If I <= High(Cats) Then
        Begin
        If I = Cat Then
          If Focus = 0 Then Begin Fg := U8Index(15); Bg := U8Index(0); End
          Else Begin Fg := U8Index(15); Bg := U8Index(8); End
        Else
          Begin Fg := U8Index(0); Bg := U8Index(7); End;
        S.PutText(X + 2, Y + 2 + I, StringOfChar(' ', CatW + 2), Fg, Bg, 0);
        S.PutText(X + 3, Y + 2 + I, Cats[I], Fg, Bg, 0);
        End;
      If Top + I <= High(Idx) Then
        Begin
        If (Top + I = Sel) And (Focus = 1) Then
          Begin Fg := U8Index(15); Bg := U8Index(0); End
        Else
          Begin Fg := U8Index(0); Bg := U8Index(7); End;
        L := Field(Items[Idx[Top + I]], 2);
        KeyT := Field(Items[Idx[Top + I]], 3);
        S.PutText(X + CatW + 7, Y + 2 + I, StringOfChar(' ', ItemW), Fg, Bg, 0);
        S.PutText(X + CatW + 7, Y + 2 + I, L, Fg, Bg, 0);
        S.PutText(X + CatW + 7 + ItemW - Length(KeyT) - 1, Y + 2 + I, KeyT, Fg, Bg, 0);
        End;
      End;
    S.SetCursor(0, 0, False);
    S.Flush;
    If Not GetKey(K) Then
      Exit;
    If K.Kind = kkKey Then
      Case K.Code Of
        kEsc: If Focus = 1 Then Focus := 0 Else Exit;
        kLeft: If Focus = 1 Then Focus := 0;
        kTab: If Focus = 1 Then Focus := 0 Else If Length(Idx) > 0 Then Focus := 1;
        kRight: If (Focus = 0) And (Length(Idx) > 0) Then Focus := 1;
        kEnter:
          If Focus = 0 Then
            Begin
            If Length(Idx) > 0 Then Focus := 1;
            End
          Else
            Begin
            MenuTwo := StrToIntDef(Field(Items[Idx[Sel]], 1), -1);
            Exit;
            End;
        kUp:
          If Focus = 0 Then
            Begin If Cat > 0 Then Begin Dec(Cat); Sel := 0; Collect; End; End
          Else If Sel > 0 Then Dec(Sel);
        kDown:
          If Focus = 0 Then
            Begin If Cat < High(Cats) Then Begin Inc(Cat); Sel := 0; Collect; End; End
          Else If Sel < High(Idx) Then Inc(Sel);
        kHome: If Focus = 0 Then Begin Cat := 0; Sel := 0; Collect; End Else Sel := 0;
        kEnd: If Focus = 0 Then Begin Cat := High(Cats); Sel := 0; Collect; End Else Sel := High(Idx);
      End
    Else If (K.Kind = kkMouse) And (K.Act = maDown) And (K.MY >= Y + 2) And (K.MY < Y + 2 + Rows) Then
      Begin
      If (K.MX >= X + 2) And (K.MX < X + CatW + 5) And (K.MY - Y - 2 <= High(Cats)) Then
        Begin
        Cat := K.MY - Y - 2;
        Sel := 0;
        Collect;
        Focus := 0;
        End
      Else If (K.MX >= X + CatW + 7) And (K.MX < X + W - 2) And (Top + K.MY - Y - 2 <= High(Idx)) Then
        Begin
        Sel := Top + K.MY - Y - 2;
        MenuTwo := StrToIntDef(Field(Items[Idx[Sel]], 1), -1);
        Exit;
        End;
      End;
    End;
  End;


{ ------------------------------------------------------------------ a page of text }

Procedure TU8Ui.ShowText(Const Title: String; Const Lines: Array Of String);
  Var
    K: TU8Key;
    I, W, X, Y, H, Top, Vis: Integer;
  Begin
  W := Length(Title) + 6;
  For I := 0 To High(Lines) Do
    If Length(Lines[I]) + 6 > W Then
      W := Length(Lines[I]) + 6;
  If W > S.Cols - 2 Then
    W := S.Cols - 2;
  Vis := High(Lines) + 1;
  If Vis > S.Rows - 6 Then
    Vis := S.Rows - 6;
  H := Vis + 4;
  Top := 0;
  While True Do
    Begin
    Draw;
    X := (S.Cols - W) Div 2;
    Y := (S.Rows - H) Div 2;
    If Y < 0 Then Y := 0;
    Box(X, Y, W, H, Title);
    For I := 0 To Vis - 1 Do
      S.PutText(X + 3, Y + 2 + I, Lines[Top + I], U8Index(0), U8Index(7), 0);
    S.SetCursor(0, 0, False);
    S.Flush;
    If Not GetKey(K) Then
      Exit;
    If K.Kind = kkKey Then
      Case K.Code Of
        kUp: If Top > 0 Then Dec(Top);
        kDown: If Top + Vis <= High(Lines) Then Inc(Top);
        kPgUp: Begin Dec(Top, Vis); If Top < 0 Then Top := 0; End;
        kPgDn: Begin Inc(Top, Vis); If Top + Vis > High(Lines) + 1 Then Top := High(Lines) + 1 - Vis; End;
      Else
        Exit;
      End
    Else If K.Kind = kkChar Then
      Exit;
    End;
  End;


{ ------------------------------------------------------------------ the colour picker }

Function HexVal(C: Char): Integer;
  Begin
  If (C >= '0') And (C <= '9') Then HexVal := Ord(C) - 48
  Else If (C >= 'a') And (C <= 'f') Then HexVal := Ord(C) - 87
  Else If (C >= 'A') And (C <= 'F') Then HexVal := Ord(C) - 55
  Else HexVal := -1;
  End;


Function TU8Ui.PickColour(Const Title: String; Var C: TU8Colour): Boolean;
  Var
    K: TU8Key;
    Sel, Mode, X, Y, I, Row, Col, Cx, Cy: Integer;
    Rgb: LongWord;
    R, G, B: Byte;
    Hex: String;
    InHex: Boolean;
    Fg: TU8Colour;
    Info: String;


  Function Lum(N: Integer): Integer;
    Var
      R1, G1, B1: Byte;
    Begin
    Index256Rgb(N, R1, G1, B1);
    Lum := (R1 * 3 + G1 * 6 + B1) Div 10;
    End;


  Begin
  PickColour := False;
  Mode := 0;
  Sel := 0;
  Rgb := 0;
  InHex := False;
  Hex := '';
  Case U8Kind(C) Of
    ckIndex: Sel := C And $FF;
    ckDefault: Mode := 1;
    ckRgb:
      Begin
      Mode := 2;
      Rgb := C And $FFFFFF;
      Sel := RgbTo256((Rgb Shr 16) And $FF, (Rgb Shr 8) And $FF, Rgb And $FF);
      End;
  End;
  While True Do
    Begin
    Draw;
    X := (S.Cols - Pw) Div 2;
    Y := 0;
    If S.Rows >= Ph + 3 Then
      Y := 1;
    Box(X, Y, Pw, Ph, Title);
    For Row := 0 To 15 Do
      For Col := 0 To 15 Do
        Begin
        I := Row * 16 + Col;
        Cx := X + 3 + Col * 2;
        Cy := Y + 2 + Row;
        If (Mode = 0) And (I = Sel) Then
          Begin
          If Lum(I) > 128 Then Fg := U8Index(0) Else Fg := U8Index(15);
          S.PutText(Cx, Cy, '[]', Fg, U8Index(I), cfBold);
          End
        Else
          S.PutText(Cx, Cy, '  ', 0, U8Index(I), 0);
        End;
    Case Mode Of
      0: Begin Index256Rgb(Sel, R, G, B); Info := 'index ' + IntToStr(Sel) + '   #' + IntToHex(R, 2) + IntToHex(G, 2) + IntToHex(B, 2); End;
      1: Info := 'the default colour of the terminal';
      2: Info := '#' + IntToHex(Rgb, 6) + '  (24 bit)';
    End;
    If InHex Then
      Info := 'RGB: #' + Hex + '_';
    S.PutText(X + 3, Y + 19, StringOfChar(' ', Pw - 6), U8Index(0), U8Index(7), 0);
    S.PutText(X + 3, Y + 19, Info, U8Index(0), U8Index(7), 0);
    If InHex Then
      S.PutText(X + 3, Y + 20, '0-9 a-f  Enter ok  Esc back', U8Index(0), U8Index(7), 0)
    Else
      S.PutText(X + 3, Y + 20, 'arrows  Enter ok  D default  # RGB', U8Index(0), U8Index(7), 0);
    S.SetCursor(0, 0, False);
    S.Flush;
    If Not GetKey(K) Then
      Exit;
    If InHex Then
      Begin
      If (K.Kind = kkKey) And (K.Code = kEsc) Then
        InHex := False
      Else If (K.Kind = kkKey) And (K.Code = kBack) Then
        Delete(Hex, Length(Hex), 1)
      Else If (K.Kind = kkKey) And (K.Code = kEnter) Then
        Begin
        If Length(Hex) = 6 Then
          Begin
          Rgb := 0;
          For I := 1 To 6 Do
            Rgb := Rgb * 16 + LongWord(HexVal(Hex[I]));
          Mode := 2;
          Sel := RgbTo256((Rgb Shr 16) And $FF, (Rgb Shr 8) And $FF, Rgb And $FF);
          InHex := False;
          End;
        End
      Else If (K.Kind = kkChar) And (K.Ch < 128) And (HexVal(Chr(K.Ch)) >= 0) And (Length(Hex) < 6) Then
        Hex := Hex + Chr(K.Ch);
      Continue;
      End;
    If K.Kind = kkKey Then
      Case K.Code Of
        kEsc: Exit;
        kEnter:
          Begin
          Case Mode Of
            0: C := U8Index(Sel);
            1: C := 0;
            2: C := U8Rgb((Rgb Shr 16) And $FF, (Rgb Shr 8) And $FF, Rgb And $FF);
          End;
          PickColour := True;
          Exit;
          End;
        kLeft: Begin Mode := 0; If Sel > 0 Then Dec(Sel); End;
        kRight: Begin Mode := 0; If Sel < 255 Then Inc(Sel); End;
        kUp: Begin Mode := 0; If Sel >= 16 Then Dec(Sel, 16); End;
        kDown: Begin Mode := 0; If Sel < 240 Then Inc(Sel, 16); End;
        kHome: Begin Mode := 0; Sel := 0; End;
        kEnd: Begin Mode := 0; Sel := 255; End;
      End
    Else If K.Kind = kkChar Then
      Begin
      If (K.Mods = 0) And ((K.Ch = Ord('d')) Or (K.Ch = Ord('D'))) Then
        Mode := 1
      Else If (K.Mods = 0) And (K.Ch = Ord('#')) Then
        Begin InHex := True; Hex := ''; End;
      End
    Else If (K.Kind = kkMouse) And (K.Act = maDown) And (K.MX >= X + 3) And (K.MX < X + 3 + 32) And (K.MY >= Y + 2) And (K.MY < Y + 18) Then
      Begin
      Mode := 0;
      Sel := (K.MY - Y - 2) * 16 + (K.MX - X - 3) Div 2;
      End;
    End;
  End;


End.
