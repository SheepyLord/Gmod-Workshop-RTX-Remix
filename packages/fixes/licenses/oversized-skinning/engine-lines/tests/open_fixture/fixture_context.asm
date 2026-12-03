; SPDX-License-Identifier: GPL-2.0-only
; Synthetic GetRenderContext implementations. The test TLS getter returns a
; fixture context. The instructions model the two ABI witnesses checked by Water.
EXTERN FixtureTlsGet:PROC
EXTERN FixtureTlsSet:PROC
.data
fixtureKey QWORD 0
readTls QWORD FixtureTlsGet
writeTls QWORD FixtureTlsSet
.code
ContextX PROC
    db 040h
    push rbx
    sub rsp,20h
    mov rbx,rcx
    lea rcx,fixtureKey
    call qword ptr [readTls]
    test rax,rax
    jnz short xDone
    lea rdx,[rbx+24c0h]
    lea rcx,fixtureKey
    call qword ptr [writeTls]
    lea rax,[rbx+24c0h]
xDone:
    add rsp,20h
    pop rbx
    ret
ContextX ENDP
ContextClassic PROC
    mov [rsp+8],rbx
    push rdi
    sub rsp,20h
    mov rbx,rcx
    add rcx,24c8h
    call qword ptr [readTls]
    test rax,rax
    jnz short cDone
    lea rdx,[rbx+24d0h]
    lea rcx,[rbx+24c8h]
    call qword ptr [writeTls]
    lea rax,[rbx+24d0h]
cDone:
    mov rbx,[rsp+30h]
    add rsp,20h
    pop rdi
    ret
ContextClassic ENDP
ImmediateQueue PROC
    xor eax,eax
    ret
ImmediateQueue ENDP
END
