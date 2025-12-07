;======================================================================
; RUNTIME MODULE - Symbol table, math, and expression evaluation
;
; This module provides:
;   - Symbol table management (variables, procedures)
;   - 16-bit signed arithmetic (multiply, divide, modulo)
;   - Expression evaluation stack
;======================================================================

;----------------------------------------------------------------------
; Symbol Table Constants
;----------------------------------------------------------------------

; Symbol types
SYM_INTEGER     EQU     0       ; Integer variable
SYM_BOOLEAN     EQU     1       ; Boolean variable
SYM_CHAR        EQU     2       ; Char variable
SYM_PROCEDURE   EQU     3       ; Procedure

; Symbol table entry size (16 bytes)
SYM_ENTRY_SIZE  EQU     16

; Symbol table entry offsets
SYM_NAME        EQU     0       ; Name (8 bytes, null-padded)
SYM_NAME_LEN    EQU     8
SYM_TYPE        EQU     8       ; Type (1 byte)
SYM_SCOPE       EQU     9       ; Scope level (1 byte): 0=global
SYM_ADDR        EQU     10      ; Value/Address (2 bytes)
SYM_SIZE        EQU     12      ; Array size or 0 (2 bytes)
SYM_FLAGS       EQU     14      ; Reserved flags (2 bytes)

; Symbol table limits
MAX_SYMBOLS     EQU     32      ; Maximum number of symbols
SYM_TABLE_SIZE  EQU     MAX_SYMBOLS * SYM_ENTRY_SIZE  ; 512 bytes

;----------------------------------------------------------------------
; Runtime Memory Layout (in RAM)
;----------------------------------------------------------------------

; Symbol table: $2300-$24FF (512 bytes = 32 entries)
SYM_TABLE       EQU     RAM_START + $0300
SYM_COUNT       EQU     RAM_START + $02FE   ; Number of symbols (1 byte)
SYM_SCOPE_LVL   EQU     RAM_START + $02FF   ; Current scope level (1 byte)

; Variable storage: $2500-$2CFF (2KB)
VAR_STORAGE     EQU     RAM_START + $0500
VAR_NEXT        EQU     RAM_START + $02FC   ; Next free address (2 bytes)
VAR_STORAGE_END EQU     RAM_START + $0CFF

; Expression stack: $2D00-$2DFF (256 bytes = 128 words)
EXPR_STACK      EQU     RAM_START + $0D00
EXPR_SP         EQU     RAM_START + $02FA   ; Expression stack pointer (2 bytes)
EXPR_STACK_END  EQU     RAM_START + $0DFF

; Runtime result register
EXPR_RESULT     EQU     RAM_START + $02F8   ; Current expression result (2 bytes)

;======================================================================
; Symbol Table Routines
;======================================================================

;----------------------------------------------------------------------
; SYM_INIT - Initialize symbol table
;----------------------------------------------------------------------
SYM_INIT:
        XOR     A
        LD      (SYM_COUNT),A
        LD      (SYM_SCOPE_LVL),A

        ; Initialize variable storage pointer
        LD      HL,VAR_STORAGE
        LD      (VAR_NEXT),HL

        ; Initialize expression stack pointer
        LD      HL,EXPR_STACK
        LD      (EXPR_SP),HL
        RET

;----------------------------------------------------------------------
; SYM_ADD - Add a symbol to the table
;
; Input:  HL = pointer to name (null-terminated, uppercase)
;         A = symbol type (SYM_INTEGER, etc.)
;         BC = initial value or address (for procedures)
; Output: CF = 1 if success, CF = 0 if table full or duplicate
;         HL = pointer to symbol entry (if success)
;----------------------------------------------------------------------
SYM_ADD:
        PUSH    BC              ; Save value
        PUSH    AF              ; Save type
        PUSH    HL              ; Save name pointer

        ; Check if symbol already exists
        CALL    SYM_LOOKUP
        JR      NC,.not_dup

        ; Duplicate symbol
        POP     HL
        POP     AF
        POP     BC
        OR      A               ; Clear carry
        RET

.not_dup:
        ; Check if table full
        LD      A,(SYM_COUNT)
        CP      MAX_SYMBOLS
        JR      C,.not_full

        ; Table full
        POP     HL
        POP     AF
        POP     BC
        OR      A               ; Clear carry
        RET

.not_full:
        ; Calculate entry address: SYM_TABLE + count * 16
        LD      L,A
        LD      H,0
        ADD     HL,HL           ; *2
        ADD     HL,HL           ; *4
        ADD     HL,HL           ; *8
        ADD     HL,HL           ; *16
        LD      DE,SYM_TABLE
        ADD     HL,DE           ; HL = entry address
        PUSH    HL              ; Save entry address

        ; Copy name (up to 8 chars)
        EX      DE,HL           ; DE = entry address
        POP     HL
        POP     HL              ; HL = name pointer (from stack)
        PUSH    DE              ; Save entry address again

        LD      B,SYM_NAME_LEN
.copy_name:
        LD      A,(HL)
        OR      A               ; End of name?
        JR      Z,.pad_name
        LD      (DE),A
        INC     HL
        INC     DE
        DJNZ    .copy_name
        JR      .name_done

.pad_name:
        ; Pad rest with nulls
        XOR     A
.pad_loop:
        LD      (DE),A
        INC     DE
        DJNZ    .pad_loop

.name_done:
        ; DE now points to SYM_TYPE field
        POP     HL              ; HL = entry address
        PUSH    HL

        ; Set type
        POP     HL
        POP     AF              ; A = type
        PUSH    HL
        LD      DE,SYM_TYPE
        ADD     HL,DE
        LD      (HL),A

        ; Set scope
        POP     HL
        PUSH    HL
        LD      DE,SYM_SCOPE
        ADD     HL,DE
        LD      A,(SYM_SCOPE_LVL)
        LD      (HL),A

        ; Allocate storage for variables
        POP     HL
        POP     BC              ; BC = initial value
        PUSH    HL
        PUSH    BC

        LD      DE,SYM_TYPE
        ADD     HL,DE
        LD      A,(HL)
        CP      SYM_PROCEDURE
        JR      Z,.set_proc_addr

        ; Allocate 2 bytes for variable
        LD      HL,(VAR_NEXT)
        LD      D,H
        LD      E,L             ; DE = allocated address
        INC     HL
        INC     HL              ; Next free = current + 2
        LD      (VAR_NEXT),HL

        ; Store address in symbol entry
        POP     BC              ; BC = initial value
        POP     HL              ; HL = entry address
        PUSH    HL
        PUSH    BC
        PUSH    DE              ; Save allocated address

        LD      BC,SYM_ADDR
        ADD     HL,BC
        POP     DE              ; DE = allocated address
        LD      (HL),E
        INC     HL
        LD      (HL),D

        ; Store initial value at allocated address
        POP     BC              ; BC = initial value
        EX      DE,HL
        LD      (HL),C
        INC     HL
        LD      (HL),B
        JR      .done

.set_proc_addr:
        ; For procedures, BC contains the address directly
        POP     BC              ; BC = procedure address
        POP     HL              ; HL = entry address
        PUSH    HL

        LD      DE,SYM_ADDR
        ADD     HL,DE
        LD      (HL),C
        INC     HL
        LD      (HL),B

.done:
        ; Increment symbol count
        LD      A,(SYM_COUNT)
        INC     A
        LD      (SYM_COUNT),A

        POP     HL              ; Return entry address
        SCF                     ; Set carry for success
        RET

;----------------------------------------------------------------------
; SYM_LOOKUP - Find a symbol in the table
;
; Input:  HL = pointer to name (null-terminated, uppercase)
; Output: CF = 1 if found, CF = 0 if not found
;         HL = pointer to symbol entry (if found)
;         A = symbol type (if found)
;----------------------------------------------------------------------
SYM_LOOKUP:
        PUSH    DE
        PUSH    BC

        LD      A,(SYM_COUNT)
        OR      A
        JR      Z,.not_found

        LD      B,A             ; B = count
        LD      DE,SYM_TABLE

.search_loop:
        PUSH    BC
        PUSH    DE
        PUSH    HL              ; Save name pointer

        ; Compare names
        LD      B,SYM_NAME_LEN
.cmp_loop:
        LD      A,(DE)
        LD      C,A
        LD      A,(HL)

        ; Handle end of search name
        OR      A
        JR      Z,.check_entry_end

        CP      C
        JR      NZ,.no_match

        INC     HL
        INC     DE
        DJNZ    .cmp_loop

        ; All 8 chars matched, but search name might be longer
        LD      A,(HL)
        OR      A
        JR      Z,.found
        JR      .no_match

.check_entry_end:
        ; Search name ended, check if entry name also ended (or is padded with nulls)
        LD      A,C
        OR      A
        JR      Z,.found
        ; Entry has more chars, not a match

.no_match:
        POP     HL
        POP     DE
        POP     BC

        ; Move to next entry
        PUSH    HL
        LD      HL,SYM_ENTRY_SIZE
        ADD     HL,DE
        EX      DE,HL
        POP     HL

        DJNZ    .search_loop

.not_found:
        POP     BC
        POP     DE
        OR      A               ; Clear carry
        RET

.found:
        POP     HL              ; Discard saved name pointer
        POP     HL              ; HL = entry address

        ; Get type
        PUSH    HL
        LD      DE,SYM_TYPE
        ADD     HL,DE
        LD      A,(HL)
        POP     HL

        POP     BC
        POP     DE
        POP     DE              ; Balance stack from .search_loop
        SCF                     ; Set carry for found
        RET

;----------------------------------------------------------------------
; SYM_GET_VALUE - Get value of a variable
;
; Input:  HL = pointer to symbol entry
; Output: HL = value
;----------------------------------------------------------------------
SYM_GET_VALUE:
        PUSH    DE
        LD      DE,SYM_ADDR
        ADD     HL,DE
        LD      E,(HL)
        INC     HL
        LD      D,(HL)          ; DE = variable address
        EX      DE,HL
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        EX      DE,HL           ; HL = value
        POP     DE
        RET

;----------------------------------------------------------------------
; SYM_SET_VALUE - Set value of a variable
;
; Input:  HL = pointer to symbol entry
;         DE = value to set
;----------------------------------------------------------------------
SYM_SET_VALUE:
        PUSH    BC
        LD      BC,SYM_ADDR
        ADD     HL,BC
        LD      C,(HL)
        INC     HL
        LD      B,(HL)          ; BC = variable address
        LD      H,B
        LD      L,C
        LD      (HL),E
        INC     HL
        LD      (HL),D
        POP     BC
        RET

;----------------------------------------------------------------------
; SYM_PUSH_SCOPE - Enter a new scope level
;----------------------------------------------------------------------
SYM_PUSH_SCOPE:
        LD      A,(SYM_SCOPE_LVL)
        INC     A
        LD      (SYM_SCOPE_LVL),A
        RET

;----------------------------------------------------------------------
; SYM_POP_SCOPE - Leave current scope, remove local symbols
;----------------------------------------------------------------------
SYM_POP_SCOPE:
        LD      A,(SYM_SCOPE_LVL)
        OR      A
        RET     Z               ; Already at global scope

        LD      B,A             ; B = current scope level
        DEC     A
        LD      (SYM_SCOPE_LVL),A

        ; Remove symbols at scope level B
        LD      A,(SYM_COUNT)
        OR      A
        RET     Z               ; No symbols

        LD      C,A             ; C = symbol count
        LD      HL,SYM_TABLE

.check_loop:
        PUSH    HL
        LD      DE,SYM_SCOPE
        ADD     HL,DE
        LD      A,(HL)
        POP     HL

        CP      B               ; At scope being removed?
        JR      NZ,.next_sym

        ; Remove this symbol by decrementing count
        ; (Simple approach - doesn't compact table)
        LD      A,(SYM_COUNT)
        DEC     A
        LD      (SYM_COUNT),A

.next_sym:
        LD      DE,SYM_ENTRY_SIZE
        ADD     HL,DE
        DEC     C
        JR      NZ,.check_loop
        RET

;======================================================================
; Expression Stack Routines
;======================================================================

;----------------------------------------------------------------------
; EXPR_PUSH - Push value onto expression stack
;
; Input:  HL = value to push
; Output: CF = 0 if stack overflow
;----------------------------------------------------------------------
EXPR_PUSH:
        PUSH    DE
        LD      DE,(EXPR_SP)

        ; Check for overflow
        PUSH    HL
        LD      HL,EXPR_STACK_END
        OR      A
        SBC     HL,DE
        POP     HL
        JR      C,.overflow
        JR      Z,.overflow

        ; Push value
        EX      DE,HL
        LD      (HL),E
        INC     HL
        LD      (HL),D
        INC     HL
        LD      (EXPR_SP),HL
        EX      DE,HL

        POP     DE
        SCF                     ; Success
        RET

.overflow:
        POP     DE
        OR      A               ; Clear carry - overflow
        RET

;----------------------------------------------------------------------
; EXPR_POP - Pop value from expression stack
;
; Output: HL = popped value
;         CF = 0 if stack underflow
;----------------------------------------------------------------------
EXPR_POP:
        PUSH    DE
        LD      HL,(EXPR_SP)

        ; Check for underflow
        LD      DE,EXPR_STACK
        OR      A
        SBC     HL,DE
        JR      C,.underflow
        JR      Z,.underflow

        ; Pop value
        LD      HL,(EXPR_SP)
        DEC     HL
        LD      D,(HL)
        DEC     HL
        LD      E,(HL)
        LD      (EXPR_SP),HL
        EX      DE,HL

        POP     DE
        SCF                     ; Success
        RET

.underflow:
        LD      HL,0
        POP     DE
        OR      A               ; Clear carry - underflow
        RET

;----------------------------------------------------------------------
; EXPR_PEEK - Peek at top of expression stack without popping
;
; Output: HL = top value
;----------------------------------------------------------------------
EXPR_PEEK:
        LD      HL,(EXPR_SP)
        DEC     HL
        LD      D,(HL)
        DEC     HL
        LD      E,(HL)
        EX      DE,HL
        RET

;======================================================================
; 16-bit Signed Arithmetic
;======================================================================

;----------------------------------------------------------------------
; MATH_NEG - Negate HL (two's complement)
;
; Input:  HL = value
; Output: HL = -HL
;----------------------------------------------------------------------
MATH_NEG:
        PUSH    AF
        LD      A,H
        CPL
        LD      H,A
        LD      A,L
        CPL
        LD      L,A
        INC     HL
        POP     AF
        RET

;----------------------------------------------------------------------
; MATH_ABS - Absolute value of HL
;
; Input:  HL = signed value
; Output: HL = |HL|
;         CF = 1 if was negative
;----------------------------------------------------------------------
MATH_ABS:
        BIT     7,H             ; Check sign bit
        RET     Z               ; Already positive
        CALL    MATH_NEG
        SCF
        RET

;----------------------------------------------------------------------
; MATH_MUL - Signed 16x16 multiply
;
; Input:  HL = multiplicand
;         DE = multiplier
; Output: HL = low 16 bits of product
;         (Overflow not checked)
;----------------------------------------------------------------------
MATH_MUL:
        PUSH    BC

        ; Handle signs
        LD      A,H
        XOR     D               ; A bit 7 = sign of result
        PUSH    AF

        ; Make both positive
        BIT     7,H
        CALL    NZ,MATH_NEG
        BIT     7,D
        JR      Z,.de_pos
        PUSH    HL
        EX      DE,HL
        CALL    MATH_NEG
        EX      DE,HL
        POP     HL
.de_pos:

        ; Unsigned multiply: HL = HL * DE
        LD      B,H
        LD      C,L             ; BC = multiplicand
        LD      HL,0            ; HL = result

        LD      A,16            ; 16 bits
.mul_loop:
        ADD     HL,HL           ; Shift result left
        EX      DE,HL
        ADD     HL,HL           ; Shift multiplier left
        EX      DE,HL
        JR      NC,.no_add
        ADD     HL,BC           ; Add multiplicand if bit was 1
.no_add:
        DEC     A
        JR      NZ,.mul_loop

        ; Apply sign
        POP     AF
        BIT     7,A
        CALL    NZ,MATH_NEG

        POP     BC
        RET

;----------------------------------------------------------------------
; MATH_DIV - Signed 16/16 divide
;
; Input:  HL = dividend
;         DE = divisor
; Output: HL = quotient
;         DE = remainder
;         CF = 1 if divide by zero
;----------------------------------------------------------------------
MATH_DIV:
        ; Check for divide by zero
        LD      A,D
        OR      E
        JR      NZ,.not_zero
        SCF                     ; Divide by zero error
        RET

.not_zero:
        PUSH    BC

        ; Handle signs
        LD      A,H
        PUSH    AF              ; Save dividend sign for remainder
        XOR     D               ; A bit 7 = sign of quotient
        PUSH    AF

        ; Make both positive
        BIT     7,H
        CALL    NZ,MATH_NEG
        BIT     7,D
        JR      Z,.de_pos
        PUSH    HL
        EX      DE,HL
        CALL    MATH_NEG
        EX      DE,HL
        POP     HL
.de_pos:

        ; Unsigned divide
        LD      B,H
        LD      C,L             ; BC = dividend
        LD      HL,0            ; HL = remainder

        LD      A,16            ; 16 bits
.div_loop:
        ; Shift dividend left into remainder
        SLA     C
        RL      B
        ADC     HL,HL

        ; Try to subtract divisor
        OR      A
        SBC     HL,DE
        JR      NC,.div_ok
        ADD     HL,DE           ; Restore remainder
        JR      .div_next
.div_ok:
        INC     C               ; Set quotient bit
.div_next:
        DEC     A
        JR      NZ,.div_loop

        ; BC = quotient, HL = remainder
        EX      DE,HL           ; DE = remainder
        LD      H,B
        LD      L,C             ; HL = quotient

        ; Apply quotient sign
        POP     AF
        BIT     7,A
        CALL    NZ,MATH_NEG

        ; Apply remainder sign (same as dividend)
        POP     AF
        BIT     7,A
        JR      Z,.rem_pos
        PUSH    HL
        EX      DE,HL
        CALL    MATH_NEG
        EX      DE,HL
        POP     HL
.rem_pos:

        POP     BC
        OR      A               ; Clear carry (success)
        RET

;----------------------------------------------------------------------
; MATH_MOD - Signed modulo (remainder)
;
; Input:  HL = dividend
;         DE = divisor
; Output: HL = remainder
;         CF = 1 if divide by zero
;----------------------------------------------------------------------
MATH_MOD:
        CALL    MATH_DIV
        RET     C               ; Return on error
        EX      DE,HL           ; HL = remainder
        RET

;======================================================================
; Comparison Routines
;======================================================================

;----------------------------------------------------------------------
; MATH_CMP - Compare HL with DE (signed)
;
; Input:  HL, DE = values to compare
; Output: Z if HL = DE
;         C if HL < DE (signed)
;         NC if HL >= DE (signed)
;----------------------------------------------------------------------
MATH_CMP:
        ; For signed comparison, we need to handle the sign bit specially
        LD      A,H
        XOR     D               ; Check if signs differ
        JP      M,.diff_signs

        ; Same signs - regular comparison works
        OR      A
        SBC     HL,DE
        ADD     HL,DE           ; Restore HL
        RET

.diff_signs:
        ; Different signs - negative is less than positive
        BIT     7,H             ; Is HL negative?
        JR      Z,.hl_pos
        SCF                     ; HL < DE
        RET
.hl_pos:
        OR      A               ; HL >= DE (clear carry)
        RET

;----------------------------------------------------------------------
; CMP_EQ - HL == DE
; Output: HL = 1 if true, 0 if false
;----------------------------------------------------------------------
CMP_EQ:
        OR      A
        SBC     HL,DE
        LD      HL,0
        RET     NZ
        INC     HL
        RET

;----------------------------------------------------------------------
; CMP_NE - HL <> DE
;----------------------------------------------------------------------
CMP_NE:
        OR      A
        SBC     HL,DE
        LD      HL,1
        RET     NZ
        DEC     HL
        RET

;----------------------------------------------------------------------
; CMP_LT - HL < DE (signed)
;----------------------------------------------------------------------
CMP_LT:
        CALL    MATH_CMP
        LD      HL,0
        RET     NC
        INC     HL
        RET

;----------------------------------------------------------------------
; CMP_GT - HL > DE (signed)
;----------------------------------------------------------------------
CMP_GT:
        EX      DE,HL
        JP      CMP_LT

;----------------------------------------------------------------------
; CMP_LE - HL <= DE (signed)
;----------------------------------------------------------------------
CMP_LE:
        CALL    CMP_GT
        LD      A,L
        XOR     1               ; Invert result
        LD      L,A
        RET

;----------------------------------------------------------------------
; CMP_GE - HL >= DE (signed)
;----------------------------------------------------------------------
CMP_GE:
        CALL    CMP_LT
        LD      A,L
        XOR     1               ; Invert result
        LD      L,A
        RET
