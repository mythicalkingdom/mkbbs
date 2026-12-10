{ SPDX-License-Identifier: GPL-3.0-or-later }
Unit MKPwd;          {Hashed passwords: SHA-256, HMAC, PBKDF2 and the hash block of the ExtUsers.Bbs record}

{$I MKB.Def}

{
     A user's password is normally the Pwd field of Users.Bbs (plain text, as in the DOS days).  A password can be kept as a
     hash instead: the Pwd field then holds "*" and the PwHash block at the end of the user's ExtUsers.Bbs record (Struct.MK:
     PwHashType) holds a salted PBKDF2-HMAC-SHA256 hash.  Only MK configurations (MK, MK JSON) do this; the other BBS
     formats have no place for it.

       PwdHashSet     makes the hash of a password (a new salt every time) and fills the block
       PwdHashCheck   is this the password?  Typed exactly as it was set.  A block with phUpper (made by the conversion of an
                      old plain password, which was compared in upper case) also takes the typed password in upper case
       PwdHashIsSet   the block holds a hash
       PwdHashClear   the block is empty again (Algo 0)
       PwdNeedsRehash the hash was made with fewer iterations than PwdIterations is now

     The check is made in constant time and fails closed: an unknown version or algorithm never matches.

     ExtUsersFormat looks at the size of extusers.bbs: this version has a longer record than the DOS one (the hash block and
     128 bytes for the future), and a file of the old size must be expanded first (mkpwconv -x).
}


Interface


Uses MKRCfgMK, MKSha256;


Const
  pmPlain = 0;                           {passwords stay as they are (the default)}
  pmHashNew = 1;                         {a new or changed password is stored as a hash}
  pmConvert = 2;                         {as pmHashNew, and a plain password is converted when its owner logs in}
  PwdMaxPlain = 15;                      {longest plain password (the Pwd field of Users.Bbs)}
  PwdMaxHashed = 50;

Var
  PwdMode: Byte;                         {pmPlain, pmHashNew or pmConvert: MK configurations only}
  PwdIterations: LongInt;                {iterations for a new hash (default 20000)}
  ExtUsersBad: Boolean;                  {set when extusers.bbs was left alone because it has the old record size}


Function  RandomBytes(Var Buf; N: Word): Boolean;      {from the system's random source; False when there is none}

Function  PwdHashSet(Var H: PwHashType; Const Typed: String; Upper: Boolean): Boolean;
Function  PwdHashCheck(Const H: PwHashType; Const Typed: String): Boolean;
Function  PwdHashIsSet(Const H: PwHashType): Boolean;
Procedure PwdHashClear(Var H: PwHashType);
Function  PwdNeedsRehash(Const H: PwHashType): Boolean;
Function  PwdNow: LongInt;                             {seconds since 1970 (UTC)}
Function  PwdHashSetKeep(Var H: PwHashType; Const Typed: String; Upper: Boolean): Boolean;
  {as PwdHashSet, but the state of the block (when the password was set, the failures, the lock) stays: for a hash that is renewed or converted, not for a new password}
Procedure PwdStateNew(Var H: PwHashType);
  {a password was set: the state starts again (set now, no failures, no lock)}

Procedure PwdModeFromConfig;                           {PwdMode := what the configuration says (always plain for RA, QuickBBS, SuperBBS)}
Function  ExtUsersFormat(FileName: String): Integer;   {0 fine (or no file), 1 DOS size (expand it), 2 a size that fits neither}
Function  ExtUsersOldSize: Word;                       {the size of the old record}
Function  ExtUsersNewSize: Word;



Implementation


Uses MKPlat, MKString, MKFile, MKCfgAbs;


Const

  HashVersion = 1;
  AlgoPbkdf2Sha256 = 1;


Type
  ByteArr = Array[0..65534] Of Byte;
  ByteArrPtr = ^ByteArr;


Function RandomBytes(Var Buf; N: Word): Boolean;
  Var
    F: File;
    Got: Word;

  Begin
  RandomBytes := False;
  mfAssign(F, '/dev/urandom');
  FileMode := 0;
  mfReset(F, 1);
  If IoResult <> 0 Then
    Exit;
  BlockRead(F, Buf, N, Got);
  If IoResult = 0 Then
    RandomBytes := (Got = N);
  Close(F);
  If IoResult <> 0 Then;
  End;


Function SameBytes(Const A, B; N: Word): Boolean;   {constant time}
  Var
    PA, PB: ByteArrPtr;
    D: Byte;
    i: Word;

  Begin
  PA := @A;
  PB := @B;
  D := 0;
  For i := 0 To N - 1 Do
    D := D Or (PA^[i] Xor PB^[i]);
  SameBytes := (D = 0);
  End;


Function PwdHashIsSet(Const H: PwHashType): Boolean;
  Begin
  PwdHashIsSet := (H.Algo <> 0);
  End;


Procedure PwdHashClear(Var H: PwHashType);
  Begin
  FillChar(H, SizeOf(H), 0);
  End;


Function PwdHashSet(Var H: PwHashType; Const Typed: String; Upper: Boolean): Boolean;
  Var
    Salt: Array[1..16] Of Byte;
    D: Sha256Digest;
    P: String;

  Begin
  PwdHashSet := False;
  If Not RandomBytes(Salt, 16) Then
    Exit;
  If Upper Then
    P := MKString.Upper(Typed)
  Else
    P := Typed;
  If PwdIterations < 1 Then
    PwdIterations := 20000;
  Pbkdf2Sha256(@P[1], Length(P), @Salt, 16, PwdIterations, D);
  PwdHashClear(H);
  H.Version := HashVersion;
  H.Algo := AlgoPbkdf2Sha256;
  If Upper Then
    H.Flags := phUpper;
  H.Iter := PwdIterations;
  Move(Salt, H.Salt, 16);
  Move(D, H.Hash, 32);
  FillChar(D, 32, 0);
  FillChar(P, SizeOf(P), 0);
  PwdStateNew(H);
  PwdHashSet := True;
  End;


Function PwdNow: LongInt;
  Begin
  PwdNow := MKUnixTime;
  End;


Procedure PwdStateNew(Var H: PwHashType);
  Begin
  FillChar(H.State, SizeOf(H.State), 0);
  H.State.Changed := PwdNow;
  End;


Function PwdHashSetKeep(Var H: PwHashType; Const Typed: String; Upper: Boolean): Boolean;
  Var
    N: PwHashType;

  Begin
  PwdHashSetKeep := False;
  If PwdHashSet(N, Typed, Upper) Then
    Begin
    N.State := H.State;
    H := N;
    PwdHashSetKeep := True;
    End;
  End;


Function TryHash(Const H: PwHashType; Var P: String): Boolean;
  Var
    D: Sha256Digest;

  Begin
  Pbkdf2Sha256(@P[1], Length(P), @H.Salt, 16, H.Iter, D);
  TryHash := SameBytes(D, H.Hash, 32);
  FillChar(D, 32, 0);
  End;


Function PwdHashCheck(Const H: PwHashType; Const Typed: String): Boolean;
  Var
    P: String;
    Ok: Boolean;

  Begin
  PwdHashCheck := False;
  If (H.Version <> HashVersion) Or (H.Algo <> AlgoPbkdf2Sha256) Then
    Exit;
  If (H.Iter < 1) Or (H.Iter > 10000000) Then
    Exit;
  P := Typed;
  Ok := TryHash(H, P);
  If (Not Ok) And ((H.Flags And phUpper) <> 0) Then
    Begin
    P := MKString.Upper(Typed);
    Ok := TryHash(H, P);
    End;
  FillChar(P, SizeOf(P), 0);
  PwdHashCheck := Ok;
  End;


Function PwdNeedsRehash(Const H: PwHashType): Boolean;
  Begin
  PwdNeedsRehash := PwdHashIsSet(H) And (H.Iter < PwdIterations);
  End;


Procedure PwdModeFromConfig;
  Begin
  PwdMode := pmPlain;
  If Config <> Nil Then
    PwdMode := Config^.GetPwdMode;
  If PwdMode > pmConvert Then
    PwdMode := pmPlain;
  End;


Function ExtUsersOldSize: Word;
  Begin
  ExtUsersOldSize := SizeOf(ExtUserBaseType);
  End;


Function ExtUsersNewSize: Word;
  Begin
  ExtUsersNewSize := SizeOf(ExtUserType);
  End;


Function ExtUsersFormat(FileName: String): Integer;
  Var
    Sz: LongInt;

  Begin
  ExtUsersFormat := 0;
  If Not FileExist(FileName) Then
    Exit;
  Sz := SizeFile(FileName);
  If (Sz Mod SizeOf(ExtUserType)) = 0 Then
    ExtUsersFormat := 0
  Else If (Sz Mod SizeOf(ExtUserBaseType)) = 0 Then
    ExtUsersFormat := 1
  Else
    ExtUsersFormat := 2;
  End;


Begin
PwdIterations := 20000;
PwdMode := pmPlain;
End.
