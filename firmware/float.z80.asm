;======================================================================
; Floating-Point Math Library for Tiny Pascal
;
; 32-bit floating-point format:
;   Byte 0: Exponent (biased by 128, 0 = number is zero)
;           Bit 7 = sign (0=positive, 1=negative)
;           Bits 6-0 = exponent + 64 bias
;   Bytes 1-3: 24-bit mantissa (MSB first, implicit leading 1)
;
; Range: approximately +/- 1.7e38 with 7 decimal digits precision
;
; Floating-point accumulator (FAC) is the primary working register
; Secondary accumulator (ARG) is used for binary operations
;======================================================================

;----------------------------------------------------------------------
; Floating-Point Workspace (in RAM)
;----------------------------------------------------------------------

; Primary accumulator (FAC) - 4 bytes
FAC             EQU     RAM_START + $01E0
FAC_EXP         EQU     FAC + 0         ; Exponent + sign
FAC_MANT        EQU     FAC + 1         ; Mantissa (3 bytes, MSB first)

; Secondary accumulator (ARG) - 4 bytes
ARG             EQU     RAM_START + $01E4
ARG_EXP         EQU     ARG + 0
ARG_MANT        EQU     ARG + 1

; Temporary storage for FP operations
FP_TEMP         EQU     RAM_START + $01E8   ; 8 bytes temp space
FP_SIGN         EQU     RAM_START + $01F0   ; Result sign

; Constants
FP_BIAS         EQU     64              ; Exponent bias

;======================================================================
; Floating-Point Load/Store Operations
;======================================================================

;----------------------------------------------------------------------
; FP_LOAD_FAC - Load FAC from memory
; Input:  HL = pointer to 4-byte float
; Output: FAC loaded
;----------------------------------------------------------------------
FP_LOAD_FAC:
        LD      DE,FAC
        LD      BC,4
        LDIR
        RET

;----------------------------------------------------------------------
; FP_STORE_FAC - Store FAC to memory
; Input:  HL = destination pointer
; Output: FAC stored to (HL)
;----------------------------------------------------------------------
FP_STORE_FAC:
        EX      DE,HL
        LD      HL,FAC
        LD      BC,4
        LDIR
        RET

;----------------------------------------------------------------------
; FP_LOAD_ARG - Load ARG from memory
; Input:  HL = pointer to 4-byte float
; Output: ARG loaded
;----------------------------------------------------------------------
FP_LOAD_ARG:
        LD      DE,ARG
        LD      BC,4
        LDIR
        RET

;----------------------------------------------------------------------
; FP_COPY_FAC_ARG - Copy FAC to ARG
;----------------------------------------------------------------------
FP_COPY_FAC_ARG:
        LD      HL,FAC
        LD      DE,ARG
        LD      BC,4
        LDIR
        RET

;----------------------------------------------------------------------
; FP_SWAP_FAC_ARG - Swap FAC and ARG
;----------------------------------------------------------------------
FP_SWAP_FAC_ARG:
        LD      HL,FAC
        LD      DE,ARG
        LD      B,4
.swap_loop:
        LD      A,(DE)
        LD      C,(HL)
        LD      (HL),A
        LD      A,C
        LD      (DE),A
        INC     HL
        INC     DE
        DJNZ    .swap_loop
        RET

;======================================================================
; Integer to Float Conversion
;======================================================================

;----------------------------------------------------------------------
; FP_FROM_INT - Convert signed 16-bit integer to float in FAC
; Input:  HL = signed 16-bit integer
; Output: FAC = floating-point representation
;----------------------------------------------------------------------
FP_FROM_INT:
        ; Check for zero
        LD      A,H
        OR      L
        JR      NZ,.not_zero

        ; Return zero
        XOR     A
        LD      (FAC_EXP),A
        LD      (FAC_MANT),A
        LD      (FAC_MANT+1),A
        LD      (FAC_MANT+2),A
        RET

.not_zero:
        ; Save sign and make positive
        LD      A,H
        AND     $80             ; Get sign bit
        LD      (FP_SIGN),A

        BIT     7,H
        JR      Z,.positive
        ; Negate HL
        XOR     A
        SUB     L
        LD      L,A
        SBC     A,A
        SUB     H
        LD      H,A
.positive:

        ; Start with exponent for 16-bit value
        ; We need to normalize: shift left until MSB is set
        LD      A,FP_BIAS + 16  ; Exponent for 2^16

.norm_loop:
        BIT     7,H
        JR      NZ,.normalized
        ADD     HL,HL           ; Shift left
        DEC     A               ; Decrease exponent
        JR      .norm_loop

.normalized:
        ; Apply sign
        LD      B,A
        LD      A,(FP_SIGN)
        OR      B
        LD      (FAC_EXP),A

        ; Store mantissa (H is MSB, L is next, pad with 0)
        LD      A,H
        LD      (FAC_MANT),A
        LD      A,L
        LD      (FAC_MANT+1),A
        XOR     A
        LD      (FAC_MANT+2),A

        RET

;----------------------------------------------------------------------
; FP_FROM_UINT - Convert unsigned 16-bit integer to float in FAC
; Input:  HL = unsigned 16-bit integer
; Output: FAC = floating-point representation (always positive)
;----------------------------------------------------------------------
FP_FROM_UINT:
        ; Check for zero
        LD      A,H
        OR      L
        JR      NZ,.uint_not_zero

        ; Return zero
        XOR     A
        LD      (FAC_EXP),A
        LD      (FAC_MANT),A
        LD      (FAC_MANT+1),A
        LD      (FAC_MANT+2),A
        RET

.uint_not_zero:
        ; Start with exponent for 16-bit value
        LD      A,FP_BIAS + 16  ; Exponent for 2^16

.uint_norm_loop:
        BIT     7,H
        JR      NZ,.uint_normalized
        ADD     HL,HL           ; Shift left
        DEC     A               ; Decrease exponent
        JR      .uint_norm_loop

.uint_normalized:
        ; Store exponent (positive sign, bit 7 = 0)
        LD      (FAC_EXP),A

        ; Store mantissa (H is MSB, L is next, pad with 0)
        LD      A,H
        LD      (FAC_MANT),A
        LD      A,L
        LD      (FAC_MANT+1),A
        XOR     A
        LD      (FAC_MANT+2),A

        RET

;----------------------------------------------------------------------
; FP_TO_INT - Convert float in FAC to signed 16-bit integer
; Input:  FAC = floating-point value
; Output: HL = signed 16-bit integer (truncated)
;         CF = 1 if overflow
;----------------------------------------------------------------------
FP_TO_INT:
        ; Check for zero
        LD      A,(FAC_EXP)
        AND     $7F             ; Mask off sign
        JR      NZ,.not_zero
        LD      HL,0
        OR      A               ; Clear carry
        RET

.not_zero:
        ; Check if too large (exponent > BIAS + 15)
        CP      FP_BIAS + 16
        JR      C,.in_range
        ; Overflow
        SCF
        RET

.in_range:
        ; Get mantissa into HL (top 16 bits)
        LD      HL,(FAC_MANT)
        LD      A,H
        LD      H,L
        LD      L,A             ; Swap bytes (we stored MSB first)

        ; Shift right based on exponent
        LD      A,(FAC_EXP)
        AND     $7F
        SUB     FP_BIAS + 16    ; How many positions to shift right
        NEG                     ; Make positive (shift count)
        JR      Z,.no_shift

        LD      B,A
.shift_right:
        SRL     H
        RR      L
        DJNZ    .shift_right

.no_shift:
        ; Check sign
        LD      A,(FAC_EXP)
        AND     $80
        JR      Z,.done_pos

        ; Negate result
        XOR     A
        SUB     L
        LD      L,A
        SBC     A,A
        SUB     H
        LD      H,A

.done_pos:
        OR      A               ; Clear carry
        RET

;======================================================================
; Floating-Point Addition and Subtraction
;======================================================================

;----------------------------------------------------------------------
; FP_ADD - Add ARG to FAC
; Input:  FAC, ARG = operands
; Output: FAC = FAC + ARG
;----------------------------------------------------------------------
FP_ADD:
        ; Check for zero operands
        LD      A,(ARG_EXP)
        AND     $7F
        RET     Z               ; ARG is zero, FAC unchanged

        LD      A,(FAC_EXP)
        AND     $7F
        JR      NZ,.fac_not_zero
        ; FAC is zero, copy ARG to FAC
        LD      HL,ARG
        LD      DE,FAC
        LD      BC,4
        LDIR
        RET

.fac_not_zero:
        ; Ensure FAC has larger exponent (swap if needed)
        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        CP      B
        JR      C,.no_swap      ; ARG exp < FAC exp, OK
        JR      Z,.no_swap      ; Equal exponents, OK
        CALL    FP_SWAP_FAC_ARG

.no_swap:
        ; Calculate exponent difference
        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        LD      C,A
        LD      A,B
        SUB     C               ; A = exp difference

        ; If difference > 24, ARG is negligible
        CP      25
        RET     NC

        ; Shift ARG mantissa right by difference
        PUSH    AF

        ; Load mantissas (with implicit 1 restored)
        ; FAC mantissa -> HLC (24 bits: H=MSB, L=mid, C=LSB)
        LD      A,(FAC_MANT)
        OR      $80             ; Restore implicit 1
        LD      H,A
        LD      A,(FAC_MANT+1)
        LD      L,A
        LD      A,(FAC_MANT+2)
        LD      C,A

        ; Store in temp (store bytes in order: high, mid, low)
        LD      A,H
        LD      (FP_TEMP),A     ; High byte
        LD      A,L
        LD      (FP_TEMP+1),A   ; Mid byte
        LD      A,C
        LD      (FP_TEMP+2),A   ; Low byte

        ; ARG mantissa -> HLC
        LD      A,(ARG_MANT)
        OR      $80
        LD      H,A
        LD      A,(ARG_MANT+1)
        LD      L,A
        LD      A,(ARG_MANT+2)
        LD      C,A

        ; Shift ARG right by exponent difference
        POP     AF
        OR      A
        JR      Z,.no_shift_add
        LD      B,A
.shift_arg:
        SRL     H
        RR      L
        RR      C
        DJNZ    .shift_arg

.no_shift_add:
        ; Check signs - same or different?
        PUSH    HL
        PUSH    BC
        LD      A,(FAC_EXP)
        LD      B,A
        LD      A,(ARG_EXP)
        XOR     B
        POP     BC
        POP     HL
        AND     $80
        JR      NZ,.subtract_mant

        ; Same signs - add mantissas
        LD      A,(FP_TEMP+2)
        ADD     A,C
        LD      C,A
        LD      A,(FP_TEMP+1)
        ADC     A,L
        LD      L,A
        LD      A,(FP_TEMP)
        ADC     A,H
        LD      H,A

        ; Check for overflow (carry out)
        JR      NC,.add_done

        ; Shift right and increment exponent
        RR      H
        RR      L
        RR      C
        LD      A,(FAC_EXP)
        AND     $80             ; Keep sign
        LD      B,A
        LD      A,(FAC_EXP)
        AND     $7F
        INC     A
        OR      B
        LD      (FAC_EXP),A
        JR      .add_done

.subtract_mant:
        ; Different signs - subtract mantissas
        ; FAC_mant - ARG_mant (ARG already shifted)
        LD      A,(FP_TEMP+2)
        SUB     C
        LD      C,A
        LD      A,(FP_TEMP+1)
        SBC     A,L
        LD      L,A
        LD      A,(FP_TEMP)
        SBC     A,H
        LD      H,A

        JR      NC,.sub_positive

        ; Result is negative - negate and flip sign
        XOR     A
        SUB     C
        LD      C,A
        LD      A,0
        SBC     A,L
        LD      L,A
        LD      A,0
        SBC     A,H
        LD      H,A

        ; Flip sign
        LD      A,(FAC_EXP)
        XOR     $80
        LD      (FAC_EXP),A

.sub_positive:
        ; Normalize result
        CALL    .normalize_hlc
        JR      .add_store

.add_done:
.add_store:
        ; Store result mantissa (keep leading 1)
        LD      A,H
        LD      (FAC_MANT),A
        LD      A,L
        LD      (FAC_MANT+1),A
        LD      A,C
        LD      (FAC_MANT+2),A
        RET

; Normalize HLC mantissa, adjust FAC exponent
.normalize_hlc:
        ; Check for zero
        LD      A,H
        OR      L
        OR      C
        JR      NZ,.norm_not_zero
        ; Result is zero
        XOR     A
        LD      (FAC_EXP),A
        RET

.norm_not_zero:
        ; Shift left until bit 7 of H is set
.norm_loop2:
        BIT     7,H
        RET     NZ
        SLA     C
        RL      L
        RL      H
        ; Decrement exponent
        LD      A,(FAC_EXP)
        AND     $80
        LD      B,A
        LD      A,(FAC_EXP)
        AND     $7F
        DEC     A
        JR      Z,.underflow
        OR      B
        LD      (FAC_EXP),A
        JR      .norm_loop2

.underflow:
        XOR     A
        LD      (FAC_EXP),A
        RET

;----------------------------------------------------------------------
; FP_SUB - Subtract ARG from FAC
; Input:  FAC, ARG = operands
; Output: FAC = FAC - ARG
;----------------------------------------------------------------------
FP_SUB:
        ; Negate ARG and add
        LD      A,(ARG_EXP)
        XOR     $80             ; Flip sign
        LD      (ARG_EXP),A
        JP      FP_ADD

;======================================================================
; Floating-Point Multiplication
;======================================================================

;----------------------------------------------------------------------
; FP_MUL - Multiply FAC by ARG
; Input:  FAC, ARG = operands
; Output: FAC = FAC * ARG
;----------------------------------------------------------------------
FP_MUL:
        ; Check for zero
        LD      A,(FAC_EXP)
        AND     $7F
        RET     Z               ; FAC is zero, result is zero

        LD      A,(ARG_EXP)
        AND     $7F
        JR      NZ,.arg_not_zero
        ; ARG is zero, result is zero
        XOR     A
        LD      (FAC_EXP),A
        RET

.arg_not_zero:
        ; Calculate result sign
        LD      A,(FAC_EXP)
        LD      B,A
        LD      A,(ARG_EXP)
        XOR     B
        AND     $80
        LD      (FP_SIGN),A

        ; Calculate result exponent (add exponents, subtract bias)
        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        ADD     A,B
        SUB     FP_BIAS

        ; Check for overflow/underflow
        JR      C,.mul_underflow
        CP      $7F
        JR      NC,.mul_overflow

        LD      B,A             ; Save exponent
        LD      A,(FP_SIGN)
        OR      B
        LD      (FAC_EXP),A

        ; Multiply mantissas (24x24 -> 48 bits, keep top 24)
        ; For simplicity, we'll do 16x16 -> 32 and shift

        ; Load FAC mantissa with implicit 1
        LD      A,(FAC_MANT)
        OR      $80
        LD      H,A
        LD      A,(FAC_MANT+1)
        LD      L,A
        ; HL = top 16 bits of FAC mantissa

        ; Load ARG mantissa with implicit 1
        LD      A,(ARG_MANT)
        OR      $80
        LD      D,A
        LD      A,(ARG_MANT+1)
        LD      E,A
        ; DE = top 16 bits of ARG mantissa

        ; 16x16 multiply -> 32 bit result
        CALL    .mul16x16       ; Result in DE:HL

        ; Result is in DE:HL, we need to normalize
        ; Since both operands had MSB set, result has MSB set in DE

        BIT     7,D
        JR      NZ,.mul_normalized
        ; Shift left
        ADD     HL,HL
        RL      E
        RL      D
        ; Decrement exponent
        LD      A,(FAC_EXP)
        AND     $80
        LD      B,A
        LD      A,(FAC_EXP)
        AND     $7F
        DEC     A
        OR      B
        LD      (FAC_EXP),A

.mul_normalized:
        ; Store result (DE has top 16 bits, keep leading 1)
        LD      A,D
        LD      (FAC_MANT),A
        LD      A,E
        LD      (FAC_MANT+1),A
        LD      A,H
        LD      (FAC_MANT+2),A
        RET

.mul_underflow:
        XOR     A
        LD      (FAC_EXP),A
        RET

.mul_overflow:
        ; Return max value with sign
        LD      A,(FP_SIGN)
        OR      $7F
        LD      (FAC_EXP),A
        LD      A,$FF
        LD      (FAC_MANT),A
        LD      (FAC_MANT+1),A
        LD      (FAC_MANT+2),A
        RET

; 16x16 unsigned multiply
; Input: HL = multiplier, DE = multiplicand
; Output: DE:HL = HL * DE (32-bit result)
; Uses: FP_TEMP for multiplicand storage
.mul16x16:
        PUSH    BC

        ; Save multiplicand to temp storage
        LD      (FP_TEMP),DE

        ; BC = multiplier (we'll shift this to check bits MSB-first)
        LD      B,H
        LD      C,L

        ; DE:HL = 0 (32-bit result accumulator)
        LD      HL,0
        LD      DE,0

        LD      A,16            ; Bit count

.mul_loop:
        ; First: shift result left (DE:HL <<= 1)
        ADD     HL,HL
        RL      E
        RL      D

        ; Then: check MSB of multiplier and add if set
        SLA     C
        RL      B
        JR      NC,.mul_no_add

        ; Add multiplicand to low 16 bits of result
        PUSH    BC              ; Save multiplier
        LD      BC,(FP_TEMP)    ; Get multiplicand
        ADD     HL,BC           ; Add low word
        JR      NC,.no_carry
        INC     DE              ; Propagate carry to high word
.no_carry:
        POP     BC              ; Restore multiplier

.mul_no_add:
        DEC     A
        JR      NZ,.mul_loop

        ; Result is correct in DE:HL
        POP     BC
        RET

;======================================================================
; Floating-Point Division
;======================================================================

;----------------------------------------------------------------------
; FP_DIV - Divide FAC by ARG
; Input:  FAC, ARG = operands
; Output: FAC = FAC / ARG
;         CF = 1 if divide by zero
;----------------------------------------------------------------------
FP_DIV:
        ; Check for divide by zero
        LD      A,(ARG_EXP)
        AND     $7F
        JR      NZ,.div_not_zero
        SCF
        RET

.div_not_zero:
        ; Check if FAC is zero
        LD      A,(FAC_EXP)
        AND     $7F
        RET     Z               ; 0/x = 0

        ; Calculate result sign
        LD      A,(FAC_EXP)
        LD      B,A
        LD      A,(ARG_EXP)
        XOR     B
        AND     $80
        LD      (FP_SIGN),A

        ; Calculate result exponent (subtract exponents, add bias)
        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        LD      C,A
        LD      A,B
        SUB     C
        ADD     A,FP_BIAS

        ; Check for overflow/underflow
        ; After SUB+ADD, result may wrap. Check bit 7 for invalid high values
        BIT     7,A
        JP      NZ,.div_underflow   ; Bit 7 set = wrapped negative or >127
        CP      127
        JP      NC,.div_overflow    ; 127+ is overflow
        OR      A
        JP      Z,.div_underflow    ; Zero is underflow

        LD      B,A             ; Save exponent
        LD      A,(FP_SIGN)
        OR      B
        LD      (FAC_EXP),A

        ; Divide mantissas using scaled division
        ; We compute (FAC_mant * 2^16) / ARG_mant to get full precision

        ; Load ARG mantissa with implicit 1 into DE (divisor)
        LD      A,(ARG_MANT)
        OR      $80
        LD      D,A
        LD      A,(ARG_MANT+1)
        LD      E,A
        ; DE = divisor

        ; Load FAC mantissa with implicit 1 into BC (high part of dividend)
        LD      A,(FAC_MANT)
        OR      $80
        LD      B,A
        LD      A,(FAC_MANT+1)
        LD      C,A
        ; BC = high 16 bits of dividend, low 16 bits are zero

        ; Check if BC >= DE (quotient will be >= 1)
        ; If so, shift BC right and increment exponent
        LD      H,B
        LD      L,C
        OR      A               ; Clear carry
        SBC     HL,DE
        JR      C,.no_prescale  ; BC < DE, quotient < 1, OK

        ; BC >= DE, shift BC right by 1 and increment exponent
        SRL     B
        RR      C
        ; Increment exponent
        LD      A,(FAC_EXP)
        AND     $80
        LD      H,A             ; Save sign
        LD      A,(FAC_EXP)
        AND     $7F
        INC     A
        OR      H
        LD      (FAC_EXP),A

.no_prescale:

        ; 32/16 divide: (BC:0000) / DE -> HL quotient
        ; This effectively computes (FAC_mant / ARG_mant) * 2^16
        LD      HL,0            ; HL = remainder
        PUSH    IX
        LD      IX,0            ; IX = quotient accumulator (becomes low part)

        ; First 16 iterations: shift BC into HL
        LD      A,16
.div_loop1:
        ; Shift BC left into HL
        SLA     C
        RL      B
        ADC     HL,HL

        ; If carry set from ADC, remainder >= $10000 > divisor
        ; In that case, subtraction always succeeds
        JR      C,.div_overflow1

        ; Try to subtract divisor
        OR      A
        SBC     HL,DE
        JR      NC,.div_next1   ; Subtraction succeeded (quotient bits discarded)
        ADD     HL,DE           ; Restore
        JR      .div_next1

.div_overflow1:
        ; Overflow case: remainder was >= $10000 > divisor
        ; Compute (HL + $10000 - DE) mod $10000 = HL - DE (in 16-bit)
        OR      A
        SBC     HL,DE           ; Don't restore, quotient bit would be 1

.div_next1:
        DEC     A
        JR      NZ,.div_loop1

        ; Now HL has the remainder after dividing BC by DE
        ; Continue dividing to get 16 more quotient bits
        LD      B,0
        LD      C,0             ; Low 16 bits of dividend are zeros
        LD      A,16

.div_loop2:
        ; Shift remainder left (low bits come from BC which is 0)
        SLA     C
        RL      B
        ADC     HL,HL

        ; If carry set from ADC, remainder >= $10000 > divisor
        JR      C,.div_overflow2

        ; Try to subtract divisor
        OR      A
        SBC     HL,DE
        JR      NC,.div_ok2
        ADD     HL,DE           ; Restore
        JR      .div_next2

.div_overflow2:
        ; Overflow case: remainder was >= $10000 > divisor
        ; Compute (HL + $10000 - DE) mod $10000 = HL - DE (in 16-bit)
        OR      A
        SBC     HL,DE           ; Don't restore, fall through to set quotient bit

.div_ok2:
        INC     C               ; Set quotient bit

.div_next2:
        DEC     A
        JR      NZ,.div_loop2

        ; BC now has the 16-bit quotient (fractional part)
        LD      H,B
        LD      L,C
        POP     IX

        ; Check for zero result
        LD      A,H
        OR      L
        JR      Z,.div_underflow

        ; Normalize result (shift left until bit 7 of H is set)
.div_norm_loop:
        BIT     7,H
        JR      NZ,.div_normalized

        ; Shift left
        ADD     HL,HL
        ; Decrement exponent
        LD      A,(FAC_EXP)
        AND     $80
        LD      B,A
        LD      A,(FAC_EXP)
        AND     $7F
        DEC     A
        JR      Z,.div_underflow
        OR      B
        LD      (FAC_EXP),A
        JR      .div_norm_loop

.div_normalized:
        ; Store result (keep the leading 1)
        LD      A,H
        LD      (FAC_MANT),A
        LD      A,L
        LD      (FAC_MANT+1),A
        XOR     A
        LD      (FAC_MANT+2),A

        OR      A               ; Clear carry
        RET

.div_underflow:
        XOR     A
        LD      (FAC_EXP),A
        OR      A
        RET

.div_overflow:
        LD      A,(FP_SIGN)
        OR      $7F
        LD      (FAC_EXP),A
        LD      A,$FF
        LD      (FAC_MANT),A
        LD      (FAC_MANT+1),A
        LD      (FAC_MANT+2),A
        OR      A
        RET

;======================================================================
; Floating-Point Comparison
;======================================================================

;----------------------------------------------------------------------
; FP_COMPARE - Compare FAC with ARG
; Input:  FAC, ARG
; Output: A = -1 if FAC < ARG
;         A = 0 if FAC = ARG
;         A = 1 if FAC > ARG
;         Z flag set if equal
;----------------------------------------------------------------------
FP_COMPARE:
        ; Check for zeros
        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        OR      B
        JR      NZ,.not_both_zero
        ; Both zero
        XOR     A
        RET

.not_both_zero:
        ; Compare signs first
        LD      A,(FAC_EXP)
        LD      B,A
        LD      A,(ARG_EXP)
        XOR     B
        AND     $80
        JR      Z,.same_sign

        ; Different signs - positive is greater
        LD      A,(FAC_EXP)
        AND     $80
        JR      NZ,.fac_less
        LD      A,1             ; FAC positive, ARG negative
        OR      A               ; Clear Z
        RET
.fac_less:
        LD      A,-1            ; FAC negative, ARG positive
        OR      A
        RET

.same_sign:
        ; Same sign - compare exponents
        LD      A,(FAC_EXP)
        AND     $80
        LD      C,A             ; C = sign (0 or $80)

        LD      A,(FAC_EXP)
        AND     $7F
        LD      B,A
        LD      A,(ARG_EXP)
        AND     $7F
        CP      B
        JR      Z,.cmp_mantissa
        JR      C,.fac_exp_bigger

        ; ARG exponent bigger
        LD      A,C
        OR      A
        JR      Z,.cmp_ret_neg
        LD      A,1             ; Negative numbers: bigger exp = smaller value
        OR      A
        RET

.fac_exp_bigger:
        LD      A,C
        OR      A
        JR      Z,.cmp_ret_pos
        LD      A,-1            ; Negative numbers: smaller exp = bigger value
        OR      A
        RET

.cmp_mantissa:
        ; Compare mantissas
        LD      HL,FAC_MANT
        LD      DE,ARG_MANT
        LD      B,3
.cmp_mant_loop:
        LD      A,(DE)
        CP      (HL)
        JR      NZ,.cmp_mant_diff
        INC     HL
        INC     DE
        DJNZ    .cmp_mant_loop
        ; Equal
        XOR     A
        RET

.cmp_mant_diff:
        JR      C,.fac_mant_bigger
        ; ARG mantissa bigger
        LD      A,C             ; Get sign
        OR      A
        JR      Z,.cmp_ret_neg
        LD      A,1
        OR      A
        RET

.fac_mant_bigger:
        LD      A,C
        OR      A
        JR      Z,.cmp_ret_pos
        LD      A,-1
        OR      A
        RET

.cmp_ret_neg:
        LD      A,-1
        OR      A
        RET

.cmp_ret_pos:
        LD      A,1
        OR      A
        RET

;======================================================================
; Floating-Point Negation
;======================================================================

;----------------------------------------------------------------------
; FP_NEG - Negate FAC
;----------------------------------------------------------------------
FP_NEG:
        LD      A,(FAC_EXP)
        XOR     $80
        LD      (FAC_EXP),A
        RET

;======================================================================
; Floating-Point Constants
;======================================================================

FP_ZERO:        DB      0, 0, 0, 0
; 1.0: normalized $8000 with exp 65 (1 = 0.5 * 2^1, so exp = bias + 1 = 65)
; But using FP_FROM_INT algorithm: 1 -> shift left 15 times -> $8000, exp = 80-15 = 65
FP_ONE:         DB      FP_BIAS+1, $80, $00, $00  ; 1.0 = {65, $80, $00, $00}
; 10.0: normalized $A000 with exp 68 (10 = 0.625 * 16 = 0.625 * 2^4, exp = bias + 4 = 68)
; Using FP_FROM_INT: 10 -> shift left 12 times -> $A000, exp = 80-12 = 68
FP_TEN:         DB      FP_BIAS+4, $A0, $00, $00  ; 10.0 = {68, $A0, $00, $00}

;======================================================================
; Floating-Point Output
;======================================================================

;----------------------------------------------------------------------
; FP_PRINT - Print FAC as decimal number (2 decimal places)
;
; Input:  FAC = value to print
; Output: Value printed as integer.XX (2 decimal places)
;
; Algorithm: Extract integer part, then compute fractional * 100
;----------------------------------------------------------------------
FP_PRINT:
        ; Check for zero
        LD      A,(FAC_EXP)
        AND     $7F
        JR      NZ,.not_zero
        ; Print "0.00"
        LD      A,'0'
        CALL    PUTCHAR
        LD      A,'.'
        CALL    PUTCHAR
        LD      A,'0'
        CALL    PUTCHAR
        LD      A,'0'
        JP      PUTCHAR

.not_zero:
        ; Check and handle sign
        LD      A,(FAC_EXP)
        AND     $80
        JR      Z,.positive
        ; Negative
        LD      A,'-'
        CALL    PUTCHAR
        CALL    FP_NEG

.positive:
        ; Save original value
        LD      HL,FAC
        LD      DE,FP_TEMP
        LD      BC,4
        LDIR

        ; Get integer part
        CALL    FP_TO_INT       ; HL = integer part
        JR      NC,.int_ok
        ; Overflow (value > 32767)
        LD      A,'*'
        CALL    PUTCHAR
        CALL    PUTCHAR
        CALL    PUTCHAR
        RET

.int_ok:
        PUSH    HL              ; Save integer part

        ; Convert integer back to float for subtraction
        CALL    FP_FROM_INT     ; FAC = integer as float
        CALL    FP_NEG          ; Negate for subtraction

        ; Load original value into ARG
        LD      HL,FP_TEMP
        CALL    FP_LOAD_ARG

        ; Compute fractional = original - integer = ARG + FAC (FAC is negated)
        CALL    FP_ADD          ; FAC = fractional part (0.xxx)

        ; Multiply fractional by 100
        LD      HL,FP_TEN
        CALL    FP_LOAD_ARG
        CALL    FP_MUL
        LD      HL,FP_TEN
        CALL    FP_LOAD_ARG
        CALL    FP_MUL

        ; Convert fractional*100 to integer (0-99)
        CALL    FP_TO_INT       ; HL = fractional * 100
        PUSH    HL              ; Save fractional

        ; Print integer part
        POP     DE              ; DE = fractional (save for later)
        POP     HL              ; HL = integer part
        PUSH    DE              ; Put fractional back
        CALL    PRINT_DEC_HL_NOLZ

        ; Print decimal point
        LD      A,'.'
        CALL    PUTCHAR

        ; Print fractional part (0-99) with leading zero if needed
        POP     HL              ; HL = fractional (0-99)

        ; Ensure value is in valid range
        LD      A,H
        OR      A
        JR      NZ,.frac_clamp  ; HL > 255, clamp to 99
        LD      A,L
        CP      100
        JR      C,.frac_ok
.frac_clamp:
        LD      HL,99

.frac_ok:
        ; Print tens digit
        LD      DE,10
        CALL    .div_hl_de      ; HL = tens, DE = units
        LD      A,L
        ADD     A,'0'
        CALL    PUTCHAR

        ; Print units digit
        LD      A,E
        ADD     A,'0'
        CALL    PUTCHAR

        RET

; Helper: HL = HL / DE, DE = HL % DE
.div_hl_de:
        PUSH    BC
        LD      B,H
        LD      C,L             ; BC = dividend
        LD      HL,0            ; HL = remainder
        LD      A,16            ; 16 bits

.div_loop:
        ; Shift BC left into HL
        SLA     C
        RL      B
        ADC     HL,HL

        ; Try to subtract DE
        OR      A
        SBC     HL,DE
        JR      NC,.div_ok
        ADD     HL,DE           ; Restore
        JR      .div_next
.div_ok:
        INC     C               ; Set quotient bit

.div_next:
        DEC     A
        JR      NZ,.div_loop

        ; BC = quotient, HL = remainder
        LD      D,H
        LD      E,L             ; DE = remainder
        LD      H,B
        LD      L,C             ; HL = quotient
        POP     BC
        RET

