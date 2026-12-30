; Code that the material switch knows byte for byte, for its stand-ins (fake_source.cpp).
; materialsystem.dll: BeginFrame up to its question to IsInFrame, ReloadTextures, and ReloadMaterials up to its call that
; ends threaded rendering, as the game has them; the rest is the stand-in's own. NL_FAKE_EXTENDED: the x86-64 branch's
; forms, with four more slots before each.
; engine.dll (NL_FAKE_ENGINE): the choice of HDR for a map, with the game's three questions in the game's form, and the
; two functions that compute the light of static props again.
; shaderapidx9.dll (NL_FAKE_API): the comparison of shader constants, patched by the loader to say that none changed,
; and the place that reads how the fog's colour is meant.
; client.dll (NL_FAKE_CLIENT): the count of the screen effects' materials, for one material.
IFDEF NL_FAKE_ENGINE
EXTERN nl_first_prop:QWORD
EXTERN nl_world:QWORD
EXTERN nl_compute_light:PROC
.code
ALIGN 16
nl_choose_hdr PROC FRAME               ; bool (void* config, bool the map has HDR light)
    push rbx
    .pushreg rbx
    push rdi
    .pushreg rdi
    sub rsp, 28h
    .allocstack 28h
    .endprolog
    mov rbx, rcx
    xor edi, edi
    test dl, dl
    je decided
    mov rcx, rbx
    mov rax, qword ptr [rcx]
    call qword ptr [rax+100h]          ; GetDXSupportLevel() >= 90
    cmp eax, 5Ah
    jl decided
    mov dil, 1
decided:
    mov rcx, rbx
    mov rax, qword ptr [rcx]
    call qword ptr [rax+228h]          ; GetHDREnabled()
    cmp al, dil
    je done
    mov rcx, rbx
    movzx edx, dil
    mov rax, qword ptr [rcx]
    call qword ptr [rax+230h]          ; SetHDREnabled()
done:
    movzx eax, dil
    add rsp, 28h
    pop rdi
    pop rbx
    ret
nl_choose_hdr ENDP

ALIGN 16
nl_invalidate_light PROC               ; every prop of the list: forget its light, and compute it
    db 40h
    push rbx
    sub rsp, 20h
    mov rbx, qword ptr [nl_first_prop]
    test rbx, rbx
    je finished
    mov qword ptr [rsp+30h], rdi
    db 33h, 0FFh                       ; xor edi, edi, as the game's compiler writes it
    db 0Fh, 1Fh, 80h, 0, 0, 0, 0
another:
    and dword ptr [rbx+1E8h], 0FFFFFFFBh
    db 33h, 0D2h                       ; xor edx, edx
    db 48h, 8Bh, 0CBh                  ; mov rcx, rbx
    mov dword ptr [rbx+220h], edi
    lea r8d, [rdx+1]
    call nl_compute_light
    mov rbx, qword ptr [rbx+218h]
    test rbx, rbx
    jne another
    mov rdi, qword ptr [rsp+30h]
finished:
    add rsp, 20h
    pop rbx
    ret
nl_invalidate_light ENDP

ALIGN 16
nl_restore_prop_colours PROC           ; the model renderer's function up to its first call
    db 40h
    push rsi
    sub rsp, 20h
    cmp qword ptr [nl_world], 0
    db 48h, 8Bh, 0F1h                  ; mov rsi, rcx
    db 74h, 6Fh                        ; je the end
    mov qword ptr [rsp+30h], rbx
    mov qword ptr [rsp+38h], rbp
    call nl_invalidate_light
    mov rbx, qword ptr [rsp+30h]
    mov rbp, qword ptr [rsp+38h]
    add rsp, 20h
    pop rsi
    ret
nl_restore_prop_colours ENDP

ELSEIFDEF NL_FAKE_API
.code
ALIGN 16
nl_compare_constants PROC              ; never called
    db 31h, 0c0h, 0c3h, 08h, 4ch, 8bh, 0dah, 4ch, 8bh, 0d1h, 33h, 0d2h, 45h, 85h, 0c0h, 74h
    db 4ch, 48h, 89h, 1ch, 24h, 49h, 8bh, 0dbh, 48h, 2bh, 0d9h, 0fh, 1fh, 44h, 00h, 00h
    ret
nl_compare_constants ENDP

; Where the fog's colour is set: the byte at 5BFh of the hardware configuration, tested twice, then GetHDRType(). It asks
; that once more, for the exposure, and the stand-in returns the answer.
ALIGN 16
nl_set_fog PROC FRAME                  ; int (void* config)
    push rbx
    .pushreg rbx
    sub rsp, 20h
    .allocstack 20h
    .endprolog
    mov rbx, rcx
    db 0fh, 0b6h, 81h, 0bfh, 05h, 00h, 00h
    db 0a8h, 20h, 75h, 28h, 80h, 0bch, 24h, 0a0h, 00h, 00h, 00h, 00h, 74h, 19h, 0a8h, 10h, 75h, 1ah
    db 48h, 8bh, 01h, 0ffh, 90h, 0b0h, 01h, 00h, 00h
    db 17 dup (90h)                    ; the three jumps end in here or after it
    mov rcx, rbx
    mov rax, qword ptr [rcx]
    call qword ptr [rax+1b0h]
    add rsp, 20h
    pop rbx
    ret
nl_set_fog ENDP

; Whether the fixed pipeline draws the fog. The device's level is at 4F8h of the hardware configuration.
ALIGN 16
nl_switch_fog PROC FRAME               ; bool (void* config, int mode)
    push rbx
    .pushreg rbx
    sub rsp, 20h
    .allocstack 20h
    .endprolog
    mov r9, rcx
    xor ebx, ebx
    test edx, edx
    je done                            ; the map has no fog
    db 41h, 83h, 0b9h, 0f8h, 04h, 00h, 00h, 5ah
    setl bl
    db 41h, 83h, 0b9h, 0f8h, 04h, 00h, 00h, 5ah
    jl done
    mov rax, qword ptr [r9]
    mov rcx, r9
    call qword ptr [rax+1c0h]          ; SupportsPixelShaders_2_b()
    test al, al
    sete bl
done:
    movzx eax, bl
    add rsp, 20h
    pop rbx
    ret
nl_switch_fog ENDP

; Whether a mesh has every field that a material reads, and enough bone weights. A stand-in with the game's own steps
; at both places, for a mesh with one set of texture coordinates.
EXTERN nl_drawing:QWORD
ALIGN 16
nl_compare_fields PROC FRAME           ; bool (unsigned __int64 mesh, unsigned __int64 material)
    push rbx
    .pushreg rbx
    sub rsp, 60h
    .allocstack 60h
    .endprolog
    mov qword ptr [rsp+80h], rcx
    mov r10, rdx
    mov rdx, rcx
    mov rbx, rcx
    not rbx
    and rbx, r10                       ; what the mesh does not have
    db 48h, 8bh, 0cah, 49h, 8bh, 0c2h, 48h, 0c1h, 0e9h, 11h, 48h, 0c1h, 0e8h, 11h, 83h, 0e1h, 07h, 83h, 0e0h, 07h
    db 3ah, 0c8h, 0fh, 82h
    dd (missing - $) - 4
    test bl, bl
    sete r10b
    db 45h, 84h, 0d2h, 74h, 2dh
    mov rcx, qword ptr [nl_drawing]
    db 48h, 8bh, 01h, 0ffh, 90h, 10h, 01h, 00h, 00h
    db 48h, 8bh, 8ch, 24h, 80h, 00h, 00h, 00h, 0ffh, 0c8h, 48h, 0c1h, 0e9h, 0bh, 83h, 0e1h, 07h, 3bh, 0c8h, 7ch, 08h
    mov al, 1
    add rsp, 60h
    pop rbx
    ret
missing:
    xor al, al
    add rsp, 60h
    pop rbx
    ret
nl_compare_fields ENDP

ELSEIFDEF NL_FAKE_CLIENT
EXTERN nl_engine_client:QWORD
EXTERN nl_effect:QWORD
.code
ALIGN 16
nl_count_effects PROC FRAME            ; void (void* never read, bool up)
    db 40h, 55h                        ; push rbp
    .pushreg rbp
    sub rsp, 30h
    .allocstack 30h
    .endprolog
    mov rcx, qword ptr [nl_engine_client]
    movzx ebp, dl
    mov rax, qword ptr [rcx]
    call qword ptr [rax+178h]          ; GetDXSupportLevel()
    cmp eax, 5Ah
    db 0fh, 8ch                        ; jl done, with a 32-bit distance
    dd (done - $) - 4
    mov rcx, qword ptr [nl_effect]
    mov rax, qword ptr [rcx]
    db 40h, 84h, 0edh                  ; test bpl, bpl
    je down
    call qword ptr [rax+60h]           ; IncrementReferenceCount()
    jmp done
down:
    call qword ptr [rax+68h]           ; DecrementReferenceCount()
done:
    add rsp, 30h
    pop rbp
    ret
    db 0b8h dup (0cch)                 ; the game's function is longer
nl_count_effects ENDP

ELSE
EXTERN nl_main_thread:QWORD
EXTERN nl_texture_manager:QWORD
EXTERN nl_frame_begun:PROC
EXTERN nl_reloaded:PROC

IFDEF NL_FAKE_EXTENDED
in_frame_slot EQU 3B8h
single_thread_slot EQU 408h
ELSE
in_frame_slot EQU 398h
single_thread_slot EQU 3E8h
ENDIF

.code

ALIGN 16
nl_begin_frame PROC                    ; (this, float time = xmm1)
    db 40h, 57h                        ; push rdi
    sub rsp, 50h
    movaps xmmword ptr [rsp+40h], xmm6
    db 48h, 8bh, 0f9h                  ; mov rdi, rcx
    db 0fh, 28h, 0f1h                  ; movaps xmm6, xmm1
    call qword ptr [nl_main_thread]
    test al, al
    db 0fh, 84h                        ; je done, with a 32-bit distance
    dd (done - $) - 4
    mov rax, qword ptr [rdi]
    db 48h, 8bh, 0cfh                  ; mov rcx, rdi
    call qword ptr [rax+in_frame_slot]
    test al, al
    jne done
    mov rcx, rdi
    movaps xmm1, xmm6
    call nl_frame_begun
done:
    movaps xmm6, xmmword ptr [rsp+40h]
    add rsp, 50h
    pop rdi
    ret
nl_begin_frame ENDP

ALIGN 16
nl_reload_textures PROC                ; never called
    sub rsp, 28h
    mov rcx, qword ptr [nl_texture_manager]
    mov rax, qword ptr [rcx]
    call qword ptr [rax+58h]
    mov rcx, qword ptr [nl_texture_manager]
    mov rax, qword ptr [rcx]
    add rsp, 28h
    db 48h, 0ffh, 60h, 60h             ; jmp qword ptr [rax+60h]
nl_reload_textures ENDP

ALIGN 16
nl_reload PROC                         ; (this, const char* substring = rdx)
IFDEF NL_FAKE_EXTENDED
    mov qword ptr [rsp+10h], rdx
    push rbx
    push rbp
    push r14
    sub rsp, 50h
    mov rax, qword ptr [rcx]
    db 48h, 8bh, 0eah                  ; mov rbp, rdx
    db 33h, 0d2h                       ; xor edx, edx
    db 4ch, 8bh, 0f1h                  ; mov r14, rcx
    call qword ptr [rax+single_thread_slot]
    mov rcx, r14
    mov rdx, rbp
    call nl_reloaded
    add rsp, 50h
    pop r14
    pop rbp
    pop rbx
ELSE
    mov qword ptr [rsp+18h], rbx
    push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    sub rsp, 20h
    mov rax, qword ptr [rcx]
    db 4ch, 8bh, 0eah                  ; mov r13, rdx
    db 33h, 0d2h                       ; xor edx, edx
    db 48h, 8bh, 0f9h                  ; mov rdi, rcx
    call qword ptr [rax+single_thread_slot]
    mov rcx, rdi
    mov rdx, r13
    call nl_reloaded
    add rsp, 20h
    pop r15
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbp
ENDIF
    ret
nl_reload ENDP

ENDIF
END
