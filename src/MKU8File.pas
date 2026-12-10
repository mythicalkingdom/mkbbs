{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKU8File;   {mkdraw8: .utf files (UTF-8 text with ANSI colour sequences) to and from a TTuiGrid, and the colour sequences of the screen}

{$MODE OBJFPC}
{$H+}

{
     Load takes what other tools write (tools/img2utf.sh, chafa, hand made files): UTF-8 text, SGR in the semicolon and the colon form (30-37 40-47 90-97 100-107,
     38 / 48 with 5;n and 2;r;g;b, 39 49, bold dim italic underline blink reverse and their off codes), ESC[?33h / l, CR LF TAB BS, and the cursor
     moves a few tools use (CUP, CUU CUD CUF CUB, CNL CPL, CHA, VPA, ED 2, EL, save / restore cursor).  Everything else is ignored and counted.  Text past the width
     wraps to the next row as on a terminal; rows past the height are cut (counted).

     Save writes one fixed form: per row the SGR where the look changes (ESC[0;...m), ESC[0m before the line end, CR LF; trailing blank cells and rows are left out; no BOM,
     no SAUCE.  A grid that is saved, loaded and saved again gives the same file.

}

Interface

Uses TuiCell;

Type
  TU8LoadInfo = Record
    Ignored: Integer;                   {sequences that were not understood}
    BadUtf8: Integer;                   {invalid UTF-8 sequences (shown as U+FFFD)}
    RowsUsed: Integer;                  {rows that hold a character}
    Cut: Integer;                       {characters that did not fit below the last row}
    End;

Procedure U8Load(G: TTuiGrid; Const Data: String; Var Info: TU8LoadInfo);      {draws onto G from the top left (G is not cleared; its iCE flag is set by ESC[?33h)}
Function  U8LoadFile(G: TTuiGrid; Const Name: String; Var Info: TU8LoadInfo): Boolean;   {clears G first}
Function  U8Save(G: TTuiGrid): String;
Function  U8SaveAs(G: TTuiGrid; Depth: Byte): String;                              {Depth 0: the colours cut to 16, 1: 256, 2: as they are}
Function  U8ReadBytes(Const Name: String; Var S: String): Boolean;                {a whole file (up to 4 MB)}
Function  U8WriteBytes(Const Name, S: String; Backup: Boolean): Boolean;
Function  U8SaveFile(G: TTuiGrid; Const Name: String; Backup: Boolean): Boolean;   {Backup: the old file is kept as Name.bak}
Function  GridIce(G: TTuiGrid): Boolean;                                          {the file switches iCE colours on (ESC[?33h): kept as loaded; the editor does not offer it yet}
Procedure SetGridIce(G: TTuiGrid; On: Boolean);                                  {(kept in the UserFlags of the grid, so TakeFrom copies it)}


Implementation

Uses Classes, SysUtils, MKFile, MKExtColor, TuiSgr;

Const
  Esc = #27;
  IceBit = 1;
  MaxFile = 4 * 1024 * 1024;


Function GridIce(G: TTuiGrid): Boolean;
  Begin
  GridIce := G.UserFlags And IceBit <> 0;
  End;


Procedure SetGridIce(G: TTuiGrid; On: Boolean);
  Begin
  If On Then
    G.UserFlags := G.UserFlags Or IceBit
  Else
    G.UserFlags := G.UserFlags And Not LongWord(IceBit);
  End;


{ ------------------------------------------------------------------ load }

Procedure U8Load(G: TTuiGrid; Const Data: String; Var Info: TU8LoadInfo);
  Const
    MaxPar = 32;
  Var
    I: Integer;
    B: Byte;
    X, Y, SaveX, SaveY: Integer;
    Fg, Bg: TTuiColour;
    Flags: Byte;
    State: Byte;                        {0 text, 1 after ESC, 2 in ESC [, 3 in ESC ] (skipped to BEL or ESC \), 4 after ESC and an intermediate byte, 5 in ESC ] after an ESC}
    Need: Integer;                      {UTF-8 continuation bytes to come}
    Cp, MinCp: LongWord;
    Par: String;
    NP: Integer;
    V: Array[0..MaxPar - 1] Of Integer;
    Sp: Array[0..MaxPar - 1] Of Char;   {the separator after each parameter}
    Priv: Char;
    Inter: Boolean;                     {an intermediate byte (0x20..0x2F) was seen inside ESC [}


  Procedure Ignore;
    Begin
    Inc(Info.Ignored);
    End;


  Procedure Emit(U: LongWord);
    Var
      Wd: Integer;
    Begin
    Wd := TuiCharWidth(U);
    If Wd = 0 Then
      Begin
      If (X > 0) And (Y < G.H) Then
        G.AddMark(X - 1, Y, U);
      Exit;
      End;
    If X + Wd > G.W Then
      Begin
      X := 0;
      Inc(Y);
      End;
    If Y >= G.H Then
      Begin
      Inc(Info.Cut);
      Inc(X, Wd);
      Exit;
      End;
    G.Put(X, Y, U, Fg, Bg, Flags);
    Inc(X, Wd);
    If Y + 1 > Info.RowsUsed Then
      Info.RowsUsed := Y + 1;
    End;


  Procedure ClampXY;
    Begin
    If X < 0 Then X := 0;
    If X >= G.W Then X := G.W - 1;
    If Y < 0 Then Y := 0;
    If Y >= G.H Then Y := G.H - 1;
    End;


  Function P(N, Def: Integer): Integer;       {parameter N (0 based), Def when it is empty or not there}
    Begin
    If (N >= NP) Or (V[N] < 0) Then
      P := Def
    Else
      P := V[N];
    End;


  Function Byte255(N: Integer): Byte;
    Begin
    If N < 0 Then N := 0;
    If N > 255 Then N := 255;
    Byte255 := N;
    End;


  Procedure Sgr;
    Var
      J, K, M: Integer;
      Back: Boolean;
      C: TTuiColour;
      Ok: Boolean;
    Begin
    If NP = 0 Then
      Begin
      Fg := 0;
      Bg := 0;
      Flags := 0;
      Exit;
      End;
    J := 0;
    While J < NP Do
      Begin
      M := P(J, 0);
      Case M Of
        0: Begin Fg := 0; Bg := 0; Flags := 0; End;
        1: Flags := Flags Or cfBold;
        2: Flags := Flags Or cfDim;
        3: Flags := Flags Or cfItalic;
        4: Flags := Flags Or cfUnderline;
        5, 6: Flags := Flags Or cfBlink;
        7: Flags := Flags Or cfReverse;
        22: Flags := Flags And Not (cfBold Or cfDim);
        23: Flags := Flags And Not cfItalic;
        24: Flags := Flags And Not cfUnderline;
        25: Flags := Flags And Not cfBlink;
        27: Flags := Flags And Not cfReverse;
        30..37: Fg := TuiIndex(M - 30);
        39: Fg := 0;
        40..47: Bg := TuiIndex(M - 40);
        49: Bg := 0;
        90..97: Fg := TuiIndex(M - 90 + 8);
        100..107: Bg := TuiIndex(M - 100 + 8);
        38, 48:
          Begin
          Back := M = 48;
          Ok := False;
          C := 0;
          If (J < NP - 1) And (Sp[J] = ':') Then
            Begin                                                {38:5:n  38:2:r:g:b  38:2::r:g:b (a colour space id)}
            K := J + 1;
            While (K < NP - 1) And (Sp[K] = ':') Do
              Inc(K);                                            {K: the last parameter of the colon chain}
            If (P(J + 1, -1) = 5) And (K >= J + 2) Then
              Begin
              C := TuiIndex(Byte255(P(J + 2, 0)));
              Ok := True;
              End
            Else If (P(J + 1, -1) = 2) And (K >= J + 4) Then
              Begin
              C := TuiRgb(Byte255(P(K - 2, 0)), Byte255(P(K - 1, 0)), Byte255(P(K, 0)));
              Ok := True;
              End;
            J := K;
            End
          Else If P(J + 1, -1) = 5 Then
            Begin
            If J + 2 < NP Then
              Begin
              C := TuiIndex(Byte255(P(J + 2, 0)));
              Ok := True;
              End;
            J := J + 2;
            End
          Else If P(J + 1, -1) = 2 Then
            Begin
            If J + 4 < NP Then
              Begin
              C := TuiRgb(Byte255(P(J + 2, 0)), Byte255(P(J + 3, 0)), Byte255(P(J + 4, 0)));
              Ok := True;
              End;
            J := J + 4;
            End
          Else
            J := NP;
          If Ok Then
            Begin
            If Back Then Bg := C Else Fg := C;
            End
          Else
            Ignore;
          End;
      Else
        Ignore;
      End;
      Inc(J);
      End;
    End;


  Procedure Blanks(X1, X2, YY: Integer);       {erase: cells X1..X2 of a row (with the background of the pen, as terminals do)}
    Var
      K: Integer;
    Begin
    For K := X1 To X2 Do
      Begin
      G.EraseCell(K, YY, Bg);
      End;
    End;


  Procedure DoCsi(Final: Char);
    Var
      Q, K: Integer;
      NS: String;
    Begin
    {the parameters}
    NP := 0;
    NS := '';
    Priv := #0;
    Q := 1;
    If (Par <> '') And (Par[1] In ['?', '>', '<', '=']) Then
      Begin
      Priv := Par[1];
      Q := 2;
      End;
    For K := Q To Length(Par) + 1 Do
      Begin
      If (K > Length(Par)) Or (Par[K] = ';') Or (Par[K] = ':') Then
        Begin
        If (NP < MaxPar) And ((K <= Length(Par)) Or (NS <> '') Or (NP > 0)) Then
          Begin
          If NS = '' Then
            V[NP] := -1
          Else
            V[NP] := StrToIntDef(NS, 0);
          If K <= Length(Par) Then
            Sp[NP] := Par[K]
          Else
            Sp[NP] := ' ';
          Inc(NP);
          End;
        NS := '';
        End
      Else
        NS := NS + Par[K];
      End;
    If (Priv <> #0) Then
      Begin
      If (Priv = '?') And (NP = 1) And (V[0] = 33) And (Final In ['h', 'l']) Then
        SetGridIce(G, Final = 'h')
      Else
        Ignore;
      Exit;
      End;
    Case Final Of
      'm': Sgr;
      'H', 'f':
        Begin
        Y := P(0, 1) - 1;
        X := P(1, 1) - 1;
        ClampXY;
        End;
      'A': Begin Dec(Y, P(0, 1)); ClampXY; End;
      'B': Begin Inc(Y, P(0, 1)); ClampXY; End;
      'C': Begin Inc(X, P(0, 1)); ClampXY; End;
      'D': Begin Dec(X, P(0, 1)); ClampXY; End;
      'E': Begin Inc(Y, P(0, 1)); X := 0; ClampXY; End;
      'F': Begin Dec(Y, P(0, 1)); X := 0; ClampXY; End;
      'G': Begin X := P(0, 1) - 1; ClampXY; End;
      'd': Begin Y := P(0, 1) - 1; ClampXY; End;
      's': Begin SaveX := X; SaveY := Y; End;
      'u': Begin X := SaveX; Y := SaveY; End;
      'J':
        Begin
        If (P(0, 0) = 2) Or (P(0, 0) = 3) Then
          For K := 0 To G.H - 1 Do
            Blanks(0, G.W - 1, K)
        Else
          Ignore;
        End;
      'K':
        Begin
        ClampXY;
        Case P(0, 0) Of
          0: Blanks(X, G.W - 1, Y);
          1: Blanks(0, X, Y);
          2: Blanks(0, G.W - 1, Y);
        Else
          Ignore;
        End;
        End;
    Else
      Ignore;
    End;
    End;


  Procedure Control(Ch: Byte);
    Begin
    Case Ch Of
      13: X := 0;
      10: Inc(Y);
      9: Begin X := (X Div 8 + 1) * 8; If X > G.W Then X := G.W; End;
      8: If X > 0 Then Dec(X);
      27: State := 1;
    End;                                 {the other controls (bell, shift out ...) draw nothing}
    End;


  Procedure Bad;
    Begin
    Inc(Info.BadUtf8);
    Emit($FFFD);
    End;


  Begin
  X := 0;
  Y := 0;
  SaveX := 0;
  SaveY := 0;
  Fg := 0;
  Bg := 0;
  Flags := 0;
  State := 0;
  Need := 0;
  Cp := 0;
  MinCp := 0;
  Par := '';
  Inter := False;
  NP := 0;
  Priv := #0;
  If (Length(Data) >= 3) And (Data[1] = #$EF) And (Data[2] = #$BB) And (Data[3] = #$BF) Then
    I := 4
  Else
    I := 1;
  While I <= Length(Data) Do
    Begin
    B := Ord(Data[I]);
    Inc(I);
    If (State = 0) And (Need > 0) Then
      Begin
      If (B And $C0) = $80 Then
        Begin
        Cp := (Cp Shl 6) Or (B And $3F);
        Dec(Need);
        If Need = 0 Then
          Begin
          If (Cp < MinCp) Or (Cp > $10FFFF) Or ((Cp >= $D800) And (Cp <= $DFFF)) Then
            Bad
          Else
            Emit(Cp);
          End;
        Continue;
        End;
      Need := 0;                                  {a sequence that was not finished; B is looked at again below}
      Bad;
      End;
    Case State Of
      0:
        Begin
        If B < 32 Then
          Control(B)
        Else If B < $7F Then
          Emit(B)
        Else If B < $A0 Then
          Begin
          If B >= $80 Then
            Bad;                                  {a stray continuation byte}
          End
        Else If B < $C0 Then
          Bad
        Else If B < $C2 Then
          Bad
        Else If B <= $DF Then
          Begin Need := 1; Cp := B And $1F; MinCp := $80; End
        Else If B <= $EF Then
          Begin Need := 2; Cp := B And $0F; MinCp := $800; End
        Else If B <= $F4 Then
          Begin Need := 3; Cp := B And $07; MinCp := $10000; End
        Else
          Bad;
        End;
      1:
        Begin
        If B = Ord('[') Then
          Begin State := 2; Par := ''; Inter := False; End
        Else If (B = Ord(']')) Or (B = Ord('P')) Or (B = Ord('X')) Or (B = Ord('^')) Or (B = Ord('_')) Then
          State := 3
        Else If (B >= $20) And (B <= $2F) Then
          State := 4
        Else If B = 27 Then
          State := 1
        Else
          Begin
          If B = Ord('7') Then
            Begin SaveX := X; SaveY := Y; End
          Else If B = Ord('8') Then
            Begin X := SaveX; Y := SaveY; End
          Else
            Ignore;
          State := 0;
          End;
        End;
      2:
        Begin
        If B = 27 Then
          State := 1
        Else If (B >= $30) And (B <= $3F) Then
          Par := Par + Chr(B)
        Else If (B >= $20) And (B <= $2F) Then
          Inter := True
        Else If (B >= $40) And (B <= $7E) Then
          Begin
          State := 0;
          If Inter Then
            Ignore
          Else
            DoCsi(Chr(B));
          End;
        End;
      3:
        Begin
        If B = 7 Then
          Begin Ignore; State := 0; End
        Else If B = 27 Then
          State := 5;
        End;
      4:
        Begin
        If (B >= $30) And (B <= $7E) Then
          Begin Ignore; State := 0; End;
        End;
      5:
        Begin
        If B = Ord('\') Then
          Begin Ignore; State := 0; End
        Else If B <> 27 Then
          State := 3;
        End;
    End;
    End;
  If State <> 0 Then
    Ignore;                                       {the file ends inside a sequence}
  If Need > 0 Then
    Bad;
  End;


Function U8LoadFile(G: TTuiGrid; Const Name: String; Var Info: TU8LoadInfo): Boolean;
  Var
    F: TFileStream;
    S: String;
  Begin
  U8LoadFile := False;
  FillChar(Info, SizeOf(Info), 0);
  Try
    F := mfOpenStream(Name, fmOpenRead Or fmShareDenyNone);
    Try
      If F.Size > MaxFile Then
        Exit;
      SetLength(S, F.Size);
      If F.Size > 0 Then
        F.ReadBuffer(S[1], F.Size);
    Finally
      F.Free;
    End;
  Except
    Exit;
  End;
  G.Clear;
  SetGridIce(G, False);
  U8Load(G, S, Info);
  U8LoadFile := True;
  End;


{ ------------------------------------------------------------------ save }

Function U8Save(G: TTuiGrid): String;
  Begin
  U8Save := U8SaveAs(G, 2);
  End;


Function U8SaveAs(G: TTuiGrid; Depth: Byte): String;
  Var
    X, Y, LastRow, LastX: Integer;
    C: PTuiCell;
    PenFg, PenBg: TTuiColour;
    PenFl: Byte;
    R: String;


  Function PenDefault: Boolean;
    Begin
    PenDefault := (PenFg = 0) And (PenBg = 0) And (PenFl = 0);
    End;


  Begin
  R := '';
  If GridIce(G) Then
    R := Esc + '[?33h';
  LastRow := -1;
  For Y := 0 To G.H - 1 Do
    For X := 0 To G.W - 1 Do
      If Not G.IsBlank(G.At(X, Y)^) Then
        LastRow := Y;
  PenFg := 0;
  PenBg := 0;
  PenFl := 0;
  For Y := 0 To LastRow Do
    Begin
    LastX := -1;
    For X := 0 To G.W - 1 Do
      If Not G.IsBlank(G.At(X, Y)^) Then
        LastX := X;
    For X := 0 To LastX Do
      Begin
      C := G.At(X, Y);
      If C^.Width = 0 Then
        Continue;
      If Not (G.IsBlank(C^) And (TuiKind(PenBg) = ckDefault) And (PenFl And (cfUnderline Or cfReverse) = 0)) Then
        If (C^.Fg <> PenFg) Or (C^.Bg <> PenBg) Or (C^.Flags <> PenFl) Then
          Begin                                  {(an empty cell on a pen that shows nothing of its foreground is written as it is)}
          R := R + TuiSgrOf(C^.Fg, C^.Bg, C^.Flags, Depth);
          PenFg := C^.Fg;
          PenBg := C^.Bg;
          PenFl := C^.Flags;
          End;
      R := R + G.CellText(X, Y);
      End;
    If Not PenDefault Then
      Begin
      R := R + Esc + '[0m';
      PenFg := 0;
      PenBg := 0;
      PenFl := 0;
      End;
    R := R + #13#10;
    End;
  U8SaveAs := R;
  End;


Function U8WriteBytes(Const Name, S: String; Backup: Boolean): Boolean;
  Var
    F: TFileStream;
    Bak: String;
  Begin
  U8WriteBytes := False;
  If Backup And mfFileExists(Name) Then
    Begin
    Bak := Name + '.bak';
    mfDeleteFile(Bak);
    If Not mfRenameFile(Name, Bak) Then
      Exit;
    End;
  Try
    F := mfOpenStream(Name, fmCreate);
    Try
      If S <> '' Then
        F.WriteBuffer(S[1], Length(S));
    Finally
      F.Free;
    End;
  Except
    Exit;
  End;
  U8WriteBytes := True;
  End;


Function U8SaveFile(G: TTuiGrid; Const Name: String; Backup: Boolean): Boolean;
  Begin
  U8SaveFile := U8WriteBytes(Name, U8Save(G), Backup);
  End;


Function U8ReadBytes(Const Name: String; Var S: String): Boolean;
  Var
    F: TFileStream;
  Begin
  U8ReadBytes := False;
  S := '';
  Try
    F := mfOpenStream(Name, fmOpenRead Or fmShareDenyNone);
    Try
      If F.Size > MaxFile Then
        Exit;
      SetLength(S, F.Size);
      If F.Size > 0 Then
        F.ReadBuffer(S[1], F.Size);
    Finally
      F.Free;
    End;
  Except
    Exit;
  End;
  U8ReadBytes := True;
  End;


End.
