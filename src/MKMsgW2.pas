{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKMsgW2;       {Wildcat! 2.6 message base object (read only)}

{$I MKB.Def}

{
     MKMsgW2 - the message file of Wildcat! 2.6 (WILDCAT.md), READ ONLY.  Wildcat 2.6 keeps all conferences in one fileblock, MSGFILE.DAT and MSGFILE.IX (B-Tree Filer, read through
     MKBTF), with 256 byte records.  The area is a conference of it: SetMsgPath takes the path and base name without extension and the conference letter after a colon,
     '/wc/msgfile:A' (the file id of the area is 'msgfile:A').  Nothing here was written from a description of the format; it was decoded from samples (tests/data/wildcat/msgfile.*):

        header (136 bytes)   status LongInt (0) | number Word | date LongInt, days since 1-1-1600 | time LongInt, seconds | from, to, subject String[37] each |
                             conference Char | lines Byte | 6 flag bytes: [0] thread (a message with replies, a reply), [1] private, [5] received | the lines: String[80] in 81 bytes each
        keys                 1 number + conference (3) | 2 to, 12 bytes packed + number (14), the name with the last word first: MARK MAY is packed as MAY MARK | 3 from, the same | 4 conference + number (3) | 5 subject, 28 bytes packed + number (30)
        MESSAGE.DAT          three LongInts, 10 1 10 with ten messages (not used here)

     Message numbers run through the whole file, so the numbers of one conference have gaps.  Deleting a message in Wildcat moves it into conference Y (the wastebasket), where
     it is just another conference; no message is "deleted" here.  Not stored in 2.6 and so not shown: addresses, a reference to the answered message, kludge lines, cost, last-read pointers.
     Everything that would change the base does nothing and leaves the error code at w2ReadOnly (WriteMsg and CreateMsgBase return it).  Earlier 2.x versions used another format.
}


Interface

Uses MKGlobT, MKMsgAbs, MKBTF, MKMsgWC,
  Dos;


Const
  w2Ok          = 0;
  w2NoPath      = 100;
  w2NoConf      = 110;                {no conference letter after the colon}
  w2NotFound    = 1040;
  w2BadFormat   = 1000;
  w2OpenError   = 1010;               {MKBTF could not open it: MKBTF's error is in W2Info^.BtError}
  w2ReadOnly    = 1500;

  W2HeadSize = 136;
  W2LineSize = 81;
  W2MaxLines = 255;
  W2MaxRec   = W2HeadSize + W2MaxLines * W2LineSize;


Type W2HeadType = Record
  Status: LongInt;
  MsgNumber: Word;
  DateD: LongInt;                     { days since 1-1-1600 }
  DateT: LongInt;                     { seconds since midnight }
  From: String[37];
  To_: String[37];
  Subject: String[37];
  Conf: Char;
  NumLines: Byte;
  Fl: Array[0..5] Of Byte;
  End;


Type W2InfoType = Record
  BasePath: String[255];
  Conf: Char;
  Error: Word;
  BtError: Word;
  Fb: BTFileObj;
  Opened: Boolean;
  Found: Boolean;
  CurKey: String;
  CurRef: LongInt;
  CurNum: LongInt;
  HdrLoaded: Boolean;
  Hdr: W2HeadType;
  TextLoaded: Boolean;
  TextLen: Word;
  TxtPos: LongInt;
  Text: Array[0..W2MaxLines * 81 + 10] Of Byte;
  Raw: Array[0..W2MaxRec + 10] Of Byte;
  Count: LongInt;                     { -1: not counted yet }
  YFound: Boolean;
  YStage: Byte;
  YNames: Array[1..2] Of String[12];
  YKey: String;
  YRef: LongInt;
  End;


Type W2MsgObj = Object(AbsMsgObj)
  W2Info: ^W2InfoType;
  Constructor Init;
  Destructor Done; Virtual;
  Procedure SetMsgPath(MP: String); Virtual;
  Function  OpenMsgBase: Word; Virtual;
  Function  CloseMsgBase: Word; Virtual;
  Function  CreateMsgBase(MaxMsg: Word; MaxDays: Word): Word; Virtual;
  Function  MsgBaseExists: Boolean; Virtual;
  Function  LockMsgBase: Boolean; Virtual;
  Function  UnLockMsgBase: Boolean; Virtual;
  Function  WriteMsg: Word; Virtual;
  Procedure StartNewMsg; Virtual;
  Procedure ReWriteHdr; Virtual;
  Procedure DeleteMsg; Virtual;
  Procedure DoChar(Ch: Char); Virtual;
  Procedure DoKludgeLn(Str: String); Virtual;
  Procedure SetFrom(Name: String); Virtual;
  Procedure SetTo(Name: String); Virtual;
  Procedure SetSubj(Str: String); Virtual;
  Procedure SetRcvd(RS: Boolean); Virtual;
  Procedure SetPriv(PS: Boolean); Virtual;
  Function  GetChar: Char; Virtual;
  Function  EOM: Boolean; Virtual;
  Function  GetFrom: String; Virtual;
  Function  GetTo: String; Virtual;
  Function  GetSubj: String; Virtual;
  Function  GetCost: Word; Virtual;
  Function  GetDate: String; Virtual;
  Function  GetTime: String; Virtual;
  Function  GetRefer: LongInt; Virtual;
  Function  GetSeeAlso: LongInt; Virtual;
  Function  GetMsgNum: LongInt; Virtual;
  Procedure GetOrig(Var Addr: AddrType); Virtual;
  Procedure GetDest(Var Addr: AddrType); Virtual;
  Function  IsLocal: Boolean; Virtual;
  Function  IsRcvd: Boolean; Virtual;
  Function  IsPriv: Boolean; Virtual;
  Function  IsDeleted: Boolean; Virtual;
  Function  IsEchoed: Boolean; Virtual;
  Function  GetMsgLoc: LongInt; Virtual;
  Procedure SetMsgLoc(ML: LongInt); Virtual;
  Procedure MsgStartUp; Virtual;
  Procedure MsgTxtStartUp; Virtual;
  Procedure SeekFirst(MsgNum: LongInt); Virtual;
  Procedure SeekNext; Virtual;
  Procedure SeekPrior; Virtual;
  Function  SeekFound: Boolean; Virtual;
  Procedure YoursFirst(Name: String; Handle: String); Virtual;
  Procedure YoursNext; Virtual;
  Function  YoursFound: Boolean; Virtual;
  Function  GetHighMsgNum: LongInt; Virtual;
  Function  GetHighActiveMsgNum: LongInt; Virtual;
  Function  NumberOfMsgs: LongInt; Virtual;
  Function  GetLastRead(UNum: LongInt): LongInt; Virtual;
  Function  GetTxtPos: LongInt; Virtual;
  Procedure SetTxtPos(TP: LongInt); Virtual;
  End;

Type W2MsgPtr = ^W2MsgObj;


Implementation

Uses MKFile;


Function NameKey(Name: String): String;
  {the packed name of keys 2 and 3: the last word first, then the others ("MARK MAY" is packed as "MAY MARK"), 12 bytes}
  Var
    P: Integer;

  Begin
  While (Length(Name) > 0) And (Name[Length(Name)] = ' ') Do
    Dec(Name[0]);
  P := Length(Name);
  While (P > 0) And (Name[P] <> ' ') Do
    Dec(P);
  If P > 0 Then
    Name := Copy(Name, P + 1, 255) + ' ' + Copy(Name, 1, P - 1);
  NameKey := WCPack6BitKeyUC(Copy(Name, 1, 15), 12);        {15 characters only: the sixteenth is not in the sample keys (SOFTWARE MUSTAN)}
  End;


Function Two(N: Word): String;
  Begin
  Two := Chr(48 + (N Div 10) Mod 10) + Chr(48 + N Mod 10);
  End;


Constructor W2MsgObj.Init;
  Begin
  Inherited Init;
  New(W2Info);
  FillChar(W2Info^, SizeOf(W2Info^), 0);
  W2Info^.Fb.BT := Nil;
  W2Info^.Count := -1;
  End;


Destructor W2MsgObj.Done;
  Begin
  If W2Info^.Opened Then
    If CloseMsgBase = 0 Then;
  Dispose(W2Info);
  Inherited Done;
  End;


Procedure W2MsgObj.SetMsgPath(MP: String);
  {'path/msgfile:A': the conference after the last colon that comes after the last slash}
  Var
    i, Colon: Integer;

  Begin
  Colon := 0;
  For i := 1 To Length(MP) Do
    Begin
    If (MP[i] = '/') Or (MP[i] = '\') Then
      Colon := 0
    Else If MP[i] = ':' Then
      Colon := i;
    End;
  W2Info^.Conf := #0;
  If Colon > 0 Then
    Begin
    If Colon < Length(MP) Then
      W2Info^.Conf := UpCase(MP[Colon + 1]);
    MP := Copy(MP, 1, Colon - 1);
    End;
  W2Info^.BasePath := MP;
  End;


Function W2MsgObj.MsgBaseExists: Boolean;
  Begin
  MsgBaseExists := (Length(W2Info^.BasePath) > 0) And FileExist(W2Info^.BasePath + '.dat') And FileExist(W2Info^.BasePath + '.ix');
  End;


Function W2MsgObj.OpenMsgBase: Word;
  Begin
  W2Info^.Error := 0;
  If Length(W2Info^.BasePath) = 0 Then
    W2Info^.Error := w2NoPath
  Else If W2Info^.Conf = #0 Then
    W2Info^.Error := w2NoConf
  Else If Not MsgBaseExists Then
    W2Info^.Error := w2NotFound;
  If (W2Info^.Error = 0) And W2Info^.Opened Then
    If CloseMsgBase <> 0 Then;
  If W2Info^.Error = 0 Then
    Begin
    W2Info^.Fb.Init(W2Info^.BasePath);
    W2Info^.Fb.OpenRead;
    If W2Info^.Fb.BTError <> 0 Then
      Begin
      W2Info^.BtError := W2Info^.Fb.BTError;
      W2Info^.Error := w2OpenError;
      W2Info^.Fb.Done;
      End
    Else If (W2Info^.Fb.GetNumKeys <> 5) Or (W2Info^.Fb.GetRecLen <> 256) Or (W2Info^.Fb.GetKeyLen(1) <> 3) Or (W2Info^.Fb.GetKeyLen(2) <> 14) Or (W2Info^.Fb.GetKeyLen(3) <> 14)
         Or (W2Info^.Fb.GetKeyLen(4) <> 3) Or (W2Info^.Fb.GetKeyLen(5) <> 30) Then
      Begin
      W2Info^.Error := w2BadFormat;
      W2Info^.Fb.Close;
      W2Info^.Fb.Done;
      End
    Else
      Begin
      W2Info^.Opened := True;
      W2Info^.Found := False;
      W2Info^.HdrLoaded := False;
      W2Info^.TextLoaded := False;
      W2Info^.Count := -1;
      End;
    End;
  OpenMsgBase := W2Info^.Error;
  End;


Function W2MsgObj.CloseMsgBase: Word;
  Begin
  If W2Info^.Opened Then
    Begin
    W2Info^.Fb.Close;
    W2Info^.Fb.Done;
    W2Info^.Opened := False;
    End;
  W2Info^.Found := False;
  CloseMsgBase := 0;
  End;


Function W2MsgObj.CreateMsgBase(MaxMsg: Word; MaxDays: Word): Word;
  Begin
  W2Info^.Error := w2ReadOnly;
  CreateMsgBase := w2ReadOnly;
  End;


Function W2MsgObj.LockMsgBase: Boolean;
  Begin
  LockMsgBase := True;
  End;


Function W2MsgObj.UnLockMsgBase: Boolean;
  Begin
  UnLockMsgBase := True;
  End;


{ ---- what changes the base: not here ---- }

Function W2MsgObj.WriteMsg: Word;
  Begin
  W2Info^.Error := w2ReadOnly;
  WriteMsg := w2ReadOnly;
  End;


Procedure W2MsgObj.StartNewMsg;
  Begin
  W2Info^.Error := w2ReadOnly;
  End;


Procedure W2MsgObj.ReWriteHdr;
  Begin
  W2Info^.Error := w2ReadOnly;
  End;


Procedure W2MsgObj.DeleteMsg;
  Begin
  W2Info^.Error := w2ReadOnly;
  End;


Procedure W2MsgObj.DoChar(Ch: Char);
  Begin
  End;


Procedure W2MsgObj.DoKludgeLn(Str: String);
  Begin
  End;


Procedure W2MsgObj.SetFrom(Name: String);
  Begin
  End;


Procedure W2MsgObj.SetTo(Name: String);
  Begin
  End;


Procedure W2MsgObj.SetSubj(Str: String);
  Begin
  End;


Procedure W2MsgObj.SetRcvd(RS: Boolean);
  Begin
  End;


Procedure W2MsgObj.SetPriv(PS: Boolean);
  Begin
  End;


Function W2MsgObj.GetLastRead(UNum: LongInt): LongInt;
  Begin
  GetLastRead := 0;
  End;


{ ---- seeking: key 4 holds the conference and the number ---- }

Function ConfKey(Var M: W2MsgObj; Num: Word): String;
  Begin
  ConfKey := M.W2Info^.Conf + WCWordToKey(Num);
  End;


Procedure TakeKey(Var M: W2MsgObj);
  {the key just found: it belongs to this conference, or the seek ends}
  Begin
  If (M.W2Info^.Fb.BTError = 0) And (Length(M.W2Info^.CurKey) = 3) And (M.W2Info^.CurKey[1] = M.W2Info^.Conf) Then
    Begin
    M.W2Info^.Found := True;
    M.W2Info^.CurNum := WCKeyToWord(M.W2Info^.CurKey);
    End
  Else
    M.W2Info^.Found := False;
  End;


Procedure W2MsgObj.SeekFirst(MsgNum: LongInt);
  Begin
  W2Info^.Found := False;
  W2Info^.HdrLoaded := False;
  W2Info^.TextLoaded := False;
  If Not W2Info^.Opened Then
    Exit;
  If MsgNum < 0 Then
    MsgNum := 0;
  If MsgNum > 65535 Then
    Exit;
  W2Info^.CurKey := ConfKey(Self, MsgNum);
  W2Info^.Fb.SearchKey(4, W2Info^.CurKey, W2Info^.CurRef);
  TakeKey(Self);
  End;


Procedure W2MsgObj.SeekNext;
  Begin
  If (Not W2Info^.Opened) Or (Not W2Info^.Found) Then
    Begin
    W2Info^.Found := False;
    Exit;
    End;
  W2Info^.HdrLoaded := False;
  W2Info^.TextLoaded := False;
  W2Info^.Fb.NextKey(4, W2Info^.CurKey, W2Info^.CurRef);
  TakeKey(Self);
  End;


Procedure W2MsgObj.SeekPrior;
  Begin
  If (Not W2Info^.Opened) Or (Not W2Info^.Found) Then
    Begin
    W2Info^.Found := False;
    Exit;
    End;
  W2Info^.HdrLoaded := False;
  W2Info^.TextLoaded := False;
  W2Info^.Fb.PrevKey(4, W2Info^.CurKey, W2Info^.CurRef);
  TakeKey(Self);
  End;


Function W2MsgObj.SeekFound: Boolean;
  Begin
  SeekFound := W2Info^.Found;
  End;


Function W2MsgObj.GetMsgLoc: LongInt;
  Begin
  GetMsgLoc := W2Info^.CurNum;
  End;


Procedure W2MsgObj.SetMsgLoc(ML: LongInt);
  Begin
  SeekFirst(ML);
  If W2Info^.Found And (W2Info^.CurNum <> ML) Then
    W2Info^.Found := False;
  If W2Info^.Found Then
    MsgStartUp;
  End;


{ ---- the current message ---- }

Procedure W2MsgObj.MsgStartUp;
  Var
    Len: Word;

  Begin
  W2Info^.HdrLoaded := False;
  W2Info^.TextLoaded := False;
  W2Info^.TxtPos := 0;
  If Not (W2Info^.Opened And W2Info^.Found) Then
    Exit;
  FillChar(W2Info^.Hdr, SizeOf(W2Info^.Hdr), 0);
  Len := W2HeadSize;
  W2Info^.Fb.GetVarRecPart(W2Info^.CurRef, W2Info^.Hdr, Len);
  W2Info^.HdrLoaded := (W2Info^.Fb.BTError = 0) And (Len = W2HeadSize);
  End;


Procedure LoadText(Var M: W2MsgObj);
  {the lines of the message made into text: each line ended by CR}
  Var
    Len: Word;
    i, L, Off, N: Word;

  Begin
  If M.W2Info^.TextLoaded Then
    Exit;
  M.W2Info^.TextLoaded := True;
  M.W2Info^.TextLen := 0;
  M.W2Info^.TxtPos := 0;
  If Not (M.W2Info^.Opened And M.W2Info^.Found) Then
    Exit;
  Len := W2MaxRec;
  M.W2Info^.Fb.GetVarRec(M.W2Info^.CurRef, M.W2Info^.Raw, Len);
  If (M.W2Info^.Fb.BTError <> 0) Or (Len < W2HeadSize) Then
    Exit;
  N := M.W2Info^.Raw[129];
  Off := W2HeadSize;
  For i := 1 To N Do
    Begin
    If Off + W2LineSize > Len Then
      Break;
    L := M.W2Info^.Raw[Off];
    If L > 80 Then
      L := 80;
    Move(M.W2Info^.Raw[Off + 1], M.W2Info^.Text[M.W2Info^.TextLen], L);
    Inc(M.W2Info^.TextLen, L);
    M.W2Info^.Text[M.W2Info^.TextLen] := 13;
    Inc(M.W2Info^.TextLen);
    Inc(Off, W2LineSize);
    End;
  End;


Procedure W2MsgObj.MsgTxtStartUp;
  Begin
  W2Info^.TextLoaded := False;
  LoadText(Self);
  W2Info^.TxtPos := 0;
  End;


Function W2MsgObj.GetChar: Char;
  Begin
  LoadText(Self);
  If W2Info^.TxtPos < W2Info^.TextLen Then
    Begin
    GetChar := Chr(W2Info^.Text[W2Info^.TxtPos]);
    Inc(W2Info^.TxtPos);
    End
  Else
    GetChar := #0;
  End;


Function W2MsgObj.EOM: Boolean;
  Begin
  LoadText(Self);
  EOM := W2Info^.TxtPos >= W2Info^.TextLen;
  End;


Function W2MsgObj.GetTxtPos: LongInt;
  Begin
  GetTxtPos := W2Info^.TxtPos;
  End;


Procedure W2MsgObj.SetTxtPos(TP: LongInt);
  Begin
  W2Info^.TxtPos := TP;
  End;


Function W2MsgObj.GetFrom: String;
  Begin
  If W2Info^.HdrLoaded Then
    GetFrom := W2Info^.Hdr.From
  Else
    GetFrom := '';
  End;


Function W2MsgObj.GetTo: String;
  Begin
  If W2Info^.HdrLoaded Then
    GetTo := W2Info^.Hdr.To_
  Else
    GetTo := '';
  End;


Function W2MsgObj.GetSubj: String;
  Begin
  If W2Info^.HdrLoaded Then
    GetSubj := W2Info^.Hdr.Subject
  Else
    GetSubj := '';
  End;


Function W2MsgObj.GetCost: Word;
  Begin
  GetCost := 0;
  End;


Function W2MsgObj.GetDate: String;
  Var
    Y, M, D: Word;

  Begin
  If Not W2Info^.HdrLoaded Then
    Begin
    GetDate := '';
    Exit;
    End;
  WCDays2Date(W2Info^.Hdr.DateD - 109573, Y, M, D);          {109573: days from 1-1-1600 to 1-1-1900}
  GetDate := Two(M) + '-' + Two(D) + '-' + Two(Y Mod 100);
  End;


Function W2MsgObj.GetTime: String;
  Begin
  If Not W2Info^.HdrLoaded Then
    Begin
    GetTime := '';
    Exit;
    End;
  GetTime := Two((W2Info^.Hdr.DateT Div 3600) Mod 24) + ':' + Two((W2Info^.Hdr.DateT Div 60) Mod 60);
  End;


Function W2MsgObj.GetRefer: LongInt;
  Begin
  GetRefer := 0;
  End;


Function W2MsgObj.GetSeeAlso: LongInt;
  Begin
  GetSeeAlso := 0;
  End;


Function W2MsgObj.GetMsgNum: LongInt;
  Begin
  GetMsgNum := W2Info^.CurNum;
  End;


Procedure W2MsgObj.GetOrig(Var Addr: AddrType);
  Begin
  FillChar(Addr, SizeOf(Addr), 0);
  End;


Procedure W2MsgObj.GetDest(Var Addr: AddrType);
  Begin
  FillChar(Addr, SizeOf(Addr), 0);
  End;


Function W2MsgObj.IsLocal: Boolean;
  Begin
  IsLocal := True;
  End;


Function W2MsgObj.IsRcvd: Boolean;
  Begin
  IsRcvd := W2Info^.HdrLoaded And (W2Info^.Hdr.Fl[5] <> 0);
  End;


Function W2MsgObj.IsPriv: Boolean;
  Begin
  IsPriv := W2Info^.HdrLoaded And (W2Info^.Hdr.Fl[1] <> 0);
  End;


Function W2MsgObj.IsDeleted: Boolean;
  Begin
  IsDeleted := False;
  End;


Function W2MsgObj.IsEchoed: Boolean;
  Begin
  IsEchoed := False;
  End;


{ ---- your mail: key 2, the packed name of the addressee (12 bytes) and the number ---- }

Procedure FindYours(Var M: W2MsgObj; First: Boolean);
  Var
    P: String;
    Done: Boolean;
    Len: Word;
    H: W2HeadType;

  Begin
  M.W2Info^.YFound := False;
  Done := False;
  While (Not Done) And (M.W2Info^.YStage <= 2) Do
    Begin
    If M.W2Info^.YNames[M.W2Info^.YStage] = '' Then
      Begin
      Inc(M.W2Info^.YStage);
      First := True;
      Continue;
      End;
    P := M.W2Info^.YNames[M.W2Info^.YStage];
    If First Then
      Begin
      M.W2Info^.YKey := P + WCWordToKey(0);
      M.W2Info^.Fb.SearchKey(2, M.W2Info^.YKey, M.W2Info^.YRef);
      First := False;
      End
    Else
      M.W2Info^.Fb.NextKey(2, M.W2Info^.YKey, M.W2Info^.YRef);
    If (M.W2Info^.Fb.BTError = 0) And (Copy(M.W2Info^.YKey, 1, 12) = P) Then
      Begin
      Len := W2HeadSize;
      M.W2Info^.Fb.GetVarRecPart(M.W2Info^.YRef, H, Len);
      If (M.W2Info^.Fb.BTError = 0) And (H.Conf = M.W2Info^.Conf) Then       {mail to the name in another conference is not ours}
        Begin
        M.W2Info^.YFound := True;
        M.W2Info^.CurRef := M.W2Info^.YRef;
        M.W2Info^.CurNum := WCKeyToWord(M.W2Info^.YKey);
        M.W2Info^.CurKey := ConfKey(M, M.W2Info^.CurNum);
        M.W2Info^.Found := True;
        M.W2Info^.HdrLoaded := False;
        M.W2Info^.TextLoaded := False;
        Done := True;
        End;
      End
    Else
      Begin
      Inc(M.W2Info^.YStage);
      First := True;
      End;
    End;
  End;


Procedure W2MsgObj.YoursFirst(Name: String; Handle: String);
  Begin
  W2Info^.YFound := False;
  If Not W2Info^.Opened Then
    Exit;
  If Name = '' Then
    W2Info^.YNames[1] := ''
  Else
    W2Info^.YNames[1] := NameKey(Name);
  If (Handle = '') Or (NameKey(Handle) = W2Info^.YNames[1]) Then
    W2Info^.YNames[2] := ''
  Else
    W2Info^.YNames[2] := NameKey(Handle);
  W2Info^.YStage := 1;
  FindYours(Self, True);
  End;


Procedure W2MsgObj.YoursNext;
  Begin
  If W2Info^.YFound Then
    FindYours(Self, False);
  End;


Function W2MsgObj.YoursFound: Boolean;
  Begin
  YoursFound := W2Info^.YFound;
  End;


{ ---- the numbers ---- }

Function W2MsgObj.GetHighMsgNum: LongInt;
  Var
    K: String;
    Ref: LongInt;

  Begin
  GetHighMsgNum := 0;
  If Not W2Info^.Opened Then
    Exit;
  If W2Info^.Conf = #255 Then
    Begin
    K := '';
    W2Info^.Fb.LastKey(4, K, Ref);
    End
  Else
    Begin
    K := Chr(Ord(W2Info^.Conf) + 1) + WCWordToKey(0);       {the first key of the next conference, then one back}
    W2Info^.Fb.SearchKey(4, K, Ref);
    If W2Info^.Fb.BTError = 0 Then
      W2Info^.Fb.PrevKey(4, K, Ref)
    Else
      Begin
      K := '';
      W2Info^.Fb.LastKey(4, K, Ref);
      End;
    End;
  If (W2Info^.Fb.BTError = 0) And (Length(K) = 3) And (K[1] = W2Info^.Conf) Then
    GetHighMsgNum := WCKeyToWord(K);
  End;


Function W2MsgObj.GetHighActiveMsgNum: LongInt;
  Begin
  GetHighActiveMsgNum := GetHighMsgNum;
  End;


Function W2MsgObj.NumberOfMsgs: LongInt;
  Var
    K: String;
    Ref, N: LongInt;

  Begin
  NumberOfMsgs := 0;
  If Not W2Info^.Opened Then
    Exit;
  If W2Info^.Count < 0 Then
    Begin
    N := 0;
    K := ConfKey(Self, 0);
    W2Info^.Fb.SearchKey(4, K, Ref);
    While (W2Info^.Fb.BTError = 0) And (Length(K) = 3) And (K[1] = W2Info^.Conf) Do
      Begin
      Inc(N);
      W2Info^.Fb.NextKey(4, K, Ref);
      End;
    W2Info^.Count := N;
    End;
  NumberOfMsgs := W2Info^.Count;
  End;


End.
