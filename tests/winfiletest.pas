{ SPDX-License-Identifier: GPL-3.0-or-later }
Program WinFileTest;
{ The low-level file calls of MKFile (mfFp...), as they behave in the folder given on the command line.  Built for Linux and for Windows (under wine);
  the same results are expected on both, except the ones marked as Windows only. }

{$MODE OBJFPC}
{$H-}

Uses MKFile, SysUtils{$IFDEF UNIX}, BaseUnix{$ENDIF};

Var
  Fails: Integer = 0;
  Dir: String;

Procedure Check(Ok: Boolean; Const What: String);
  Begin
  If Ok Then
    WriteLn('ok   ', What)
  Else
    Begin
    WriteLn('FAIL ', What);
    Inc(Fails);
    End;
  End;


Var
  St: Stat;
  Fd: LongInt;
  F: Text;
  S: String;
  UT: TUtimBuf;

Begin
If ParamCount < 1 Then
  Halt(2);
Dir := ParamStr(1);
If Dir[Length(Dir)] <> DirectorySeparator Then
  Dir := Dir + DirectorySeparator;
mfFpUnlink(Dir + 'a.txt');
mfFpUnlink(Dir + 'b.txt');
mfFpRmDir(Dir + 'sub');

Check(mfFpMkDir(Dir + 'sub', &755) = 0, 'mkdir');
Check(mfFpMkDir(Dir + 'sub', &755) <> 0, 'mkdir of a folder that exists fails');
Check((mfFpStat(Dir + 'sub', St) = 0) And fpS_ISDIR(St.st_mode), 'stat of a folder: a folder');
Check(mfFpRmDir(Dir + 'sub') = 0, 'rmdir');
Check(mfFpStat(Dir + 'sub', St) <> 0, 'stat of a folder that is gone fails');

Fd := mfFpOpen(Dir + 'a.txt', O_WRONLY Or O_CREAT Or O_EXCL, &640);
Check(Fd >= 0, 'open with create and exclusive');
Check(mfFpOpen(Dir + 'a.txt', O_WRONLY Or O_CREAT Or O_EXCL, &640) < 0, 'exclusive create of a file that exists fails');
Check(mfFpOpen(Dir + 'nope.txt', O_RDONLY) < 0, 'open of a file that is not there fails');
FileClose(Fd);

mfAssign(F, Dir + 'a.txt');
mfRewrite(F);
WriteLn(F, 'hello');
Close(F);
Check((mfFpStat(Dir + 'a.txt', St) = 0) And (St.st_size >= 6) And (St.st_size <= 7) And Not fpS_ISDIR(St.st_mode), 'stat of a file: size, not a folder');
Check((St.st_mtime > 1700000000) And (St.st_mtime < 4000000000), 'stat: modification time is a plausible Unix time');
Check(mfFpAccess(Dir + 'a.txt', F_OK) = 0, 'access: exists');
Check(mfFpAccess(Dir + 'a.txt', W_OK) = 0, 'access: writable');
Check(mfFpAccess(Dir + 'nope.txt', F_OK) <> 0, 'access: not there');

Check(mfFpRename(Dir + 'a.txt', Dir + 'b.txt') = 0, 'rename');
Check(mfFpAccess(Dir + 'a.txt', F_OK) <> 0, 'rename: the old name is gone');
mfAssign(F, Dir + 'a.txt');
mfRewrite(F);
WriteLn(F, 'second');
Close(F);
Check(mfFpRename(Dir + 'a.txt', Dir + 'b.txt') = 0, 'rename over a file that exists replaces it');
mfAssign(F, Dir + 'b.txt');
mfReset(F);
ReadLn(F, S);
Close(F);
Check(S = 'second', 'rename over: the new content is there');

Fd := mfFpOpen(Dir + 'b.txt', O_WRONLY Or O_APPEND);
Check(Fd >= 0, 'open for append');
FileClose(Fd);
UT.actime := 1700000000;
UT.modtime := 1700000000;
Check(mfFpUtime(Dir + 'b.txt', @UT) = 0, 'utime');
Check((mfFpStat(Dir + 'b.txt', St) = 0) And (St.st_mtime = 1700000000), 'stat after utime: the time that was set');
Check(mfFpUnlink(Dir + 'b.txt') = 0, 'unlink');
Check(mfFpUnlink(Dir + 'b.txt') <> 0, 'unlink of a file that is gone fails');
WriteLn('failures: ', Fails);
If Fails > 0 Then
  Halt(1);
End.
