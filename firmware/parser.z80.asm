;======================================================================
; PARSER MODULE - Recursive descent parser for Pascal expressions
;
; This module implements expression parsing using recursive descent.
; Results are left in EXPR_RESULT.
;
; Expression grammar:
;   expression     = simple_expr [ rel_op simple_expr ]
;   simple_expr    = [sign] term { add_op term }
;   term           = factor { mul_op factor }
;   factor         = integer | identifier | '(' expression ')' | NOT factor
;                  | TRUE | FALSE | string
;======================================================================

;----------------------------------------------------------------------
; Parser Error Codes
;----------------------------------------------------------------------
ERR_NONE        EQU     0
ERR_SYNTAX      EQU     1
ERR_UNDEFINED   EQU     2
ERR_TYPE        EQU     3
ERR_DIVZERO     EQU     4
ERR_OVERFLOW    EQU     5

;----------------------------------------------------------------------
; Parser State (in RAM)
;----------------------------------------------------------------------
PARSE_ERROR     EQU     RAM_START + $02F0   ; Error code (1 byte)
PARSE_ERR_POS   EQU     RAM_START + $02F1   ; Error position (2 bytes)
EXPR_TYPE       EQU     RAM_START + $02F3   ; 0=integer, 1=float
EXPR_FLOAT      EQU     RAM_START + $01F1   ; Float result (4 bytes) - in FP workspace area

; Type constants
TYPE_INTEGER    EQU     0
TYPE_FLOAT      EQU     1

;======================================================================
; Expression Parser Entry Point
;======================================================================

;----------------------------------------------------------------------
; PARSE_EXPR_LINE - Parse and evaluate an expression from input
;
; Input:  Input already tokenized, LEX_INIT called
; Output: HL = result value
;         EXPR_RESULT = result value
;         A = 0 if success, error code if failed
;----------------------------------------------------------------------
PARSE_EXPR_LINE:
        ; Clear error state and set default type to integer
        XOR     A
        LD      (PARSE_ERROR),A
        LD      (EXPR_TYPE),A   ; Default to TYPE_INTEGER (0)

        ; Get first token
        CALL    LEX_NEXT

        ; Check for empty input
        LD      A,(LEX_TOKEN)
        CP      TOK_EOF
        JR      NZ,.not_empty
        LD      HL,0
        LD      (EXPR_RESULT),HL
        XOR     A
        RET

.not_empty:
        ; Parse expression
        CALL    PARSE_EXPRESSION

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Success - result in EXPR_RESULT
        LD      HL,(EXPR_RESULT)
        XOR     A
        RET

;======================================================================
; PARSE_EXPRESSION - Parse expression with optional relational operator
;
; expression = simple_expr [ rel_op simple_expr ]
;======================================================================
PARSE_EXPRESSION:
        ; Parse left side
        CALL    PARSE_SIMPLE_EXPR

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Check for relational operator
        LD      A,(LEX_TOKEN)

        CP      TOK_EQ
        JR      Z,.relop
        CP      TOK_NE
        JR      Z,.relop
        CP      TOK_LT
        JR      Z,.relop
        CP      TOK_GT
        JR      Z,.relop
        CP      TOK_LE
        JR      Z,.relop
        CP      TOK_GE
        JR      Z,.relop

        ; No relational operator - done
        RET

.relop:
        ; Save operator and left value
        PUSH    AF              ; Save operator token
        LD      HL,(EXPR_RESULT)
        PUSH    HL              ; Save left value

        ; Get next token and parse right side
        CALL    LEX_NEXT
        CALL    PARSE_SIMPLE_EXPR

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.relop_error

        ; Get right value and operator
        LD      DE,(EXPR_RESULT) ; DE = right value
        POP     HL              ; HL = left value
        POP     AF              ; A = operator

        ; Perform comparison
        CP      TOK_EQ
        JR      Z,.do_eq
        CP      TOK_NE
        JR      Z,.do_ne
        CP      TOK_LT
        JR      Z,.do_lt
        CP      TOK_GT
        JR      Z,.do_gt
        CP      TOK_LE
        JR      Z,.do_le
        ; Must be GE
        JR      .do_ge

.do_eq:
        CALL    CMP_EQ
        JR      .relop_done
.do_ne:
        CALL    CMP_NE
        JR      .relop_done
.do_lt:
        CALL    CMP_LT
        JR      .relop_done
.do_gt:
        CALL    CMP_GT
        JR      .relop_done
.do_le:
        CALL    CMP_LE
        JR      .relop_done
.do_ge:
        CALL    CMP_GE

.relop_done:
        LD      (EXPR_RESULT),HL
        RET

.relop_error:
        POP     HL              ; Clean up stack
        POP     AF
        RET

;======================================================================
; PARSE_SIMPLE_EXPR - Parse simple expression (additive)
;
; simple_expr = [sign] term { add_op term }
;======================================================================
PARSE_SIMPLE_EXPR:
        ; Check for leading sign
        LD      A,(LEX_TOKEN)
        LD      B,0             ; B = 0: no negate, 1: negate

        CP      TOK_PLUS
        JR      Z,.skip_sign
        CP      TOK_MINUS
        JR      NZ,.no_sign
        LD      B,1             ; Mark for negation
.skip_sign:
        PUSH    BC              ; Save negate flag BEFORE LEX_NEXT corrupts B
        CALL    LEX_NEXT
        POP     BC              ; Restore

.no_sign:
        PUSH    BC              ; Save negate flag

        ; Parse first term
        CALL    PARSE_TERM

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JP      NZ,.sign_error

        ; Apply negation if needed
        POP     BC
        LD      A,B
        OR      A
        JR      Z,.add_loop

        ; Check if this is a float
        LD      A,(EXPR_TYPE)
        CP      TYPE_FLOAT
        JR      NZ,.negate_int

        ; Negate float: load into FAC, negate, save back
        LD      HL,EXPR_FLOAT
        CALL    FP_LOAD_FAC
        CALL    FP_NEG
        LD      HL,FAC
        LD      DE,EXPR_FLOAT
        LD      BC,4
        LDIR
        JR      .add_loop

.negate_int:
        LD      HL,(EXPR_RESULT)
        CALL    MATH_NEG
        LD      (EXPR_RESULT),HL

.add_loop:
        ; Check for additive operator
        LD      A,(LEX_TOKEN)

        CP      TOK_PLUS
        JR      Z,.addop
        CP      TOK_MINUS
        JR      Z,.addop
        CP      TOK_OR
        JR      Z,.addop

        ; No more additive operators - done
        RET

.addop:
        ; Save operator and left value
        PUSH    AF
        LD      HL,(EXPR_RESULT)
        PUSH    HL

        ; Get next token and parse term
        CALL    LEX_NEXT
        CALL    PARSE_TERM

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.add_error

        ; Get right value and operator
        LD      DE,(EXPR_RESULT) ; DE = right
        POP     HL              ; HL = left
        POP     AF              ; A = operator

        ; Perform operation
        CP      TOK_PLUS
        JR      Z,.do_add
        CP      TOK_MINUS
        JR      Z,.do_sub
        ; Must be OR
        JR      .do_or

.do_add:
        ADD     HL,DE
        JR      .add_done
.do_sub:
        OR      A
        SBC     HL,DE
        JR      .add_done
.do_or:
        ; Boolean OR: result = (left != 0) || (right != 0)
        LD      A,H
        OR      L
        JR      NZ,.or_true
        LD      A,D
        OR      E
        JR      NZ,.or_true
        LD      HL,0            ; Both zero = false
        JR      .add_done
.or_true:
        LD      HL,1

.add_done:
        LD      (EXPR_RESULT),HL
        JR      .add_loop

.add_error:
        POP     HL
        POP     AF
        RET

.sign_error:
        POP     BC
        RET

;======================================================================
; PARSE_TERM - Parse term (multiplicative)
;
; term = factor { mul_op factor }
;======================================================================
PARSE_TERM:
        ; Parse first factor
        CALL    PARSE_FACTOR

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

.mul_loop:
        ; Check for multiplicative operator
        LD      A,(LEX_TOKEN)

        CP      TOK_STAR
        JR      Z,.mulop
        CP      TOK_DIV
        JR      Z,.mulop
        CP      TOK_MOD
        JR      Z,.mulop
        CP      TOK_AND
        JR      Z,.mulop

        ; No more multiplicative operators - done
        RET

.mulop:
        ; Save operator and left value
        PUSH    AF
        LD      HL,(EXPR_RESULT)
        PUSH    HL

        ; Get next token and parse factor
        CALL    LEX_NEXT
        CALL    PARSE_FACTOR

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        JR      NZ,.mul_error

        ; Get right value and operator
        LD      DE,(EXPR_RESULT) ; DE = right
        POP     HL              ; HL = left
        POP     AF              ; A = operator

        ; Perform operation
        CP      TOK_STAR
        JR      Z,.do_mul
        CP      TOK_DIV
        JR      Z,.do_div
        CP      TOK_MOD
        JR      Z,.do_mod
        ; Must be AND
        JR      .do_and

.do_mul:
        CALL    MATH_MUL
        JR      .mul_done

.do_div:
        CALL    MATH_DIV
        JR      C,.div_error    ; Divide by zero
        JR      .mul_done

.do_mod:
        CALL    MATH_MOD
        JR      C,.div_error    ; Divide by zero
        JR      .mul_done

.do_and:
        ; Boolean AND: result = (left != 0) && (right != 0)
        LD      A,H
        OR      L
        JR      Z,.and_false    ; Left is zero
        LD      A,D
        OR      E
        JR      Z,.and_false    ; Right is zero
        LD      HL,1            ; Both non-zero = true
        JR      .mul_done
.and_false:
        LD      HL,0

.mul_done:
        LD      (EXPR_RESULT),HL
        JR      .mul_loop

.div_error:
        LD      A,ERR_DIVZERO
        LD      (PARSE_ERROR),A
        RET

.mul_error:
        POP     HL
        POP     AF
        RET

;======================================================================
; PARSE_FACTOR - Parse factor (primary)
;
; factor = integer | identifier | '(' expression ')' | NOT factor
;        | TRUE | FALSE | string
;======================================================================
PARSE_FACTOR:
        LD      A,(LEX_TOKEN)

        ; Integer literal
        CP      TOK_INTEGER
        JR      Z,.integer

        ; Real (floating-point) literal
        CP      TOK_REAL
        JR      Z,.real

        ; Identifier (variable)
        CP      TOK_IDENT
        JR      Z,.identifier

        ; Parenthesized expression
        CP      TOK_LPAREN
        JR      Z,.paren

        ; NOT operator
        CP      TOK_NOT
        JR      Z,.not_op

        ; TRUE constant
        CP      TOK_TRUE
        JP      Z,.true_const

        ; FALSE constant
        CP      TOK_FALSE
        JP      Z,.false_const

        ; String literal (for WRITE - return 0 for now)
        CP      TOK_STRING
        JP      Z,.string

        ; Syntax error
        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.integer:
        ; Get integer value from lexer
        LD      HL,(LEX_VALUE)
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT        ; Get next token and return

.real:
        ; Get float value from lexer
        LD      HL,LEX_FLOAT_VALUE
        CALL    FP_LOAD_FAC
        LD      A,TYPE_FLOAT
        LD      (EXPR_TYPE),A
        ; Save float value to EXPR_FLOAT (safe from parser operations)
        LD      HL,FAC
        LD      DE,EXPR_FLOAT
        LD      BC,4
        LDIR
        ; Also store integer truncation in EXPR_RESULT for compatibility
        LD      HL,LEX_FLOAT_VALUE
        CALL    FP_LOAD_FAC     ; Reload FAC
        CALL    FP_TO_INT
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT        ; Get next token and return

.identifier:
        ; Look up variable in symbol table
        LD      HL,LEX_IDENT
        CALL    SYM_LOOKUP
        JR      C,.found_var

        ; Undefined variable
        LD      A,ERR_UNDEFINED
        LD      (PARSE_ERROR),A
        RET

.found_var:
        ; Get variable value
        CALL    SYM_GET_VALUE
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT

.paren:
        ; Skip '('
        CALL    LEX_NEXT

        ; Parse inner expression
        CALL    PARSE_EXPRESSION

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Expect ')'
        LD      A,(LEX_TOKEN)
        CP      TOK_RPAREN
        JR      Z,.paren_ok

        LD      A,ERR_SYNTAX
        LD      (PARSE_ERROR),A
        RET

.paren_ok:
        JP      LEX_NEXT

.not_op:
        ; Skip NOT
        CALL    LEX_NEXT

        ; Parse factor
        CALL    PARSE_FACTOR

        ; Check for error
        LD      A,(PARSE_ERROR)
        OR      A
        RET     NZ

        ; Invert boolean: 0 -> 1, non-zero -> 0
        LD      HL,(EXPR_RESULT)
        LD      A,H
        OR      L
        LD      HL,0
        JR      NZ,.not_done    ; Was non-zero, result is 0
        INC     HL              ; Was zero, result is 1
.not_done:
        LD      (EXPR_RESULT),HL
        RET

.true_const:
        LD      HL,1
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT

.false_const:
        LD      HL,0
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT

.string:
        ; For now, strings in expressions return 0
        ; (They're handled specially by WRITE)
        LD      HL,0
        LD      (EXPR_RESULT),HL
        JP      LEX_NEXT

;======================================================================
; Error Reporting
;======================================================================

;----------------------------------------------------------------------
; PARSE_SHOW_ERROR - Display error message
;----------------------------------------------------------------------
PARSE_SHOW_ERROR:
        LD      A,(PARSE_ERROR)
        OR      A
        RET     Z               ; No error

        LD      HL,MSG_ERR_PREFIX
        CALL    PRINT_STRING

        LD      A,(PARSE_ERROR)

        CP      ERR_SYNTAX
        JR      NZ,.not_syntax
        LD      HL,MSG_ERR_SYNTAX
        JR      .print_err

.not_syntax:
        CP      ERR_UNDEFINED
        JR      NZ,.not_undef
        LD      HL,MSG_ERR_UNDEF
        JR      .print_err

.not_undef:
        CP      ERR_TYPE
        JR      NZ,.not_type
        LD      HL,MSG_ERR_TYPE
        JR      .print_err

.not_type:
        CP      ERR_DIVZERO
        JR      NZ,.not_divz
        LD      HL,MSG_ERR_DIVZ
        JR      .print_err

.not_divz:
        LD      HL,MSG_ERR_UNK

.print_err:
        CALL    PRINT_STRING
        JP      PRINT_CRLF

;----------------------------------------------------------------------
; Error Messages
;----------------------------------------------------------------------
MSG_ERR_PREFIX: DB      "Error: ",0
MSG_ERR_SYNTAX: DB      "Syntax error",0
MSG_ERR_UNDEF:  DB      "Undefined identifier",0
MSG_ERR_TYPE:   DB      "Type mismatch",0
MSG_ERR_DIVZ:   DB      "Division by zero",0
MSG_ERR_UNK:    DB      "Unknown error",0
