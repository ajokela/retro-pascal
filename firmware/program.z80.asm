;======================================================================
; PROGRAM MODULE - Program structure parser for Pascal
;
; This module handles the top-level program structure:
;   program = PROGRAM name ; [var_section] [proc_section] block .
;   var_section = VAR var_decl { ; var_decl }
;   var_decl = ident { , ident } : type
;   proc_section = { PROCEDURE ident ; block ; }
;   block = BEGIN statement { ; statement } END
;======================================================================

;----------------------------------------------------------------------
; Program Storage (PROG_BUFFER, etc. defined in statements.z80.asm)
;----------------------------------------------------------------------
PROG_LINES      EQU     RAM_START + $02F4   ; Line count (2 bytes)
PROG_WRITE_PTR  EQU     RAM_START + $02F6   ; Write position for ENTER (2 bytes)

;======================================================================
; PARSE_PROGRAM - Parse a complete Pascal program
;
; Input:  LEX_PTR points to program text
; Output: A = 0 if success, error code if failed
;======================================================================
PARSE_PROGRAM:
        ; Clear error state
        XOR     A
        LD      (PARSE_ERROR),A

        ; Clear symbol table for new program
        CALL    SYM_INIT

        ; Get first token
        CALL    LEX_NEXT

        ; Check for PROGRAM keyword (optional)
        LD      A,(LEX_TOKEN)
        CP      TOK_PROGRAM
        JR      NZ,.no_program_header

        ; PROGRAM name ;
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JP      NZ,.syntax_error

        ; Expect semicolon
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_SEMI
        JP      NZ,.syntax_error

        CALL    LEX_NEXT

.no_program_header:
        ; Check for VAR section
        LD      A,(LEX_TOKEN)
        CP      TOK_VAR
        JR      NZ,.no_var_section

        CALL    PARSE_VAR_SECTION
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

.no_var_section:
        ; Check for PROCEDURE section
        LD      A,(LEX_TOKEN)
        CP      TOK_PROCEDURE
        JR      NZ,.no_proc_section

        CALL    PARSE_PROC_SECTION
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

.no_proc_section:
        ; Expect BEGIN (main block)
        LD      A,(LEX_TOKEN)
        CP      TOK_BEGIN
        JP      NZ,.syntax_error

        ; Parse main compound statement
        CALL    PARSE_COMPOUND

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Expect period at end
        LD      A,(LEX_TOKEN)
        CP      TOK_PERIOD
        JR      Z,.done

        ; No period is OK for interactive
.done:
        XOR     A
        RET

.syntax_error:
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

;======================================================================
; PARSE_VAR_SECTION - Parse VAR declarations
;
; var_section = VAR var_decl { ; var_decl }
; var_decl = ident { , ident } : type
;======================================================================
PARSE_VAR_SECTION:
        ; Skip VAR keyword
        CALL    LEX_NEXT

.var_loop:
        ; Parse one variable declaration
        CALL    PARSE_VAR_DECL

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Check for semicolon
        LD      A,(LEX_TOKEN)
        CP      TOK_SEMI
        RET     NZ              ; Done with VAR section

        ; Get next token and check if more declarations
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      Z,.var_loop

        ; Not an identifier - done with VAR section
        RET

;----------------------------------------------------------------------
; PARSE_VAR_DECL - Parse a single variable declaration
;
; var_decl = ident { , ident } : type
;----------------------------------------------------------------------
PARSE_VAR_DECL:
        ; First must be identifier
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JP      NZ,.syntax_err

        ; Save identifiers on a temp list
        LD      HL,TEMP_IDENTS
        LD      (TEMP_PTR),HL
        LD      A,0
        LD      (TEMP_COUNT),A

.ident_loop:
        ; Copy identifier name
        LD      HL,(TEMP_PTR)
        EX      DE,HL           ; DE = destination
        LD      HL,LEX_IDENT    ; HL = source
        LD      BC,16           ; Max name length
        LDIR

        ; Update temp pointer and count
        LD      HL,(TEMP_PTR)
        LD      BC,16
        ADD     HL,BC
        LD      (TEMP_PTR),HL

        LD      A,(TEMP_COUNT)
        INC     A
        LD      (TEMP_COUNT),A

        ; Get next token
        CALL    LEX_NEXT

        ; Check for comma (more identifiers)
        LD      A,(LEX_TOKEN)
        CP      TOK_COMMA
        JR      NZ,.no_more_idents

        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      Z,.ident_loop
        JR      .syntax_err

.no_more_idents:
        ; Expect colon
        CP      TOK_COLON
        JR      NZ,.syntax_err

        ; Get type
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)

        ; Determine type code
        LD      B,SYM_INTEGER   ; Default to integer
        CP      TOK_INTEGER_T
        JR      Z,.got_type
        CP      TOK_BOOLEAN_T
        JR      Z,.got_type
        CP      TOK_CHAR_T
        JR      Z,.got_type
        JR      .syntax_err

.got_type:
        CALL    LEX_NEXT        ; Skip type keyword

        ; Now add all identifiers with this type
        LD      A,(TEMP_COUNT)
        OR      A
        RET     Z               ; No identifiers?

        LD      C,A             ; C = count
        LD      HL,TEMP_IDENTS

.add_loop:
        PUSH    HL
        PUSH    BC

        ; Add symbol: HL = name, A = type, BC = initial value
        LD      A,SYM_INTEGER
        LD      BC,0            ; Initial value = 0
        CALL    SYM_ADD
        JR      NC,.add_failed

        POP     BC
        POP     HL

        ; Move to next identifier
        LD      DE,16
        ADD     HL,DE
        DEC     C
        JR      NZ,.add_loop

        RET

.add_failed:
        POP     BC
        POP     HL
        ; Continue anyway - might be duplicate

        LD      DE,16
        ADD     HL,DE
        DEC     C
        JR      NZ,.add_loop
        RET

.syntax_err:
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

;----------------------------------------------------------------------
; Temporary storage for variable names
;----------------------------------------------------------------------
TEMP_IDENTS     EQU     RAM_START + $02C0   ; Space for 2 identifiers
TEMP_PTR        EQU     RAM_START + $02E4   ; Current position
TEMP_COUNT      EQU     RAM_START + $02E6   ; Count of identifiers

;======================================================================
; PARSE_PROC_SECTION - Parse PROCEDURE declarations
;======================================================================
PARSE_PROC_SECTION:
.proc_loop:
        LD      A,(LEX_TOKEN)
        CP      TOK_PROCEDURE
        RET     NZ              ; Done with procedures

        ; Skip PROCEDURE keyword
        CALL    LEX_NEXT

        ; Get procedure name
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      NZ,.proc_syntax

        ; For now, just skip the procedure - we don't execute it during parse
        ; TODO: Store procedure location for later execution

        ; Skip to semicolon
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_SEMI
        JR      NZ,.proc_syntax

        CALL    LEX_NEXT

        ; Skip the procedure body (compound statement)
        LD      A,(LEX_TOKEN)
        CP      TOK_BEGIN
        JR      NZ,.proc_syntax

        CALL    SKIP_COMPOUND

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Expect semicolon after procedure
        LD      A,(LEX_TOKEN)
        CP      TOK_SEMI
        JR      NZ,.proc_syntax

        CALL    LEX_NEXT
        JR      .proc_loop

.proc_syntax:
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

;======================================================================
; Program Storage Commands
;======================================================================

;----------------------------------------------------------------------
; PROG_INIT - Initialize program storage
;----------------------------------------------------------------------
PROG_INIT:
        LD      HL,PROG_BUFFER
        LD      (PROG_WRITE_PTR),HL
        LD      HL,0
        LD      (PROG_LINES),HL
        RET

;----------------------------------------------------------------------
; PROG_ADD_LINE - Add a line to program storage
;
; Input:  HL = pointer to line text (null-terminated)
; Output: Carry set if success, clear if out of space
;----------------------------------------------------------------------
PROG_ADD_LINE:
        PUSH    HL              ; Save source

        ; Check if we have space
        LD      DE,(PROG_WRITE_PTR)
        LD      HL,PROG_BUFFER + PROG_BUF_SIZE - 2
        OR      A
        SBC     HL,DE
        JR      C,.out_of_space
        JR      Z,.out_of_space

        ; Copy line
        POP     HL              ; HL = source
        LD      DE,(PROG_WRITE_PTR)

.copy_loop:
        LD      A,(HL)
        LD      (DE),A
        OR      A
        JR      Z,.line_done
        INC     HL
        INC     DE

        ; Check bounds
        PUSH    HL
        LD      HL,PROG_BUFFER + PROG_BUF_SIZE - 1
        OR      A
        SBC     HL,DE
        POP     HL
        JR      C,.out_of_space2
        JR      .copy_loop

.line_done:
        ; Add newline marker
        INC     DE
        LD      (PROG_WRITE_PTR),DE

        ; Increment line count
        LD      HL,(PROG_LINES)
        INC     HL
        LD      (PROG_LINES),HL

        SCF                     ; Success
        RET

.out_of_space:
        POP     HL
.out_of_space2:
        OR      A               ; Clear carry
        RET

;----------------------------------------------------------------------
; PROG_LIST - List all program lines
;----------------------------------------------------------------------
PROG_LIST:
        LD      HL,(PROG_LINES)
        LD      A,H
        OR      L
        JR      NZ,.has_lines

        LD      HL,MSG_NO_PROG
        JP      PRINT_STRING

.has_lines:
        LD      HL,PROG_BUFFER
        LD      DE,1            ; Line number

.list_loop:
        ; Check if at end
        LD      A,(HL)
        OR      A
        JR      Z,.check_end

        ; Print line number
        PUSH    HL
        PUSH    DE
        EX      DE,HL
        CALL    PRINT_DEC_HL
        LD      A,' '
        CALL    PUTCHAR
        POP     DE
        POP     HL

        ; Print line text
        CALL    PRINT_STRING
        CALL    PRINT_CRLF

        ; Skip to next line
.skip_line:
        LD      A,(HL)
        INC     HL
        OR      A
        JR      NZ,.skip_line

        INC     DE              ; Next line number

        ; Check if more lines
        PUSH    HL
        LD      HL,(PROG_WRITE_PTR)
        OR      A
        SBC     HL,DE
        POP     HL
        JR      NC,.list_loop
        RET

.check_end:
        ; End of stored program
        RET

;----------------------------------------------------------------------
; PROG_RUN - Run the stored program
;----------------------------------------------------------------------
PROG_RUN:
        ; Check if we have a program
        LD      HL,(PROG_LINES)
        LD      A,H
        OR      L
        JR      NZ,.has_program

        LD      HL,MSG_NO_PROG
        JP      PRINT_STRING

.has_program:
        ; Initialize lexer with program buffer
        LD      HL,PROG_BUFFER
        CALL    LEX_INIT

        ; Parse and execute the program
        CALL    PARSE_PROGRAM

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     Z

        ; Show error
        JP      PARSE_SHOW_ERROR

;----------------------------------------------------------------------
; Messages
;----------------------------------------------------------------------
MSG_NO_PROG:    DB      "No program",CR,LF,0
