;======================================================================
; Tiny Pascal Interpreter for RetroShield Z80
;
; A minimal Pascal interpreter running on Z80 with MC6850 ACIA serial
;
; Memory Map:
;   ROM: $0000-$1FFF (8KB max)
;   RAM: $2000-$37FF (6KB)
;
; MC6850 ACIA I/O Ports:
;   $80 - Control/Status register
;   $81 - Data register
;======================================================================

        DEVICE  NOSLOT64K
        OUTPUT  "pascal.z80.bin"

;----------------------------------------------------------------------
; Constants
;----------------------------------------------------------------------

; MC6850 ACIA ports (directly match Arduino emulation)
ACIA_CTRL       EQU     $80     ; Control/Status register
ACIA_DATA       EQU     $81     ; Data register

; ACIA Status bits
ACIA_RDRF       EQU     $01     ; Receive Data Register Full (bit 0)
ACIA_TDRE       EQU     $02     ; Transmit Data Register Empty (bit 1)

; Memory layout
RAM_START       EQU     $2000
RAM_END         EQU     $37FF
STACK_TOP       EQU     $37FF

; Input buffer (in RAM)
INPUT_BUFFER    EQU     RAM_START + $0100
INPUT_BUF_SIZE  EQU     128

; ASCII characters
CR              EQU     $0D
LF              EQU     $0A

;======================================================================
; Reset Vector
;======================================================================
        ORG     $0000

RESET:
        DI                      ; Disable interrupts
        JP      INIT            ; Jump to initialization

        DS      $0008 - $, 0    ; Pad to RST 08H

;----------------------------------------------------------------------
; RST 08H - Character output (convenience vector)
;----------------------------------------------------------------------
RST08:
        JP      PUTCHAR

        DS      $0010 - $, 0    ; Pad to RST 10H

;----------------------------------------------------------------------
; RST 10H - Character input (convenience vector)
;----------------------------------------------------------------------
RST10:
        JP      GETCHAR

        DS      $0018 - $, 0    ; Pad to RST 18H

;----------------------------------------------------------------------
; RST 18H - Check input ready (convenience vector)
;----------------------------------------------------------------------
RST18:
        JP      CHKCHAR

        DS      $0038 - $, 0    ; Pad to RST 38H

;----------------------------------------------------------------------
; RST 38H - Interrupt handler (for serial RX interrupt)
;----------------------------------------------------------------------
RST38:
        RETI                    ; Return from interrupt (not used yet)

        DS      $0040 - $, 0    ; Pad to INIT

;======================================================================
; Initialization
;======================================================================

INIT:
        ; Initialize stack pointer
        LD      SP,STACK_TOP

        ; Initialize ACIA
        CALL    ACIA_INIT

        ; Initialize runtime (symbol table, expression stack)
        CALL    SYM_INIT

        ; Print banner
        LD      HL,MSG_BANNER
        CALL    PRINT_STRING

        ; Main loop - read line, parse expression, display result
MAIN_LOOP:
        ; Print prompt
        LD      HL,MSG_PROMPT
        CALL    PRINT_STRING

        ; Read a line of input
        CALL    READ_LINE

        ; If empty line, just loop
        LD      HL,INPUT_BUFFER
        LD      A,(HL)
        OR      A
        JR      Z,MAIN_LOOP

        ; Check for special commands
        CALL    CHECK_COMMANDS
        JR      Z,MAIN_LOOP     ; Command was handled

        ; Initialize lexer with input
        LD      HL,INPUT_BUFFER
        CALL    LEX_INIT

        ; Parse and evaluate expression
        CALL    PARSE_EXPR_LINE

        ; Check for error
        OR      A
        JR      NZ,.show_error

        ; Display result
        LD      HL,MSG_EQUALS
        CALL    PRINT_STRING

        ; Check if result is float or integer
        LD      A,(EXPR_TYPE)
        OR      A
        JR      NZ,.print_float

        ; Integer result
        LD      HL,(EXPR_RESULT)

        ; Check if negative for signed display
        BIT     7,H
        JR      Z,.positive

        ; Negative number
        LD      A,'-'
        CALL    PUTCHAR
        CALL    MATH_NEG

.positive:
        CALL    PRINT_DEC_HL
        JR      .print_done

.print_float:
        ; Float result - load from saved EXPR_FLOAT into FAC
        LD      HL,EXPR_FLOAT
        CALL    FP_LOAD_FAC
        CALL    FP_PRINT

.print_done:
        CALL    PRINT_CRLF
        JR      MAIN_LOOP

.show_error:
        CALL    PARSE_SHOW_ERROR
        JR      MAIN_LOOP

;----------------------------------------------------------------------
; CHECK_COMMANDS - Check for special commands
;
; Input:  INPUT_BUFFER contains input
; Output: Z flag set if command was handled
;----------------------------------------------------------------------
CHECK_COMMANDS:
        LD      HL,INPUT_BUFFER

        ; Check for VAR command
        LD      DE,CMD_VAR
        CALL    STR_STARTS_WITH
        JR      Z,.do_var

        ; Check for LIST command
        LD      DE,CMD_LIST
        CALL    STR_STARTS_WITH
        JP      Z,.do_list

        ; Check for RUN command
        LD      DE,CMD_RUN
        CALL    STR_STARTS_WITH
        JP      Z,.do_run

        ; Check for NEW command
        LD      DE,CMD_NEW
        CALL    STR_STARTS_WITH
        JP      Z,.do_new

        ; Check for EXEC command
        LD      DE,CMD_EXEC
        CALL    STR_STARTS_WITH
        JP      Z,.do_exec

        ; Check for ENTER command
        LD      DE,CMD_ENTER
        CALL    STR_STARTS_WITH
        JP      Z,.do_enter

        ; Check for PLIST command
        LD      DE,CMD_PLIST
        CALL    STR_STARTS_WITH
        JP      Z,.do_plist

        ; Check for HELP command
        LD      DE,CMD_HELP
        CALL    STR_STARTS_WITH
        JP      Z,.do_help

        ; Not a command
        OR      1               ; Clear Z flag
        RET

.do_var:
        ; VAR x = value - create variable
        ; Skip "VAR "
        LD      HL,INPUT_BUFFER+4
        CALL    SKIP_SPACES

        ; Parse variable name
        CALL    LEX_INIT
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      NZ,.var_syntax_err

        ; Save name
        LD      HL,LEX_IDENT
        PUSH    HL

        ; Expect = or :=
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_EQ
        JR      Z,.var_got_eq
        CP      TOK_ASSIGN
        JR      NZ,.var_syntax_err2
.var_got_eq:

        ; Parse initial value
        CALL    LEX_NEXT
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.var_parse_err

        ; Add variable
        POP     HL              ; HL = name
        LD      BC,(EXPR_RESULT)
        LD      A,SYM_INTEGER
        CALL    SYM_ADD
        JR      C,.var_ok

        ; Failed to add (duplicate or full)
        LD      HL,MSG_VAR_ERR
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

.var_ok:
        LD      HL,MSG_VAR_OK
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

.var_syntax_err2:
        POP     HL
.var_syntax_err:
        LD      HL,MSG_VAR_USAGE
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

.var_parse_err:
        POP     HL
        CALL    PARSE_SHOW_ERROR
        XOR     A               ; Set Z
        RET

.do_list:
        ; LIST - show all variables
        CALL    LIST_VARIABLES
        XOR     A               ; Set Z
        RET

.do_run:
        ; RUN statement - execute a Pascal statement
        ; Skip "RUN "
        LD      HL,INPUT_BUFFER+4
        CALL    SKIP_SPACES

        ; Initialize lexer at this position
        CALL    LEX_INIT
        CALL    LEX_NEXT

        ; Check for empty statement
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        JR      Z,.run_done

        ; Parse and execute the statement
        CALL    PARSE_STATEMENT

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.run_error

.run_done:
        XOR     A               ; Set Z
        RET

.run_error:
        CALL    PARSE_SHOW_ERROR
        XOR     A               ; Set Z
        RET

.do_new:
        ; NEW - Clear program and variables
        CALL    PROG_INIT
        CALL    SYM_INIT
        LD      HL,MSG_NEW_OK
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

.do_exec:
        ; EXEC - Run the stored program
        CALL    PROG_RUN
        XOR     A               ; Set Z
        RET

.do_enter:
        ; ENTER - Enter program entry mode
        LD      HL,MSG_ENTER_MODE
        CALL    PRINT_STRING

        ; Initialize program buffer
        CALL    PROG_INIT

.enter_loop:
        ; Prompt
        LD      A,'.'
        CALL    PUTCHAR
        LD      A,' '
        CALL    PUTCHAR

        ; Read line
        CALL    READ_LINE

        ; Check for empty line (exit)
        LD      HL,INPUT_BUFFER
        LD      A,(HL)
        OR      A
        JR      Z,.enter_done

        ; Add line to program
        LD      HL,INPUT_BUFFER
        CALL    PROG_ADD_LINE
        JR      C,.enter_loop

        ; Out of space
        LD      HL,MSG_PROG_FULL
        CALL    PRINT_STRING

.enter_done:
        LD      HL,MSG_ENTER_DONE
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

.do_plist:
        ; PLIST - List the stored program
        CALL    PROG_LIST
        XOR     A               ; Set Z
        RET

.do_help:
        ; HELP - Show available commands
        LD      HL,MSG_HELP
        CALL    PRINT_STRING
        XOR     A               ; Set Z
        RET

;----------------------------------------------------------------------
; LIST_VARIABLES - Display all defined variables
;----------------------------------------------------------------------
LIST_VARIABLES:
        LD      A,(SYM_COUNT)
        OR      A
        JR      NZ,.has_vars
        LD      HL,MSG_NO_VARS
        JP      PRINT_STRING

.has_vars:
        LD      B,A             ; B = count
        LD      HL,SYM_TABLE

.list_loop:
        PUSH    BC
        PUSH    HL

        ; Print name
        CALL    PRINT_STRING    ; Name is at start of entry

        ; Print " = "
        LD      HL,MSG_EQUALS
        CALL    PRINT_STRING

        ; Get value
        POP     HL
        PUSH    HL
        CALL    SYM_GET_VALUE

        ; Print value (signed)
        BIT     7,H
        JR      Z,.list_pos
        LD      A,'-'
        CALL    PUTCHAR
        CALL    MATH_NEG
.list_pos:
        CALL    PRINT_DEC_HL
        CALL    PRINT_CRLF

        ; Next entry
        POP     HL
        LD      DE,SYM_ENTRY_SIZE
        ADD     HL,DE
        POP     BC
        DJNZ    .list_loop
        RET

;----------------------------------------------------------------------
; STR_STARTS_WITH - Check if string starts with prefix
;
; Input:  HL = string
;         DE = prefix
; Output: Z if matches
;----------------------------------------------------------------------
STR_STARTS_WITH:
        PUSH    HL
        PUSH    DE

.loop:
        LD      A,(DE)
        OR      A               ; End of prefix?
        JR      Z,.match

        ; Compare (case insensitive)
        LD      C,A
        LD      A,(HL)
        CALL    TO_UPPER
        LD      B,A
        LD      A,C
        CALL    TO_UPPER
        CP      B
        JR      NZ,.no_match

        INC     HL
        INC     DE
        JR      .loop

.match:
        POP     DE
        POP     HL
        XOR     A               ; Set Z
        RET

.no_match:
        POP     DE
        POP     HL
        OR      1               ; Clear Z
        RET

;----------------------------------------------------------------------
; SKIP_SPACES - Skip whitespace in string
;
; Input:  HL = string pointer
; Output: HL = pointer to first non-space
;----------------------------------------------------------------------
SKIP_SPACES:
        LD      A,(HL)
        CP      ' '
        RET     NZ
        CP      $09             ; Tab
        RET     NZ
        INC     HL
        JR      SKIP_SPACES

;----------------------------------------------------------------------
; Commands and messages
;----------------------------------------------------------------------
CMD_VAR:        DB      "VAR ",0
CMD_LIST:       DB      "LIST",0
CMD_RUN:        DB      "RUN ",0
CMD_NEW:        DB      "NEW",0
CMD_EXEC:       DB      "EXEC",0
CMD_ENTER:      DB      "ENTER",0
CMD_PLIST:      DB      "PLIST",0
CMD_HELP:       DB      "HELP",0

MSG_EQUALS:     DB      " = ",0
MSG_VAR_OK:     DB      "OK",CR,LF,0
MSG_VAR_ERR:    DB      "Variable error",CR,LF,0
MSG_VAR_USAGE:  DB      "Usage: VAR name = value",CR,LF,0
MSG_NO_VARS:    DB      "No variables defined",CR,LF,0
MSG_NEW_OK:     DB      "Program cleared",CR,LF,0
MSG_ENTER_MODE: DB      "Enter program (blank line to end):",CR,LF,0
MSG_ENTER_DONE: DB      "Done",CR,LF,0
MSG_PROG_FULL:  DB      "Program buffer full",CR,LF,0
MSG_HELP:       DB      "Commands:",CR,LF
                DB      "  VAR x = n  Create variable",CR,LF
                DB      "  LIST       Show variables",CR,LF
                DB      "  RUN stmt   Execute statement",CR,LF
                DB      "  NEW        Clear all",CR,LF
                DB      "  ENTER      Enter program",CR,LF
                DB      "  PLIST      List program",CR,LF
                DB      "  EXEC       Run program",CR,LF
                DB      "  HELP       This help",CR,LF
                DB      "Or type expression",CR,LF,0

;----------------------------------------------------------------------
; READ_LINE - Read a line of input into INPUT_BUFFER
;
; Supports backspace for editing
; Terminates on CR, null-terminates the buffer
;----------------------------------------------------------------------
READ_LINE:
        LD      HL,INPUT_BUFFER
        LD      B,0             ; Character count

        ; Skip any leading CR or LF (from previous line's CR+LF)
.skip_leading:
        CALL    GETCHAR
        CP      CR
        JR      Z,.skip_leading
        CP      LF
        JR      Z,.skip_leading
        ; Got a real character - fall through with it in A
        JR      .got_char

.loop:
        CALL    GETCHAR

.got_char:
        LD      D,A             ; Save character in D

        ; Check for Enter (CR or LF)
        CP      CR
        JR      Z,.done
        CP      LF
        JR      Z,.done

        ; Check for Backspace (BS or DEL)
        CP      $08             ; Backspace
        JR      Z,.backspace
        CP      $7F             ; Delete
        JR      Z,.backspace

        ; Check if buffer full
        LD      A,B
        CP      INPUT_BUF_SIZE-1
        JR      NC,.loop        ; Ignore if full

        ; Store character
        LD      A,D             ; Restore character
        LD      (HL),A
        INC     HL
        INC     B

        ; Echo character
        CALL    PUTCHAR
        JR      .loop

.backspace:
        ; Check if anything to delete
        LD      A,B
        OR      A
        JR      Z,.loop         ; Nothing to delete

        ; Move back
        DEC     HL
        DEC     B

        ; Echo backspace-space-backspace to erase character
        LD      A,$08
        CALL    PUTCHAR
        LD      A,' '
        CALL    PUTCHAR
        LD      A,$08
        CALL    PUTCHAR
        JR      .loop

.done:
        ; Null terminate
        LD      (HL),0

        ; Echo CR LF
        LD      A,CR
        CALL    PUTCHAR
        LD      A,LF
        CALL    PUTCHAR
        RET

;======================================================================
; MC6850 ACIA Driver
;======================================================================

;----------------------------------------------------------------------
; ACIA_INIT - Initialize the MC6850
;
; The Arduino emulates this chip, so we just need to set control bits
;----------------------------------------------------------------------
ACIA_INIT:
        LD      A,$03           ; Master reset
        OUT     (ACIA_CTRL),A
        LD      A,$16           ; 8N1, /64 divider, RTS low, no TX IRQ
        OUT     (ACIA_CTRL),A
        RET

;----------------------------------------------------------------------
; PUTCHAR - Output character in A to serial
;
; Input:  A = character to output
; Output: None
; Destroys: Flags
;----------------------------------------------------------------------
PUTCHAR:
        PUSH    AF              ; Save character
.wait:
        IN      A,(ACIA_CTRL)   ; Read status
        AND     ACIA_TDRE       ; Transmit register empty?
        JR      Z,.wait         ; No, wait
        POP     AF              ; Restore character
        OUT     (ACIA_DATA),A   ; Send it
        RET

;----------------------------------------------------------------------
; GETCHAR - Get character from serial (blocking)
;
; Input:  None
; Output: A = received character
; Destroys: Flags
;----------------------------------------------------------------------
GETCHAR:
        IN      A,(ACIA_CTRL)   ; Read status
        AND     ACIA_RDRF       ; Receive register full?
        JR      Z,GETCHAR       ; No, wait
        IN      A,(ACIA_DATA)   ; Read character
        RET

;----------------------------------------------------------------------
; CHKCHAR - Check if character available (non-blocking)
;
; Input:  None
; Output: Z flag = 1 if no character, Z flag = 0 if character ready
; Destroys: A
;----------------------------------------------------------------------
CHKCHAR:
        IN      A,(ACIA_CTRL)   ; Read status
        AND     ACIA_RDRF       ; Check receive flag
        RET                     ; Z=1 means no char, Z=0 means char ready

;======================================================================
; String Output Routines
;======================================================================

;----------------------------------------------------------------------
; PRINT_STRING - Print null-terminated string
;
; Input:  HL = pointer to null-terminated string
; Output: None
; Destroys: A, HL
;----------------------------------------------------------------------
PRINT_STRING:
        LD      A,(HL)          ; Get character
        OR      A               ; Is it null?
        RET     Z               ; Yes, done
        CALL    PUTCHAR         ; No, print it
        INC     HL              ; Next character
        JR      PRINT_STRING    ; Continue

;----------------------------------------------------------------------
; PRINT_CRLF - Print carriage return and line feed
;----------------------------------------------------------------------
PRINT_CRLF:
        LD      A,CR
        CALL    PUTCHAR
        LD      A,LF
        CALL    PUTCHAR
        RET

;----------------------------------------------------------------------
; PRINT_SPACE - Print a space
;----------------------------------------------------------------------
PRINT_SPACE:
        LD      A,' '
        JP      PUTCHAR

;----------------------------------------------------------------------
; PRINT_HEX_A - Print A register as 2 hex digits
;
; Input:  A = byte to print
; Output: None
; Destroys: A, B
;----------------------------------------------------------------------
PRINT_HEX_A:
        PUSH    AF
        RRCA                    ; Shift high nibble to low
        RRCA
        RRCA
        RRCA
        CALL    .nibble         ; Print high nibble
        POP     AF
        CALL    .nibble         ; Print low nibble
        RET

.nibble:
        AND     $0F             ; Mask low nibble
        CP      10              ; Is it 0-9?
        JR      C,.digit
        ADD     A,'A'-10        ; Convert to A-F
        JR      .out
.digit:
        ADD     A,'0'           ; Convert to 0-9
.out:
        JP      PUTCHAR

;----------------------------------------------------------------------
; PRINT_HEX_HL - Print HL register as 4 hex digits
;
; Input:  HL = word to print
; Output: None
; Destroys: A
;----------------------------------------------------------------------
PRINT_HEX_HL:
        LD      A,H
        CALL    PRINT_HEX_A
        LD      A,L
        JP      PRINT_HEX_A

;----------------------------------------------------------------------
; PRINT_DEC_HL - Print HL as unsigned decimal number
;
; Input:  HL = 16-bit unsigned value
; Output: None
; Destroys: A, BC, DE, HL
;----------------------------------------------------------------------
PRINT_DEC_HL:
        LD      BC,-10000
        CALL    .digit1
        LD      BC,-1000
        CALL    .digit1
        LD      BC,-100
        CALL    .digit1
        LD      C,-10
        CALL    .digit1
        LD      C,-1

.digit1:
        LD      A,'0'-1
.digit2:
        INC     A
        ADD     HL,BC
        JR      C,.digit2
        SBC     HL,BC           ; Restore HL
        JP      PUTCHAR

;----------------------------------------------------------------------
; PRINT_DEC_HL_NOLZ - Print HL as decimal, suppress leading zeros
;
; Input:  HL = 16-bit unsigned value
; Output: None
; Destroys: A, BC, DE, HL
;----------------------------------------------------------------------
PRINT_DEC_HL_NOLZ:
        LD      D,0             ; D = nonzero printed flag
        LD      BC,-10000
        CALL    .nolz_dig
        LD      BC,-1000
        CALL    .nolz_dig
        LD      BC,-100
        CALL    .nolz_dig
        LD      C,-10
        CALL    .nolz_dig
        LD      C,-1
        JR      .nolz_last      ; Always print last digit

.nolz_dig:
        LD      A,'0'-1
.nolz_loop:
        INC     A
        ADD     HL,BC
        JR      C,.nolz_loop
        SBC     HL,BC
        ; A = digit
        CP      '0'
        JR      NZ,.nolz_print
        ; Zero digit - skip if D=0
        LD      E,A
        LD      A,D
        OR      A
        LD      A,E
        RET     Z               ; Skip leading zero
        JP      PUTCHAR
.nolz_print:
        LD      D,1             ; Mark nonzero printed
        JP      PUTCHAR

.nolz_last:
        LD      A,'0'-1
.nolz_last2:
        INC     A
        ADD     HL,BC
        JR      C,.nolz_last2
        JP      PUTCHAR

;======================================================================
; String Constants
;======================================================================

MSG_BANNER:
        DB      CR,LF
        DB      "Retro Pascal v0.1.3",CR,LF
        DB      "For RetroShield Z80",CR,LF
        DB      "(Expression Eval Mode)",CR,LF
        DB      CR,LF,0

MSG_PROMPT:
        DB      "> ",0

MSG_ERROR:
        DB      "Error",CR,LF,0

MSG_TOKEN:
        DB      " [",0
MSG_TOKEN_END:
        DB      "] ",0

;----------------------------------------------------------------------
; PRINT_TOKEN - Display token information for debugging
;
; Reads LEX_TOKEN, LEX_VALUE, LEX_IDENT and prints appropriate output
;----------------------------------------------------------------------
PRINT_TOKEN:
        LD      A,(LEX_TOKEN)

        ; Check for EOF
        OR      A
        JR      NZ,.not_eof
        LD      HL,MSG_TK_EOF
        JP      PRINT_STRING

.not_eof:
        ; Check for integer
        CP      TOK_INTEGER
        JR      NZ,.not_int
        LD      HL,MSG_TOKEN
        CALL    PRINT_STRING
        LD      HL,MSG_TK_INT
        CALL    PRINT_STRING
        LD      A,':'
        CALL    PUTCHAR
        LD      HL,(LEX_VALUE)
        CALL    PRINT_DEC_HL
        LD      HL,MSG_TOKEN_END
        JP      PRINT_STRING

.not_int:
        ; Check for identifier
        CP      TOK_IDENT
        JR      NZ,.not_ident
        LD      HL,MSG_TOKEN
        CALL    PRINT_STRING
        LD      HL,MSG_TK_ID
        CALL    PRINT_STRING
        LD      A,':'
        CALL    PUTCHAR
        LD      HL,LEX_IDENT
        CALL    PRINT_STRING
        LD      HL,MSG_TOKEN_END
        JP      PRINT_STRING

.not_ident:
        ; Check for string
        CP      TOK_STRING
        JR      NZ,.not_string
        LD      HL,MSG_TOKEN
        CALL    PRINT_STRING
        LD      HL,MSG_TK_STR
        CALL    PRINT_STRING
        LD      A,':'
        CALL    PUTCHAR
        LD      A,''''
        CALL    PUTCHAR
        LD      HL,LEX_STRING_BUF
        CALL    PRINT_STRING
        LD      A,''''
        CALL    PUTCHAR
        LD      HL,MSG_TOKEN_END
        JP      PRINT_STRING

.not_string:
        ; Check for error
        CP      TOK_ERROR
        JR      NZ,.not_error
        LD      HL,MSG_TK_ERR
        JP      PRINT_STRING

.not_error:
        ; Keywords and operators - just print token number
        LD      HL,MSG_TOKEN
        CALL    PRINT_STRING
        LD      A,(LEX_TOKEN)
        CALL    PRINT_HEX_A
        LD      HL,MSG_TOKEN_END
        JP      PRINT_STRING

MSG_TK_EOF:     DB      " <EOF>",CR,LF,0
MSG_TK_INT:     DB      "INT",0
MSG_TK_ID:      DB      "ID",0
MSG_TK_STR:     DB      "STR",0
MSG_TK_ERR:     DB      " <ERROR>",CR,LF,0

;======================================================================
; Include Modules
;======================================================================

        INCLUDE "lexer.z80.asm"
        INCLUDE "float.z80.asm"
        INCLUDE "runtime.z80.asm"
        INCLUDE "parser.z80.asm"
        INCLUDE "statements.z80.asm"
        INCLUDE "program.z80.asm"

;======================================================================
; End of ROM
;======================================================================

ROM_END_MARKER:

        END     RESET
