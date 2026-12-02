{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKMsgWC;       {Wildcat! 3.x message base object}

{$I MKB.Def}

{
     MKMsgWC - the message bases of Mustang Software's Wildcat! 3.0 / 3.5 (WILDCAT.md).

     A conference has one B-Tree Filer fileblock, MSGnnn.DAT and MSGnnn.IX (read through MKBTF, which does the B-trees).  Record 1 of the DAT file is the status record (low, high and
     active message number); every other record is the start of a variable length record that holds a message: a 247 byte header (MsgHeaderType of GLOTYPE.PAS), then the text, lines
     ended by CR and the whole text by Ctrl-Z (MsgBytes counts the Ctrl-Z).  Six keys make the index:

        1  the message number             2 bytes   WordToKey
        2  from + number                  21        the name packed in 6 bit characters (19 bytes), then WordToKey
        3  to + number                    21        (the index of "your mail")
        4  the subject + number            21        (Wildcat 3.5; 3.0 had 4 bytes here)
        5  to + number, only a message that is not received and may be received
        6  the number of a deleted message

     SetMsgPath takes the path and base name WITHOUT extension, e.g. '/wc/msgs/msg004' (the extensions are .dat and .ix, lower case).  Names are kept as Wildcat keeps them (upper case).

     This is phase 1: READ ONLY.  Everything that changes the base (WriteMsg, ReWriteHdr, DeleteMsg, CreateMsgBase, SetLastRead ...) does nothing and says so (WriteMsg and CreateMsgBase
     return wcReadOnly, the others leave the error code at wcReadOnly).  Not known and so not shown: the FTN addresses (the 26 spare bytes "for fido mail"), the threads (ThreadRef
     and Reference), kludge lines.  The last read pointers are in the user database of Wildcat, which MK does not use: GetLastRead is 0.

     The base has to be closed by every Wildcat node and tool that has it open (see MKBTF: a Wildcat that is running keeps a network .DIA that this reader would roll back).
}


Interface

Uses MKGlobT, MKMsgAbs, MKBTF,
  Dos;


Const
  wcOk          = 0;
  wcNoPath      = 100;
  wcNotOpen     = 110;
  wcNotFound    = 1040;               {no such base}
  wcBadFormat   = 1000;               {not a Wildcat message base (record length, keys, status record)}
  wcOpenError   = 1010;               {MKBTF could not open it: MKBTF's error is in WCInfo^.BtError}
  wcReadOnly    = 1500;               {phase 1 reads only}

  { MsgFlags }
  wcfPrivate     = $001;
  wcfReceiveable = $002;
  wcfReceived    = $004;
  wcfReceipt     = $008;
  wcfCarboned    = $010;
  wcfForwarded   = $020;
  wcfEchoFlag    = $040;
  wcfNoDelete    = $080;
  wcfHasReplies  = $100;
  wcfDeleted     = $200;

  WCHeadSize = 247;
  WCMaxText  = 12001;


Type WCHeadType = Record                { MsgHeaderType of GLOTYPE.PAS }
  Status: LongInt;                      { B-Tree Filer: 0 }
  MsgNumber: Word;
  From: String[36];
  FromTitle: String[10];
  To_: String[36];
  ToTitle: String[10];
  Subject: String[72];
  DateD: Word;                          { days since 1-1-1900 }
  DateT: LongInt;                       { seconds since midnight }
  ReadD: Word;                          { 65535 and -1: not read }
  ReadT: LongInt;
  MsgFlags: Word;
  ThreadRef: Word;
  Reference: Word;
  MsgBytes: Word;                       { bytes of text, the Ctrl-Z included }
  OrigAttachName: String[12];
  AttachFileName: String[12];
  Spare: Array[1..26] Of Byte;
  End;


Type WCStatusType = Record              { MsgStatusType: record 1 }
  Status: LongInt;
  LowMsg: Word;
  HighMsg: Word;
  ActiveMsg: Word;
  LastExtract: Word;
  Rest: Array[0..493] Of Byte;
  Len: Word;
  Next: LongInt;
  End;


Type WCRecType = Record
  Hdr: WCHeadType;
  Text: Array[0..WCMaxText + 100] Of Byte;
  End;


Type WCInfoType = Record
  BasePath: String[255];
  Error: Word;
  BtError: Word;
  Fb: BTFileObj;
  Opened: Boolean;
  Key4Len: Word;                        { 21 for Wildcat 3.5 }
  Found: Boolean;                       { the seek found a message }
  CurKey: String;
  CurRef: LongInt;
  CurNum: LongInt;
  HdrLoaded: Boolean;
  Hdr: WCHeadType;
  TextLoaded: Boolean;
  TextLen: Word;                        { bytes of the text that are there }
  TxtPos: LongInt;
  Rec: ^WCRecType;
  YFound: Boolean;                      { your mail }
  YStage: Byte;
  YNames: Array[1..2] Of String[19];
  YKey: String;
  YRef: LongInt;
  End;


Type WCMsgObj = Object(AbsMsgObj)
  WCInfo: ^WCInfoType;
  Constructor Init; {Initialize}
  Destructor Done; Virtual; {Done}
  Procedure SetMsgPath(MP: String); Virtual; {Set msg path/other info}
  Function  OpenMsgBase: Word; Virtual; {Open the message base}
  Function  CloseMsgBase: Word; Virtual; {Close the message base}
  Function  CreateMsgBase(MaxMsg: Word; MaxDays: Word): Word; Virtual;
  Function  MsgBaseExists: Boolean; Virtual; {Does msg base exist}
  Function  LockMsgBase: Boolean; Virtual; {Lock the message base}
  Function  UnLockMsgBase: Boolean; Virtual; {Unlock the message base}
  Procedure SetDest(Var Addr: AddrType); Virtual; {Set Zone/Net/Node/Point for Dest}
  Procedure SetOrig(Var Addr: AddrType); Virtual; {Set Zone/Net/Node/Point for Orig}
  Procedure SetFrom(Name: String); Virtual; {Set message from}
  Procedure SetTo(Name: String); Virtual; {Set message to}
  Procedure SetSubj(Str: String); Virtual; {Set message subject}
  Procedure SetCost(SCost: Word); Virtual; {Set message cost}
  Procedure SetRefer(SRefer: LongInt); Virtual; {Set message reference}
  Procedure SetSeeAlso(SAlso: LongInt); Virtual; {Set message see also}
  Procedure SetDate(SDate: String); Virtual; {Set message date}
  Procedure SetTime(STime: String); Virtual; {Set message time}
  Procedure SetLocal(LS: Boolean); Virtual; {Set local status}
  Procedure SetRcvd(RS: Boolean); Virtual; {Set received status}
  Procedure SetPriv(PS: Boolean); Virtual; {Set priveledge vs public status}
  Procedure SetCrash(SS: Boolean); Virtual; {Set crash netmail status}
  Procedure SetKillSent(SS: Boolean); Virtual; {Set kill/sent netmail status}
  Procedure SetSent(SS: Boolean); Virtual; {Set sent netmail status}
  Procedure SetFAttach(SS: Boolean); Virtual; {Set file attach status}
  Procedure SetReqRct(SS: Boolean); Virtual; {Set request receipt status}
  Procedure SetReqAud(SS: Boolean); Virtual; {Set request audit status}
  Procedure SetRetRct(SS: Boolean); Virtual; {Set return receipt status}
  Procedure SetFileReq(SS: Boolean); Virtual; {Set file request status}
  Procedure DoChar(Ch: Char); Virtual; {Add character to message text}
  Function  WriteMsg: Word; Virtual; {Write msg to msg base}
  Function  GetChar: Char; Virtual; {Get msg text character}
  Function  EOM: Boolean; Virtual; {No more msg text}
  Function  GetFrom: String; Virtual; {Get from name on current msg}
  Function  GetTo: String; Virtual; {Get to name on current msg}
  Function  GetSubj: String; Virtual; {Get subject on current msg}
  Function  GetCost: Word; Virtual; {Get cost of current msg}
  Function  GetDate: String; Virtual; {Get date of current msg}
  Function  GetTime: String; Virtual; {Get time of current msg}
  Function  GetRefer: LongInt; Virtual; {Get reply to of current msg}
  Function  GetSeeAlso: LongInt; Virtual; {Get see also of current msg}
  Function  GetMsgNum: LongInt; Virtual; {Get message number}
  Procedure GetOrig(Var Addr: AddrType); Virtual; {Get origin address}
  Procedure GetDest(Var Addr: AddrType); Virtual; {Get destination address}
  Function  IsLocal: Boolean; Virtual; {Is current msg local}
  Function  IsCrash: Boolean; Virtual; {Is current msg crash}
  Function  IsKillSent: Boolean; Virtual; {Is current msg kill sent}
  Function  IsSent: Boolean; Virtual; {Is current msg sent}
  Function  IsFAttach: Boolean; Virtual; {Is current msg file attach}
  Function  IsReqRct: Boolean; Virtual; {Is current msg request receipt}
  Function  IsReqAud: Boolean; Virtual; {Is current msg request audit}
  Function  IsRetRct: Boolean; Virtual; {Is current msg a return receipt}
  Function  IsFileReq: Boolean; Virtual; {Is current msg a file request}
  Function  IsRcvd: Boolean; Virtual; {Is current msg received}
  Function  IsPriv: Boolean; Virtual; {Is current msg priviledged/private}
  Function  IsDeleted: Boolean; Virtual; {Is current msg deleted}
  Function  IsEchoed: Boolean; Virtual; {Is current msg unmoved echomail msg}
  Function  GetMsgLoc: LongInt; Virtual; {To allow reseeking to message}
  Procedure SetMsgLoc(ML: LongInt); Virtual; {Reseek to message}
  Procedure MsgStartUp; Virtual; {Do message set-up tasks}
  Procedure MsgTxtStartUp; Virtual; {Do message text start up tasks}
  Procedure StartNewMsg; Virtual; {Initialize for adding message}
  Procedure SeekFirst(MsgNum: LongInt); Virtual; {Start msg seek}
  Procedure SeekNext; Virtual; {Find next matching msg}
  Procedure SeekPrior; Virtual; {Prior msg}
  Function  SeekFound: Boolean; Virtual; {Msg was found}
  Procedure YoursFirst(Name: String; Handle: String); Virtual; {Seek your mail}
  Procedure YoursNext; Virtual; {Seek next your mail}
  Function  YoursFound: Boolean; Virtual; {Message found}
  Function  GetHighMsgNum: LongInt; Virtual; {Get highest msg number}
  Procedure SetMailType(MT: MsgMailType); Virtual; {Set message base type}
  Procedure ReWriteHdr; Virtual; {Rewrite msg header after changes}
  Procedure DeleteMsg; Virtual; {Delete current message}
  Procedure SetEcho(ES: Boolean); Virtual; {Set echo status}
  Function  NumberOfMsgs: LongInt; Virtual; {Number of messages}
  Function  GetLastRead(UNum: LongInt): LongInt; Virtual; {Get last read for user num}
  Procedure SetLastRead(UNum: LongInt; LR: LongInt); Virtual; {Set last read}
  Function  GetTxtPos: LongInt; Virtual; {Get indicator of msg text position}
  Procedure SetTxtPos(TP: LongInt); Virtual; {Set text position}
  Function  GetHighActiveMsgNum: LongInt; Virtual; {Get highest active msg num}
  End;

Type WCMsgPtr = ^WCMsgObj;


{ The keys, public so that the tests (and a later writer) use the same ones }
Function WCWordToKey(W: Word): String;
Function WCKeyToWord(Const K: String): Word;
Function WCPack6BitKeyUC(Const S: String; Len: Byte): String;
Function WCBuildKey(Var H: WCHeadType; KeyNr: Word): String;
  {the key of a message for key 1 to 6 as Wildcat builds it; '' when the message has none in that key}
Procedure WCDays2Date(Days: LongInt; Var Y, M, D: Word);
  {days since 1-1-1900}


Implementation

Uses MKFile;


Function WCWordToKey(W: Word): String;
  Begin
  WCWordToKey := Chr(W Shr 8) + Chr(W And $FF);
  End;


Function WCKeyToWord(Const K: String): Word;
  Begin
  If Length(K) < 2 Then
    WCKeyToWord := 0
  Else
    WCKeyToWord := Ord(K[Length(K) - 1]) * 256 + Ord(K[Length(K)]);
  End;


Function Pack6Map(C: Byte): Byte;
  Begin
  If C > Ord('z') Then
    Pack6Map := 0
  Else If C > Ord('_') Then
    Begin
    If C >= Ord('a') Then
      Pack6Map := C - 64
    Else
      Pack6Map := 0;
    End
  Else If C < Ord('!') Then
    Pack6Map := 0
  Else
    Pack6Map := C - 32;
  End;


Function WCPack6BitKeyUC(Const S: String; Len: Byte): String;
  {NUMKEYS Pack6BitKeyUC: each character becomes 6 bits (a-z as A-Z, '!'..'_' 1..63, the rest 0), the bits fill bytes from the top, at most Len bytes, padded with zeros to Len}
  Var
    R: String;
    i: Integer;
    Acc: Word;
    NB: Integer;

  Begin
  R := '';
  Acc := 0;
  NB := 0;
  i := 1;
  While (i <= Length(S)) And (Length(R) < Len) Do
    Begin
    Acc := (Acc Shl 6) Or Pack6Map(Ord(S[i]));
    NB := NB + 6;
    While (NB >= 8) And (Length(R) < Len) Do
      Begin
      R := R + Chr((Acc Shr (NB - 8)) And $FF);
      NB := NB - 8;
      End;
    Acc := Acc And ((1 Shl NB) - 1);
    Inc(i);
    End;
  If (NB > 0) And (Length(R) < Len) Then
    R := R + Chr((Acc Shl (8 - NB)) And $FF);
  While Length(R) < Len Do
    R := R + #0;
  WCPack6BitKeyUC := R;
  End;


Function WCBuildKey(Var H: WCHeadType; KeyNr: Word): String;
  Begin
  WCBuildKey := '';
  Case KeyNr Of
    1: WCBuildKey := WCWordToKey(H.MsgNumber);
    2: WCBuildKey := WCPack6BitKeyUC(H.From, 19) + WCWordToKey(H.MsgNumber);
    3: WCBuildKey := WCPack6BitKeyUC(H.To_, 19) + WCWordToKey(H.MsgNumber);
    4: WCBuildKey := WCPack6BitKeyUC(H.Subject, 19) + WCWordToKey(H.MsgNumber);
    5: If ((H.MsgFlags And wcfReceived) = 0) And ((H.MsgFlags And wcfReceiveable) <> 0) Then
         WCBuildKey := WCPack6BitKeyUC(H.To_, 19) + WCWordToKey(H.MsgNumber);
    6: If (H.MsgFlags And wcfDeleted) <> 0 Then
         WCBuildKey := WCWordToKey(H.MsgNumber);
    End;
  End;


Procedure WCDays2Date(Days: LongInt; Var Y, M, D: Word);
  {the days of the Julian numbers of TpDate: 0 is 1-1-1900; the calendar of today (proleptic Gregorian)}
  Var
    Z, Era, DoE, YoE, DoY, MP, Yr: LongInt;

  Begin
  Z := Days - 25567 + 719468;                      {days from 1970-01-01 is Days - 25567}
  Era := Z Div 146097;
  DoE := Z - Era * 146097;
  YoE := (DoE - DoE Div 1460 + DoE Div 36524 - DoE Div 146096) Div 365;
  Yr := YoE + Era * 400;
  DoY := DoE - (365 * YoE + YoE Div 4 - YoE Div 100);
  MP := (5 * DoY + 2) Div 153;
  D := DoY - (153 * MP + 2) Div 5 + 1;
  If MP < 10 Then
    M := MP + 3
  Else
    M := MP - 9;
  If M <= 2 Then
    Inc(Yr);
  Y := Yr;
  End;


Function Two(N: Word): String;
  Begin
  If N < 10 Then
    Two := '0' + Chr(48 + N)
  Else
    Two := Chr(48 + (N Div 10) Mod 10) + Chr(48 + N Mod 10);
  End;


Constructor WCMsgObj.Init;
  Begin
  Inherited Init;
  New(WCInfo);
  FillChar(WCInfo^, SizeOf(WCInfo^), 0);
  WCInfo^.Rec := Nil;
  WCInfo^.Fb.BT := Nil;
  WCInfo^.Key4Len := 21;
  End;


Destructor WCMsgObj.Done;
  Begin
  If WCInfo^.Opened Then
    If CloseMsgBase = 0 Then;
  If WCInfo^.Rec <> Nil Then
    Dispose(WCInfo^.Rec);
  Dispose(WCInfo);
  Inherited Done;
  End;


Procedure WCMsgObj.SetMsgPath(MP: String);
  Begin
  WCInfo^.BasePath := MP;
  End;


Function WCMsgObj.MsgBaseExists: Boolean;
  Begin
  MsgBaseExists := (Length(WCInfo^.BasePath) > 0) And FileExist(WCInfo^.BasePath + '.dat') And FileExist(WCInfo^.BasePath + '.ix');
  End;


Function WCMsgObj.OpenMsgBase: Word;
  Var
    i: Word;
    St: WCStatusType;

  Begin
  WCInfo^.Error := 0;
  If Length(WCInfo^.BasePath) = 0 Then
    WCInfo^.Error := wcNoPath
  Else If Not MsgBaseExists Then
    WCInfo^.Error := wcNotFound;
  If (WCInfo^.Error = 0) And WCInfo^.Opened Then
    If CloseMsgBase <> 0 Then;
  If WCInfo^.Error = 0 Then
    Begin
    WCInfo^.Fb.Init(WCInfo^.BasePath);
    WCInfo^.Fb.OpenRead;
    If WCInfo^.Fb.BTError <> 0 Then
      Begin
      WCInfo^.BtError := WCInfo^.Fb.BTError;
      WCInfo^.Error := wcOpenError;
      WCInfo^.Fb.Done;
      End
    Else If (WCInfo^.Fb.GetNumKeys <> 6) Or (WCInfo^.Fb.GetRecLen <> 512) Or (WCInfo^.Fb.GetKeyLen(1) <> 2) Or (WCInfo^.Fb.GetKeyLen(2) <> 21) Or (WCInfo^.Fb.GetKeyLen(3) <> 21)
         Or (WCInfo^.Fb.GetKeyLen(5) <> 21) Or (WCInfo^.Fb.GetKeyLen(6) <> 2) Then
      Begin
      WCInfo^.Error := wcBadFormat;
      WCInfo^.Fb.Close;
      WCInfo^.Fb.Done;
      End
    Else
      Begin
      WCInfo^.Key4Len := WCInfo^.Fb.GetKeyLen(4);
      WCInfo^.Fb.GetRec(1, St);                       {the status record: read as a fixed record, never with the variable record calls}
      If (WCInfo^.Fb.BTError <> 0) Or (St.Len <> 12) Then
        Begin
        WCInfo^.Error := wcBadFormat;
        WCInfo^.Fb.Close;
        WCInfo^.Fb.Done;
        End
      Else
        Begin
        WCInfo^.Opened := True;
        If WCInfo^.Rec = Nil Then
          New(WCInfo^.Rec);
        WCInfo^.Found := False;
        WCInfo^.HdrLoaded := False;
        WCInfo^.TextLoaded := False;
        End;
      End;
    End;
  OpenMsgBase := WCInfo^.Error;
  End;


Function WCMsgObj.CloseMsgBase: Word;
  Begin
  If WCInfo^.Opened Then
    Begin
    WCInfo^.Fb.Close;
    WCInfo^.Fb.Done;
    WCInfo^.Opened := False;
    End;
  WCInfo^.Found := False;
  CloseMsgBase := 0;
  End;


Function WCMsgObj.CreateMsgBase(MaxMsg: Word; MaxDays: Word): Word;
  Begin
  WCInfo^.Error := wcReadOnly;
  CreateMsgBase := wcReadOnly;
  End;


Function WCMsgObj.LockMsgBase: Boolean;
  Begin
  LockMsgBase := True;
  End;


Function WCMsgObj.UnLockMsgBase: Boolean;
  Begin
  UnLockMsgBase := True;
  End;


{ ---- what changes the base: not in phase 1 ---- }

Procedure WCMsgObj.SetDest(Var Addr: AddrType);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetOrig(Var Addr: AddrType);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetFrom(Name: String);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetTo(Name: String);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetSubj(Str: String);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetCost(SCost: Word);
  Begin
  End;


Procedure WCMsgObj.SetRefer(SRefer: LongInt);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetSeeAlso(SAlso: LongInt);
  Begin
  End;


Procedure WCMsgObj.SetDate(SDate: String);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetTime(STime: String);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetLocal(LS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetRcvd(RS: Boolean);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetPriv(PS: Boolean);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetCrash(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetKillSent(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetSent(SS: Boolean);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetFAttach(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetReqRct(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetReqAud(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetRetRct(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.SetFileReq(SS: Boolean);
  Begin
  End;


Procedure WCMsgObj.DoChar(Ch: Char);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Function WCMsgObj.WriteMsg: Word;
  Begin
  WCInfo^.Error := wcReadOnly;
  WriteMsg := wcReadOnly;
  End;


Procedure WCMsgObj.StartNewMsg;
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetMailType(MT: MsgMailType);
  Begin
  End;


Procedure WCMsgObj.ReWriteHdr;
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.DeleteMsg;
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetEcho(ES: Boolean);
  Begin
  WCInfo^.Error := wcReadOnly;
  End;


Procedure WCMsgObj.SetLastRead(UNum: LongInt; LR: LongInt);
  Begin
  End;


Function WCMsgObj.GetLastRead(UNum: LongInt): LongInt;
  Begin
  GetLastRead := 0;
  End;


{ ---- seeking ---- }

Procedure WCMsgObj.SeekFirst(MsgNum: LongInt);
  Begin
  WCInfo^.Found := False;
  WCInfo^.HdrLoaded := False;
  WCInfo^.TextLoaded := False;
  If Not WCInfo^.Opened Then
    Exit;
  If MsgNum < 0 Then
    MsgNum := 0;
  If MsgNum > 65535 Then
    Exit;
  WCInfo^.CurKey := WCWordToKey(MsgNum);
  WCInfo^.Fb.SearchKey(1, WCInfo^.CurKey, WCInfo^.CurRef);
  If WCInfo^.Fb.BTError = 0 Then
    Begin
    WCInfo^.Found := True;
    WCInfo^.CurNum := WCKeyToWord(WCInfo^.CurKey);
    End;
  End;


Procedure WCMsgObj.SeekNext;
  Begin
  If (Not WCInfo^.Opened) Or (Not WCInfo^.Found) Then
    Begin
    WCInfo^.Found := False;
    Exit;
    End;
  WCInfo^.HdrLoaded := False;
  WCInfo^.TextLoaded := False;
  WCInfo^.Fb.NextKey(1, WCInfo^.CurKey, WCInfo^.CurRef);
  If WCInfo^.Fb.BTError = 0 Then
    WCInfo^.CurNum := WCKeyToWord(WCInfo^.CurKey)
  Else
    WCInfo^.Found := False;
  End;


Procedure WCMsgObj.SeekPrior;
  Begin
  If (Not WCInfo^.Opened) Or (Not WCInfo^.Found) Then
    Begin
    WCInfo^.Found := False;
    Exit;
    End;
  WCInfo^.HdrLoaded := False;
  WCInfo^.TextLoaded := False;
  WCInfo^.Fb.PrevKey(1, WCInfo^.CurKey, WCInfo^.CurRef);
  If WCInfo^.Fb.BTError = 0 Then
    WCInfo^.CurNum := WCKeyToWord(WCInfo^.CurKey)
  Else
    WCInfo^.Found := False;
  End;


Function WCMsgObj.SeekFound: Boolean;
  Begin
  SeekFound := WCInfo^.Found;
  End;


Function WCMsgObj.GetMsgLoc: LongInt;
  Begin
  GetMsgLoc := WCInfo^.CurNum;
  End;


Procedure WCMsgObj.SetMsgLoc(ML: LongInt);
  Begin
  SeekFirst(ML);
  If WCInfo^.Found And (WCInfo^.CurNum <> ML) Then
    WCInfo^.Found := False;
  If WCInfo^.Found Then
    MsgStartUp;
  End;


{ ---- the current message ---- }

Procedure WCMsgObj.MsgStartUp;
  Var
    Len: Word;

  Begin
  WCInfo^.HdrLoaded := False;
  WCInfo^.TextLoaded := False;
  WCInfo^.TxtPos := 0;
  If Not (WCInfo^.Opened And WCInfo^.Found) Then
    Exit;
  FillChar(WCInfo^.Hdr, SizeOf(WCInfo^.Hdr), 0);
  Len := WCHeadSize;
  WCInfo^.Fb.GetVarRecPart(WCInfo^.CurRef, WCInfo^.Hdr, Len);
  WCInfo^.HdrLoaded := (WCInfo^.Fb.BTError = 0) And (Len = WCHeadSize);
  End;


Procedure LoadText(Var M: WCMsgObj);
  Var
    Len: Word;
    Avail: Word;

  Begin
  If M.WCInfo^.TextLoaded Then
    Exit;
  M.WCInfo^.TextLoaded := True;
  M.WCInfo^.TextLen := 0;
  M.WCInfo^.TxtPos := 0;
  If Not (M.WCInfo^.Opened And M.WCInfo^.Found) Then
    Exit;
  Len := WCHeadSize + WCMaxText + 1;
  M.WCInfo^.Fb.GetVarRecPart(M.WCInfo^.CurRef, M.WCInfo^.Rec^, Len);
  If (M.WCInfo^.Fb.BTError <> 0) Or (Len < WCHeadSize) Then
    Exit;
  Avail := Len - WCHeadSize;
  M.WCInfo^.TextLen := M.WCInfo^.Rec^.Hdr.MsgBytes;
  If M.WCInfo^.TextLen > Avail Then
    M.WCInfo^.TextLen := Avail;
  If M.WCInfo^.TextLen > WCMaxText Then
    M.WCInfo^.TextLen := WCMaxText;
  End;


Procedure WCMsgObj.MsgTxtStartUp;
  Begin
  WCInfo^.TextLoaded := False;
  LoadText(Self);
  WCInfo^.TxtPos := 0;
  End;


Function WCMsgObj.GetChar: Char;
  Begin
  LoadText(Self);
  If WCInfo^.TxtPos < WCInfo^.TextLen Then
    Begin
    GetChar := Chr(WCInfo^.Rec^.Text[WCInfo^.TxtPos]);
    Inc(WCInfo^.TxtPos);
    End
  Else
    GetChar := #0;
  End;


Function WCMsgObj.EOM: Boolean;
  Begin
  LoadText(Self);
  If WCInfo^.TxtPos >= WCInfo^.TextLen Then
    EOM := True
  Else
    EOM := WCInfo^.Rec^.Text[WCInfo^.TxtPos] = 26;       {the Ctrl-Z that ends the text}
  End;


Function WCMsgObj.GetTxtPos: LongInt;
  Begin
  GetTxtPos := WCInfo^.TxtPos;
  End;


Procedure WCMsgObj.SetTxtPos(TP: LongInt);
  Begin
  WCInfo^.TxtPos := TP;
  End;


Function WCMsgObj.GetFrom: String;
  Begin
  If WCInfo^.HdrLoaded Then
    GetFrom := WCInfo^.Hdr.From
  Else
    GetFrom := '';
  End;


Function WCMsgObj.GetTo: String;
  Begin
  If WCInfo^.HdrLoaded Then
    GetTo := WCInfo^.Hdr.To_
  Else
    GetTo := '';
  End;


Function WCMsgObj.GetSubj: String;
  Begin
  If WCInfo^.HdrLoaded Then
    GetSubj := WCInfo^.Hdr.Subject
  Else
    GetSubj := '';
  End;


Function WCMsgObj.GetCost: Word;
  Begin
  GetCost := 0;
  End;


Function WCMsgObj.GetDate: String;
  Var
    Y, M, D: Word;

  Begin
  If Not WCInfo^.HdrLoaded Then
    Begin
    GetDate := '';
    Exit;
    End;
  WCDays2Date(WCInfo^.Hdr.DateD, Y, M, D);
  GetDate := Two(M) + '-' + Two(D) + '-' + Two(Y Mod 100);
  End;


Function WCMsgObj.GetTime: String;
  Begin
  If Not WCInfo^.HdrLoaded Then
    Begin
    GetTime := '';
    Exit;
    End;
  GetTime := Two((WCInfo^.Hdr.DateT Div 3600) Mod 24) + ':' + Two((WCInfo^.Hdr.DateT Div 60) Mod 60);
  End;


Function WCMsgObj.GetRefer: LongInt;
  Begin
  GetRefer := 0;                           {ThreadRef / Reference: not known yet}
  End;


Function WCMsgObj.GetSeeAlso: LongInt;
  Begin
  GetSeeAlso := 0;
  End;


Function WCMsgObj.GetMsgNum: LongInt;
  Begin
  GetMsgNum := WCInfo^.CurNum;
  End;


Procedure WCMsgObj.GetOrig(Var Addr: AddrType);
  Begin
  FillChar(Addr, SizeOf(Addr), 0);
  End;


Procedure WCMsgObj.GetDest(Var Addr: AddrType);
  Begin
  FillChar(Addr, SizeOf(Addr), 0);
  End;


Function WCMsgObj.IsLocal: Boolean;
  Begin
  IsLocal := True;
  End;


Function WCMsgObj.IsCrash: Boolean;
  Begin
  IsCrash := False;
  End;


Function WCMsgObj.IsKillSent: Boolean;
  Begin
  IsKillSent := False;
  End;


Function WCMsgObj.IsSent: Boolean;
  Begin
  IsSent := False;
  End;


Function WCMsgObj.IsFAttach: Boolean;
  Begin
  IsFAttach := WCInfo^.HdrLoaded And (WCInfo^.Hdr.AttachFileName <> '');
  End;


Function WCMsgObj.IsReqRct: Boolean;
  Begin
  IsReqRct := WCInfo^.HdrLoaded And ((WCInfo^.Hdr.MsgFlags And wcfReceipt) <> 0);
  End;


Function WCMsgObj.IsReqAud: Boolean;
  Begin
  IsReqAud := False;
  End;


Function WCMsgObj.IsRetRct: Boolean;
  Begin
  IsRetRct := False;
  End;


Function WCMsgObj.IsFileReq: Boolean;
  Begin
  IsFileReq := False;
  End;


Function WCMsgObj.IsRcvd: Boolean;
  Begin
  IsRcvd := WCInfo^.HdrLoaded And ((WCInfo^.Hdr.MsgFlags And wcfReceived) <> 0);
  End;


Function WCMsgObj.IsPriv: Boolean;
  Begin
  IsPriv := WCInfo^.HdrLoaded And ((WCInfo^.Hdr.MsgFlags And wcfPrivate) <> 0);
  End;


Function WCMsgObj.IsDeleted: Boolean;
  Begin
  IsDeleted := WCInfo^.HdrLoaded And ((WCInfo^.Hdr.MsgFlags And wcfDeleted) <> 0);
  End;


Function WCMsgObj.IsEchoed: Boolean;
  Begin
  IsEchoed := WCInfo^.HdrLoaded And ((WCInfo^.Hdr.MsgFlags And wcfEchoFlag) <> 0);
  End;


{ ---- your mail: key 3, the packed name of the addressee and the number ---- }

Procedure FindYours(Var M: WCMsgObj; First: Boolean);
  {the next key of key 3 that starts with the packed name of the stage; the stages are the name and the handle}
  Var
    P: String;
    Done: Boolean;

  Begin
  M.WCInfo^.YFound := False;
  Done := False;
  While (Not Done) And (M.WCInfo^.YStage <= 2) Do
    Begin
    If M.WCInfo^.YNames[M.WCInfo^.YStage] = '' Then
      Begin
      Inc(M.WCInfo^.YStage);
      First := True;
      Continue;
      End;
    P := M.WCInfo^.YNames[M.WCInfo^.YStage];
    If First Then
      Begin
      M.WCInfo^.YKey := P + WCWordToKey(0);
      M.WCInfo^.Fb.SearchKey(3, M.WCInfo^.YKey, M.WCInfo^.YRef);
      End
    Else
      M.WCInfo^.Fb.NextKey(3, M.WCInfo^.YKey, M.WCInfo^.YRef);
    If (M.WCInfo^.Fb.BTError = 0) And (Copy(M.WCInfo^.YKey, 1, 19) = P) Then
      Begin
      M.WCInfo^.YFound := True;
      M.WCInfo^.CurRef := M.WCInfo^.YRef;
      M.WCInfo^.CurNum := WCKeyToWord(M.WCInfo^.YKey);
      M.WCInfo^.CurKey := WCWordToKey(M.WCInfo^.CurNum);
      M.WCInfo^.Found := True;
      M.WCInfo^.HdrLoaded := False;
      M.WCInfo^.TextLoaded := False;
      Done := True;
      End
    Else
      Begin
      Inc(M.WCInfo^.YStage);                           {no more for this name: the handle}
      First := True;
      End;
    End;
  End;


Procedure WCMsgObj.YoursFirst(Name: String; Handle: String);
  Begin
  WCInfo^.YFound := False;
  If Not WCInfo^.Opened Then
    Exit;
  WCInfo^.YNames[1] := WCPack6BitKeyUC(Name, 19);
  If Name = '' Then
    WCInfo^.YNames[1] := '';
  If (Handle = '') Or (WCPack6BitKeyUC(Handle, 19) = WCInfo^.YNames[1]) Then
    WCInfo^.YNames[2] := ''
  Else
    WCInfo^.YNames[2] := WCPack6BitKeyUC(Handle, 19);
  WCInfo^.YStage := 1;
  FindYours(Self, True);
  End;


Procedure WCMsgObj.YoursNext;
  Begin
  If WCInfo^.YFound Then
    FindYours(Self, False);
  End;


Function WCMsgObj.YoursFound: Boolean;
  Begin
  YoursFound := WCInfo^.YFound;
  End;


{ ---- the numbers ---- }

Function WCMsgObj.GetHighMsgNum: LongInt;
  Var
    St: WCStatusType;
    K: String;
    Ref: LongInt;
    H: LongInt;

  Begin
  GetHighMsgNum := 0;
  If Not WCInfo^.Opened Then
    Exit;
  H := 0;
  WCInfo^.Fb.GetRec(1, St);
  If WCInfo^.Fb.BTError = 0 Then
    H := St.HighMsg;
  K := '';
  WCInfo^.Fb.LastKey(1, K, Ref);
  If (WCInfo^.Fb.BTError = 0) And (WCKeyToWord(K) > H) Then
    H := WCKeyToWord(K);
  GetHighMsgNum := H;
  End;


Function WCMsgObj.GetHighActiveMsgNum: LongInt;
  Var
    K: String;
    Ref: LongInt;
    Len: Word;
    H: WCHeadType;
    Steps: Word;

  Begin
  GetHighActiveMsgNum := 0;
  If Not WCInfo^.Opened Then
    Exit;
  K := '';
  WCInfo^.Fb.LastKey(1, K, Ref);
  Steps := 0;
  While (WCInfo^.Fb.BTError = 0) And (Steps < 5000) Do
    Begin
    Len := WCHeadSize;
    WCInfo^.Fb.GetVarRecPart(Ref, H, Len);
    If (WCInfo^.Fb.BTError = 0) And ((H.MsgFlags And wcfDeleted) = 0) Then
      Begin
      GetHighActiveMsgNum := WCKeyToWord(K);
      Exit;
      End;
    WCInfo^.Fb.PrevKey(1, K, Ref);
    Inc(Steps);
    End;
  End;


Function WCMsgObj.NumberOfMsgs: LongInt;
  Begin
  NumberOfMsgs := 0;
  If Not WCInfo^.Opened Then
    Exit;
  NumberOfMsgs := WCInfo^.Fb.GetKeyCount(1) - WCInfo^.Fb.GetKeyCount(6);
  End;


End.
