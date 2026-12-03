# Key lifecycle tests

CTest supplies both CLIs, the public fixture private key and a scratch directory. The script checks protected DACLs, interrupts key generation and signing, checks redaction using markers, and exercises concurrent edits and co-signers. All changes are to disposable files and named kernel events.

The private-key check reads the key file's security descriptor through the Windows API (`GetNamedSecurityInfoW`), not through PowerShell's `Get-Acl`: on GitHub's runner the CTest step starts from PowerShell 7, whose module path a Windows PowerShell child can inherit and fail to load `Get-Acl` from, and the check there exited 1 without saying why. It requires the token user as the owner, a protected DACL and exactly one explicit Allow entry for that user. When it does not hold, the assertion prints the owner's SID, the protected flag and every entry's type, flags, mask and SID (nothing secret).
