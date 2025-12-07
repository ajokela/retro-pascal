;======================================================================
; STATEMENTS MODULE - Statement parsing and execution
;
; This module implements Pascal statement parsing:
;   - Assignment (variable := expression)
;   - IF/THEN/ELSE
;   - WHILE/DO
;   - FOR/TO/DOWNTO/DO
;   - WRITE/WRITELN
;   - READ/READLN
;   - BEGIN/END (compound statement)
;======================================================================

;----------------------------------------------------------------------
; Program Storage (in RAM)
;----------------------------------------------------------------------
PROG_BUFFER     EQU     RAM_START + $0E00   ; Program text storage
PROG_BUF_SIZE   EQU     $0800               ; 2KB for program
PROG_BUF_END    EQU     PROG_BUFFER + PROG_BUF_SIZE

PROG_PTR        EQU     RAM_START + $02E8   ; Current execution pointer (2 bytes)
PROG_END        EQU     RAM_START + $02EA   ; End of program text (2 bytes)
PROG_LINE       EQU     RAM_START + $02EC   ; Current line number (2 bytes)
PROG_RUNNING    EQU     RAM_START + $02EE   ; 1 if program running (1 byte)

;======================================================================
; Statement Dispatcher
;======================================================================

;----------------------------------------------------------------------
; PARSE_STATEMENT - Parse and execute a single statement
;
; Input:  Current token in LEX_TOKEN
; Output: A = 0 if success, error code if failed
;----------------------------------------------------------------------
PARSE_STATEMENT:
        LD      A,(LEX_TOKEN)

        ; Empty statement (just semicolon or END)
        CP      TOK_SEMI
        RET     Z
        CP      TOK_END
        RET     Z
        CP      TOK_EOF
        RET     Z
        CP      TOK_ELSE        ; ELSE terminates IF's THEN clause
        RET     Z

        ; Assignment or procedure call (starts with identifier)
        CP      TOK_IDENT
        JP      Z,PARSE_ASSIGN

        ; Compound statement
        CP      TOK_BEGIN
        JP      Z,PARSE_COMPOUND

        ; IF statement
        CP      TOK_IF
        JP      Z,PARSE_IF

        ; WHILE statement
        CP      TOK_WHILE
        JP      Z,PARSE_WHILE

        ; FOR statement
        CP      TOK_FOR
        JP      Z,PARSE_FOR

        ; WRITE statement
        CP      TOK_WRITE
        JP      Z,PARSE_WRITE

        ; WRITELN statement
        CP      TOK_WRITELN
        JP      Z,PARSE_WRITELN

        ; READ statement
        CP      TOK_READ
        JP      Z,PARSE_READ

        ; READLN statement
        CP      TOK_READLN
        JP      Z,PARSE_READLN

        ; Unknown statement - syntax error
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

;======================================================================
; PARSE_ASSIGN - Parse assignment statement
;
; assignment = identifier ':=' expression
;======================================================================
PARSE_ASSIGN:
        ; Current token is identifier - look it up
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP
        JR      C,.found

        ; Variable not found - create it automatically
        LD      HL,LEX_IDENT
        LD      BC,0            ; Initial value 0
        LD      A,SYM_INTEGER
        CALL    SYM_ADD
        JR      NC,.sym_error

        ; Look it up again to get entry pointer
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP

.found:
        PUSH    HL              ; Save symbol entry pointer

        ; Expect :=
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_ASSIGN
        JR      Z,.got_assign

        ; Maybe just = (common mistake, accept it)
        CP      TOK_EQ
        JR      NZ,.syntax_err

.got_assign:
        ; Parse expression
        CALL    LEX_NEXT
        CALL    PARSE_EXPRESSION

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.expr_error

        ; Store value
        POP     HL              ; HL = symbol entry
        LD      DE,(EXPR_RESULT)
        CALL    SYM_SET_VALUE

        XOR     A
        RET

.sym_error:
        LD      A,ERR_OVERFLOW  ; Symbol table full
        LD      (PARSE_ERROR),A
        RET

.syntax_err:
        POP     HL
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.expr_error:
        POP     HL
        RET

;======================================================================
; PARSE_COMPOUND - Parse compound statement
;
; compound = 'BEGIN' statement { ';' statement } 'END'
;======================================================================
PARSE_COMPOUND:
        ; Skip BEGIN
        CALL    LEX_NEXT

.stmt_loop:
        ; Parse statement
        CALL    PARSE_STATEMENT

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Check for semicolon or END
        LD      A,(LEX_TOKEN)
        CP      TOK_SEMI
        JR      NZ,.check_end

        ; Skip semicolon and continue
        CALL    LEX_NEXT
        JR      .stmt_loop

.check_end:
        CP      TOK_END
        JR      Z,.done

        ; Expected ; or END
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.done:
        ; Skip END
        CALL    LEX_NEXT
        XOR     A
        RET

;======================================================================
; PARSE_IF - Parse IF statement
;
; if_stmt = 'IF' expression 'THEN' statement [ 'ELSE' statement ]
;======================================================================
PARSE_IF:
        ; Skip IF
        CALL    LEX_NEXT

        ; Parse condition
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Expect THEN
        LD      A,(LEX_TOKEN)
        CP      TOK_THEN
        JR      Z,.got_then

        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.got_then:
        CALL    LEX_NEXT

        ; Check condition
        LD      HL,(EXPR_RESULT)
        LD      A,H
        OR      L
        JR      Z,.false_branch

        ; Condition true - execute THEN part
        CALL    PARSE_STATEMENT

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Check for ELSE
        LD      A,(LEX_TOKEN)
        CP      TOK_ELSE
        RET     NZ              ; No ELSE, we're done

        ; Skip ELSE clause (condition was true)
        CALL    LEX_NEXT
        JP      SKIP_STATEMENT

.false_branch:
        ; Condition false - skip THEN part
        CALL    SKIP_STATEMENT

        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Check for ELSE
        LD      A,(LEX_TOKEN)
        CP      TOK_ELSE
        RET     NZ              ; No ELSE, we're done

        ; Execute ELSE part
        CALL    LEX_NEXT
        JP      PARSE_STATEMENT

;======================================================================
; PARSE_WHILE - Parse WHILE statement
;
; while_stmt = 'WHILE' expression 'DO' statement
;======================================================================
PARSE_WHILE:
        ; Save position for loop restart
        LD      HL,(LEX_PTR)
        PUSH    HL

.loop:
        ; Restore position to WHILE
        POP     HL
        PUSH    HL
        LD      (LEX_PTR),HL

        ; Skip WHILE, parse condition
        CALL    LEX_NEXT
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.error

        ; Expect DO
        LD      A,(LEX_TOKEN)
        CP      TOK_DO
        JR      Z,.got_do

        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        JR      .error

.got_do:
        CALL    LEX_NEXT

        ; Check condition
        LD      HL,(EXPR_RESULT)
        LD      A,H
        OR      L
        JR      Z,.done         ; Condition false, exit loop

        ; Execute body
        CALL    PARSE_STATEMENT

        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.error

        ; Loop back
        JR      .loop

.done:
        ; Skip body (condition is now false)
        CALL    SKIP_STATEMENT
        POP     HL              ; Clean up saved position
        XOR     A
        RET

.error:
        POP     HL              ; Clean up saved position
        RET

;======================================================================
; PARSE_FOR - Parse FOR statement
;
; for_stmt = 'FOR' ident ':=' expr ('TO'|'DOWNTO') expr 'DO' statement
;======================================================================
PARSE_FOR:
        ; Skip FOR
        CALL    LEX_NEXT

        ; Expect identifier
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      Z,.got_ident

        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.got_ident:
        ; Look up or create variable
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP
        JR      C,.found_var

        ; Create variable
        LD      HL,LEX_IDENT
        LD      BC,0
        LD      A,SYM_INTEGER
        CALL    SYM_ADD
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP

.found_var:
        PUSH    HL              ; Save variable entry

        ; Expect :=
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_ASSIGN
        JR      Z,.got_assign
        CP      TOK_EQ
        JR      Z,.got_assign

        POP     HL
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.got_assign:
        ; Parse start value
        CALL    LEX_NEXT
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        JP      NZ,.for_error

        ; Set initial value
        POP     HL
        PUSH    HL
        LD      DE,(EXPR_RESULT)
        CALL    SYM_SET_VALUE

        ; Expect TO or DOWNTO
        LD      A,(LEX_TOKEN)
        LD      B,1             ; B = 1 for TO (increment)
        CP      TOK_TO
        JR      Z,.got_direction
        LD      B,-1            ; B = -1 for DOWNTO (decrement)
        CP      TOK_DOWNTO
        JR      Z,.got_direction

        POP     HL
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.got_direction:
        PUSH    BC              ; Save direction

        ; Parse end value
        CALL    LEX_NEXT
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        JP      NZ,.for_error2

        ; Save end value
        LD      HL,(EXPR_RESULT)
        PUSH    HL              ; Stack: var, dir, end

        ; Expect DO
        LD      A,(LEX_TOKEN)
        CP      TOK_DO
        JR      Z,.got_do

        POP     HL
        POP     BC
        POP     HL
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.got_do:
        CALL    LEX_NEXT

        ; Save position of body
        LD      HL,(LEX_PTR)
        PUSH    HL              ; Stack: var, dir, end, body_ptr

.for_loop:
        ; Check if done
        ; Get current value
        LD      HL,4            ; Offset to var entry on stack
        ADD     HL,SP
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      C,(HL)          ; C = direction
        INC     HL
        INC     HL
        LD      A,(HL)
        INC     HL
        LD      H,(HL)
        LD      L,A             ; HL = end value

        PUSH    HL              ; Save end value
        EX      DE,HL           ; HL = var entry
        CALL    SYM_GET_VALUE   ; HL = current value
        POP     DE              ; DE = end value

        ; Compare based on direction
        BIT     7,C             ; Check direction sign
        JR      NZ,.check_downto

        ; TO: done when current > end
        CALL    CMP_GT
        LD      A,L
        OR      A
        JR      NZ,.for_done
        JR      .for_body

.check_downto:
        ; DOWNTO: done when current < end
        CALL    CMP_LT
        LD      A,L
        OR      A
        JR      NZ,.for_done

.for_body:
        ; Restore body position
        POP     HL
        PUSH    HL
        LD      (LEX_PTR),HL
        CALL    LEX_NEXT

        ; Execute body
        CALL    PARSE_STATEMENT

        LD      A,(PARSE_ERROR)
        OR      A
        JP      NZ,.for_error4

        ; Increment/decrement variable
        LD      HL,4
        ADD     HL,SP
        LD      E,(HL)
        INC     HL
        LD      D,(HL)
        INC     HL
        LD      C,(HL)          ; C = direction
        PUSH    DE              ; Save var entry

        EX      DE,HL
        CALL    SYM_GET_VALUE   ; HL = current value

        ; Add direction
        LD      B,0
        BIT     7,C
        JR      Z,.inc_pos
        LD      B,$FF           ; Sign extend negative
.inc_pos:
        LD      E,C
        LD      D,B             ; DE = direction (-1 or +1)
        ADD     HL,DE           ; HL = new value

        EX      DE,HL           ; DE = new value
        POP     HL              ; HL = var entry
        CALL    SYM_SET_VALUE

        JR      .for_loop

.for_done:
        ; Clean up stack
        POP     HL              ; body_ptr
        POP     HL              ; end
        POP     BC              ; direction
        POP     HL              ; var
        XOR     A
        RET

.for_error4:
        POP     HL
.for_error3:
        POP     HL
.for_error2:
        POP     BC
.for_error:
        POP     HL
        RET

;======================================================================
; PARSE_WRITE / PARSE_WRITELN - Parse WRITE statements
;
; write_stmt = 'WRITE' '(' write_list ')'
; write_list = write_item { ',' write_item }
; write_item = expression | string
;======================================================================
PARSE_WRITELN:
        LD      B,1             ; B = 1: add newline at end
        JR      PARSE_WRITE_COMMON

PARSE_WRITE:
        LD      B,0             ; B = 0: no newline

PARSE_WRITE_COMMON:
        PUSH    BC              ; Save newline flag

        ; Skip WRITE/WRITELN
        CALL    LEX_NEXT

        ; Expect (
        LD      A,(LEX_TOKEN)
        CP      TOK_LPAREN
        JR      Z,.got_lparen

        ; WRITELN without arguments - just print newline
        POP     BC
        LD      A,B
        OR      A
        RET     Z               ; WRITE without args does nothing
        JP      PRINT_CRLF

.got_lparen:
        CALL    LEX_NEXT

.write_loop:
        ; Check what we have
        LD      A,(LEX_TOKEN)

        ; String literal?
        CP      TOK_STRING
        JR      NZ,.write_expr

        ; Print string
        LD      HL,LEX_STRING_BUF
        CALL    PRINT_STRING
        CALL    LEX_NEXT
        JR      .write_next

.write_expr:
        ; Parse and print expression
        CALL    PARSE_EXPRESSION

        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.write_error

        ; Print value (signed)
        LD      HL,(EXPR_RESULT)
        BIT     7,H
        JR      Z,.write_pos
        LD      A,'-'
        CALL    PUTCHAR
        CALL    MATH_NEG
.write_pos:
        CALL    PRINT_DEC_HL

.write_next:
        ; Check for comma or )
        LD      A,(LEX_TOKEN)
        CP      TOK_COMMA
        JR      NZ,.check_rparen

        CALL    LEX_NEXT
        JR      .write_loop

.check_rparen:
        CP      TOK_RPAREN
        JR      Z,.write_done

        POP     BC
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.write_done:
        CALL    LEX_NEXT        ; Skip )

        ; Add newline if WRITELN
        POP     BC
        LD      A,B
        OR      A
        RET     Z
        JP      PRINT_CRLF

.write_error:
        POP     BC
        RET

;======================================================================
; PARSE_READ / PARSE_READLN - Parse READ statements
;
; read_stmt = 'READ' '(' var_list ')' | 'READLN' [ '(' var_list ')' ]
;======================================================================
PARSE_READLN:
        LD      B,1             ; B = 1: consume to end of line
        JR      PARSE_READ_COMMON

PARSE_READ:
        LD      B,0

PARSE_READ_COMMON:
        PUSH    BC

        ; Skip READ/READLN
        CALL    LEX_NEXT

        ; Check for (
        LD      A,(LEX_TOKEN)
        CP      TOK_LPAREN
        JR      Z,.got_lparen

        ; READLN without args - just consume line
        POP     BC
        LD      A,B
        OR      A
        RET     Z               ; READ without args does nothing

        ; Consume remaining line
.consume_line:
        CALL    GETCHAR
        CP      CR
        JR      NZ,.consume_line
        RET

.got_lparen:
        CALL    LEX_NEXT

.read_loop:
        ; Expect identifier
        LD      A,(LEX_TOKEN)
        CP      TOK_IDENT
        JR      Z,.read_var

        POP     BC
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.read_var:
        ; Look up variable
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP
        JR      C,.read_found

        ; Create variable
        LD      HL,LEX_IDENT
        LD      BC,0
        LD      A,SYM_INTEGER
        CALL    SYM_ADD
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP

.read_found:
        PUSH    HL              ; Save var entry

        ; Read integer from input
        CALL    READ_INTEGER
        ; HL = value read

        ; Store value
        EX      DE,HL
        POP     HL
        CALL    SYM_SET_VALUE

        ; Get next token
        CALL    LEX_NEXT

        ; Check for comma or )
        LD      A,(LEX_TOKEN)
        CP      TOK_COMMA
        JR      NZ,.check_rparen

        CALL    LEX_NEXT
        JR      .read_loop

.check_rparen:
        CP      TOK_RPAREN
        JR      Z,.read_done

        POP     BC
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.read_done:
        CALL    LEX_NEXT        ; Skip )

        ; For READLN, consume rest of line
        POP     BC
        LD      A,B
        OR      A
        RET     Z

        ; Consume until CR
.consume_rest:
        CALL    CHKCHAR
        RET     Z               ; No more chars
        CALL    GETCHAR
        CP      CR
        JR      NZ,.consume_rest
        RET

;----------------------------------------------------------------------
; READ_INTEGER - Read an integer from serial input
;
; Output: HL = value read (0 if invalid)
;----------------------------------------------------------------------
READ_INTEGER:
        LD      HL,0            ; Accumulator
        LD      C,0             ; Sign flag (0=pos, 1=neg)

        ; Skip leading whitespace
.skip_ws:
        CALL    GETCHAR
        CALL    PUTCHAR         ; Echo
        CP      ' '
        JR      Z,.skip_ws
        CP      $09
        JR      Z,.skip_ws

        ; Check for sign
        CP      '-'
        JR      NZ,.check_plus
        LD      C,1             ; Negative
        JR      .read_digits
.check_plus:
        CP      '+'
        JR      Z,.read_digits

        ; First character should be digit
        CALL    IS_DIGIT
        JR      NC,.invalid
        JR      .process_digit

.read_digits:
        CALL    GETCHAR
        CALL    PUTCHAR         ; Echo

.process_digit:
        ; Check for end of number
        CP      CR
        JR      Z,.done
        CP      ' '
        JR      Z,.done

        CALL    IS_DIGIT
        JR      NC,.invalid

        ; HL = HL * 10 + digit
        PUSH    BC
        LD      B,H
        LD      C,L
        ADD     HL,HL           ; *2
        ADD     HL,HL           ; *4
        ADD     HL,BC           ; *5
        ADD     HL,HL           ; *10
        SUB     '0'
        LD      C,A
        LD      B,0
        ADD     HL,BC
        POP     BC

        JR      .read_digits

.done:
        ; Apply sign
        LD      A,C
        OR      A
        RET     Z
        JP      MATH_NEG

.invalid:
        LD      HL,0
        RET

;======================================================================
; SKIP_STATEMENT - Skip over a statement without executing
;
; Used for false branches of IF and initial skip in WHILE
;======================================================================
SKIP_STATEMENT:
        LD      A,(LEX_TOKEN)

        ; Skip empty
        CP      TOK_SEMI
        RET     Z
        CP      TOK_END
        RET     Z
        CP      TOK_EOF
        RET     Z
        CP      TOK_ELSE
        RET     Z

        ; Skip compound statement
        CP      TOK_BEGIN
        JP      Z,SKIP_COMPOUND

        ; Skip IF
        CP      TOK_IF
        JP      Z,SKIP_IF

        ; Skip WHILE
        CP      TOK_WHILE
        JP      Z,SKIP_WHILE

        ; Skip FOR
        CP      TOK_FOR
        JP      Z,SKIP_FOR

        ; Skip assignment or other simple statement
        ; Just scan until semicolon, END, or ELSE
.skip_simple:
        CALL    LEX_NEXT
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        RET     Z
        CP      TOK_SEMI
        RET     Z
        CP      TOK_END
        RET     Z
        CP      TOK_ELSE
        RET     Z
        JR      .skip_simple

SKIP_COMPOUND:
        ; Skip BEGIN ... END
        CALL    LEX_NEXT        ; Skip BEGIN
        LD      B,1             ; Nesting level

.skip_compound_loop:
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        RET     Z

        CP      TOK_BEGIN
        JR      NZ,.not_begin
        INC     B
        JR      .skip_next

.not_begin:
        CP      TOK_END
        JR      NZ,.skip_next
        DEC     B
        JR      Z,.skip_compound_done

.skip_next:
        CALL    LEX_NEXT
        JR      .skip_compound_loop

.skip_compound_done:
        JP      LEX_NEXT        ; Skip END

SKIP_IF:
        ; Skip IF expr THEN stmt [ELSE stmt]
        CALL    LEX_NEXT        ; Skip IF

        ; Skip to THEN
.skip_to_then:
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        RET     Z
        CP      TOK_THEN
        JR      Z,.got_then
        CALL    LEX_NEXT
        JR      .skip_to_then

.got_then:
        CALL    LEX_NEXT        ; Skip THEN
        CALL    SKIP_STATEMENT  ; Skip THEN clause

        ; Check for ELSE
        LD      A,(LEX_TOKEN)
        CP      TOK_ELSE
        RET     NZ

        CALL    LEX_NEXT        ; Skip ELSE
        JP      SKIP_STATEMENT  ; Skip ELSE clause

SKIP_WHILE:
        ; Skip WHILE expr DO stmt
        CALL    LEX_NEXT        ; Skip WHILE

.skip_to_do:
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        RET     Z
        CP      TOK_DO
        JR      Z,.got_while_do
        CALL    LEX_NEXT
        JR      .skip_to_do

.got_while_do:
        CALL    LEX_NEXT        ; Skip DO
        JP      SKIP_STATEMENT

SKIP_FOR:
        ; Skip FOR id := expr TO/DOWNTO expr DO stmt
        CALL    LEX_NEXT        ; Skip FOR

.skip_for_to_do:
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        RET     Z
        CP      TOK_DO
        JR      Z,.got_for_do
        CALL    LEX_NEXT
        JR      .skip_for_to_do

.got_for_do:
        CALL    LEX_NEXT        ; Skip DO
        JP      SKIP_STATEMENT
