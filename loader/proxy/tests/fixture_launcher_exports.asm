; CMake exports one of these entries as LauncherMain. The real work is in fixture_launcher.cpp.
option casemap:none
EXTERN FixtureLauncherMain:PROC
IFDEF NL_TEST_EXTERNAL_JUMP
EXTERN __imp_FixtureVanillaMain:QWORD
ENDIF

.const
ALIGN 8
body_slot  QWORD FixtureLauncherMain
chain_slot QWORD FixtureDirectJump

.code
PUBLIC FixtureDirectJump
FixtureDirectJump PROC
  jmp FixtureLauncherMain              ; E9 rel32
FixtureDirectJump ENDP

PUBLIC FixtureIndirectJump
FixtureIndirectJump PROC
  jmp QWORD PTR [body_slot]            ; FF 25 disp32
FixtureIndirectJump ENDP

PUBLIC FixtureChainedJump
FixtureChainedJump PROC
  jmp QWORD PTR [chain_slot]           ; FF 25 to the E9 above
FixtureChainedJump ENDP

; Two independent unwind entries with no padding between them. The first has only six bytes.
PUBLIC FixtureShortMain
FixtureShortMain PROC FRAME
  .endprolog
  nop                                  ; the export begins with ordinary code
  jmp FixtureLauncherMain
FixtureShortMain ENDP
FixtureNextMain PROC FRAME
  sub rsp, 28h
  .allocstack 28h
  .endprolog
  call FixtureLauncherMain
  add rsp, 28h
  ret
FixtureNextMain ENDP

IFDEF NL_TEST_EXTERNAL_JUMP
PUBLIC FixtureExternalJump
FixtureExternalJump PROC
  jmp QWORD PTR [__imp_FixtureVanillaMain]
FixtureExternalJump ENDP
ENDIF
END
