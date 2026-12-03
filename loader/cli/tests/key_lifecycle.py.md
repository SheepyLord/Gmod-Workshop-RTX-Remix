# Key lifecycle tests

CTest supplies both CLIs, the public fixture private key and a scratch directory. The script checks protected DACLs, interrupts key generation and signing, checks redaction using markers, and exercises concurrent edits and co-signers. All changes are to disposable files and named kernel events.
