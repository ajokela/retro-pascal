;======================================================================
; LEXER MODULE - Tokenizes Pascal source code
;
; This module converts Pascal source text into tokens for the parser.
;======================================================================

;----------------------------------------------------------------------
; Token Type Constants
;----------------------------------------------------------------------

; Special tokens
TOK_EOF         EQU     0       ; End of input
TOK_INTEGER     EQU     1       ; Integer literal
TOK_IDENT       EQU     2       ; Identifier
TOK_STRING      EQU     3       ; String literal
TOK_REAL        EQU     4       ; Real (floating-point) literal

; Keywords (10-49)
TOK_PROGRAM     EQU     10
TOK_VAR         EQU     11
TOK_BEGIN       EQU     12
TOK_END         EQU     13
TOK_IF          EQU     14
TOK_THEN        EQU     15
TOK_ELSE        EQU     16
TOK_WHILE       EQU     17
TOK_DO          EQU     18
TOK_FOR         EQU     19
TOK_TO          EQU     20
TOK_DOWNTO      EQU     21
TOK_PROCEDURE   EQU     22
TOK_WRITE       EQU     23
TOK_WRITELN     EQU     24
TOK_READ        EQU     25
TOK_READLN      EQU     26
TOK_INTEGER_T   EQU     27      ; INTEGER type keyword
TOK_BOOLEAN_T   EQU     28      ; BOOLEAN type keyword
TOK_CHAR_T      EQU     29      ; CHAR type keyword
TOK_REAL_T      EQU     37      ; REAL type keyword
TOK_TRUE        EQU     30
TOK_FALSE       EQU     31
TOK_AND         EQU     32
TOK_OR          EQU     33
TOK_NOT         EQU     34
TOK_DIV         EQU     35
TOK_MOD         EQU     36

; Operators and punctuation (50-79)
TOK_PLUS        EQU     50      ; +
TOK_MINUS       EQU     51      ; -
TOK_STAR        EQU     52      ; *
TOK_LPAREN      EQU     53      ; (
TOK_RPAREN      EQU     54      ; )
TOK_SEMI        EQU     55      ; ;
TOK_COLON       EQU     56      ; :
TOK_COMMA       EQU     57      ; ,
TOK_PERIOD      EQU     58      ; .
TOK_ASSIGN      EQU     59      ; :=
TOK_EQ          EQU     60      ; =
TOK_NE          EQU     61      ; <>
TOK_LT          EQU     62      ; <
TOK_GT          EQU     63      ; >
TOK_LE          EQU     64      ; <=
TOK_GE          EQU     65      ; >=
TOK_LBRACKET    EQU     66      ; [
TOK_RBRACKET    EQU     67      ; ]

; Error token
TOK_ERROR       EQU     255

;----------------------------------------------------------------------
; Lexer Workspace (in RAM)
;----------------------------------------------------------------------

LEX_PTR         EQU     RAM_START + $0080   ; Current position in input (2 bytes)
LEX_TOKEN       EQU     RAM_START + $0082   ; Current token type (1 byte)
LEX_VALUE       EQU     RAM_START + $0083   ; Token value for integers (2 bytes)
LEX_IDENT       EQU     RAM_START + $0085   ; Identifier buffer (16 bytes)
LEX_IDENT_LEN   EQU     RAM_START + $0095   ; Identifier length (1 byte)
LEX_STRING_BUF  EQU     RAM_START + $0096   ; String literal buffer (64 bytes)
LEX_STRING_LEN  EQU     RAM_START + $00D6   ; String length (1 byte)
LEX_FLOAT_VALUE EQU     RAM_START + $00D7   ; Float value for reals (4 bytes)

;======================================================================
; Character Classification Routines
;======================================================================

;----------------------------------------------------------------------
; IS_ALPHA - Check if character is alphabetic (A-Z, a-z)
;
; Input:  A = character to test
; Output: CF = 1 if alphabetic, CF = 0 if not
; Preserves: A
;----------------------------------------------------------------------
IS_ALPHA:
        CP      'A'
        JR      C,.not_alpha    ; < 'A'
        CP      'Z'+1
        JR      C,.is_alpha     ; <= 'Z'
        CP      'a'
        JR      C,.not_alpha    ; < 'a'
        CP      'z'+1
        JR      C,.is_alpha     ; <= 'z'
.not_alpha:
        OR      A               ; Clear carry
        RET
.is_alpha:
        SCF                     ; Set carry
        RET

;----------------------------------------------------------------------
; IS_DIGIT - Check if character is a digit (0-9)
;
; Input:  A = character to test
; Output: CF = 1 if digit, CF = 0 if not
; Preserves: A
;----------------------------------------------------------------------
IS_DIGIT:
        CP      '0'
        JR      C,.not_digit    ; < '0'
        CP      '9'+1
        JR      C,.is_digit     ; <= '9'
.not_digit:
        OR      A               ; Clear carry
        RET
.is_digit:
        SCF                     ; Set carry
        RET

;----------------------------------------------------------------------
; IS_ALNUM - Check if character is alphanumeric (A-Z, a-z, 0-9)
;
; Input:  A = character to test
; Output: CF = 1 if alphanumeric, CF = 0 if not
; Preserves: A
;----------------------------------------------------------------------
IS_ALNUM:
        CALL    IS_ALPHA
        RET     C               ; Return if alphabetic
        JP      IS_DIGIT        ; Otherwise check digit

;----------------------------------------------------------------------
; IS_SPACE - Check if character is whitespace (space, tab, CR, LF)
;
; Input:  A = character to test
; Output: CF = 1 if whitespace, CF = 0 if not
; Preserves: A
;----------------------------------------------------------------------
IS_SPACE:
        CP      ' '
        JR      Z,.is_space
        CP      $09             ; Tab
        JR      Z,.is_space
        CP      CR
        JR      Z,.is_space
        CP      LF
        JR      Z,.is_space
        OR      A               ; Clear carry
        RET
.is_space:
        SCF                     ; Set carry
        RET

;----------------------------------------------------------------------
; TO_UPPER - Convert character to uppercase
;
; Input:  A = character
; Output: A = uppercase character (if was lowercase)
;----------------------------------------------------------------------
TO_UPPER:
        CP      'a'
        RET     C               ; < 'a', return unchanged
        CP      'z'+1
        RET     NC              ; > 'z', return unchanged
        SUB     $20             ; Convert to uppercase
        RET

;======================================================================
; Lexer Core Routines
;======================================================================

;----------------------------------------------------------------------
; LEX_INIT - Initialize lexer with input buffer
;
; Input:  HL = pointer to null-terminated input string
; Output: None
;----------------------------------------------------------------------
LEX_INIT:
        LD      (LEX_PTR),HL
        XOR     A
        LD      (LEX_TOKEN),A
        LD      (LEX_IDENT_LEN),A
        RET

;----------------------------------------------------------------------
; LEX_SKIP_WS - Skip whitespace and comments
;
; Input:  None (uses LEX_PTR)
; Output: None (LEX_PTR updated)
;----------------------------------------------------------------------
LEX_SKIP_WS:
        LD      HL,(LEX_PTR)
.loop:
        LD      A,(HL)
        OR      A               ; End of input?
        JR      Z,.done

        ; Check for whitespace
        CALL    IS_SPACE
        JR      NC,.check_comment
        INC     HL
        JR      .loop

.check_comment:
        ; Check for { } comment
        CP      '{'
        JR      NZ,.check_paren

        ; Skip until }
.skip_brace:
        INC     HL
        LD      A,(HL)
        OR      A               ; End of input?
        JR      Z,.done
        CP      '}'
        JR      NZ,.skip_brace
        INC     HL              ; Skip the }
        JR      .loop

.check_paren:
        ; Check for (* *) comment
        CP      '('
        JR      NZ,.done
        INC     HL
        LD      A,(HL)
        CP      '*'
        JR      NZ,.backup

        ; Skip until *)
        INC     HL
.skip_paren:
        LD      A,(HL)
        OR      A               ; End of input?
        JR      Z,.done
        CP      '*'
        JR      NZ,.skip_paren_next
        INC     HL
        LD      A,(HL)
        CP      ')'
        JR      Z,.skip_paren_done
        JR      .skip_paren
.skip_paren_next:
        INC     HL
        JR      .skip_paren
.skip_paren_done:
        INC     HL              ; Skip the )
        JR      .loop

.backup:
        DEC     HL              ; Wasn't a comment, backup

.done:
        LD      (LEX_PTR),HL
        RET

;----------------------------------------------------------------------
; LEX_NEXT - Get next token
;
; Input:  None (uses LEX_PTR)
; Output: A = token type
;         LEX_TOKEN set to token type
;         LEX_VALUE set for integers
;         LEX_IDENT set for identifiers
;----------------------------------------------------------------------
LEX_NEXT:
        CALL    LEX_SKIP_WS     ; Skip whitespace and comments

        LD      HL,(LEX_PTR)
        LD      A,(HL)
        OR      A               ; End of input?
        JR      NZ,.not_eof

        ; End of input
        LD      A,TOK_EOF
        LD      (LEX_TOKEN),A
        RET

.not_eof:
        ; Check for digit (number literal)
        CALL    IS_DIGIT
        JP      C,LEX_NUMBER

        ; Check for letter (identifier or keyword)
        CALL    IS_ALPHA
        JP      C,LEX_IDENT_OR_KW

        ; Check for string literal
        CP      ''''            ; Single quote
        JP      Z,LEX_STRING

        ; Must be operator or punctuation
        JP      LEX_OPERATOR

;----------------------------------------------------------------------
; LEX_NUMBER - Parse integer or real literal
;
; Input:  HL = pointer to first digit
; Output: A = TOK_INTEGER or TOK_REAL
;         LEX_VALUE = parsed value (for integers)
;         LEX_FLOAT_VALUE = parsed value (for reals)
;----------------------------------------------------------------------
LEX_NUMBER:
        LD      DE,0            ; Accumulator for value
        LD      HL,(LEX_PTR)

.loop:
        LD      A,(HL)
        CALL    IS_DIGIT
        JR      NC,.check_decimal

        ; DE = DE * 10 + digit
        PUSH    HL

        ; Multiply DE by 10
        ; DE * 10 = DE * 8 + DE * 2 = (DE << 3) + (DE << 1)
        LD      H,D
        LD      L,E             ; HL = DE
        ADD     HL,HL           ; HL = DE * 2
        ADD     HL,HL           ; HL = DE * 4
        ADD     HL,DE           ; HL = DE * 5
        ADD     HL,HL           ; HL = DE * 10

        ; Add digit value
        POP     BC              ; Restore input pointer to BC temporarily
        LD      A,(BC)
        SUB     '0'             ; Convert ASCII to value
        LD      E,A
        LD      D,0
        ADD     HL,DE           ; HL = HL + digit
        EX      DE,HL           ; DE = result

        LD      H,B
        LD      L,C             ; Restore HL from BC
        INC     HL
        JR      .loop

.check_decimal:
        ; Check for decimal point followed by digit
        CP      '.'
        JP      NZ,.done_integer

        ; Look ahead to see if digit follows
        INC     HL
        LD      A,(HL)
        CALL    IS_DIGIT
        JP      NC,.not_float

        ; It's a floating-point number
        ; DE = integer part, HL = points to first digit after '.'
        PUSH    HL              ; Save position after '.'

        ; Convert integer part to float and save to LEX_FLOAT_VALUE
        EX      DE,HL           ; HL = integer value
        CALL    FP_FROM_INT     ; FAC = integer part as float
        ; Save integer float to LEX_FLOAT_VALUE (used as temp during parsing)
        LD      HL,FAC
        LD      DE,LEX_FLOAT_VALUE
        LD      BC,4
        LDIR

        ; Now parse fractional part
        POP     HL              ; HL = position after '.'
        LD      DE,0            ; DE = fractional accumulator
        LD      B,0             ; B = fractional digit count

        ; Parse fractional digits
.frac_loop:
        LD      A,(HL)
        CALL    IS_DIGIT
        JR      NC,.frac_done

        ; DE = DE * 10 + digit
        PUSH    HL              ; Save position
        PUSH    BC              ; Save frac digit count (B)

        ; Multiply DE by 10: HL = DE * 10
        LD      H,D
        LD      L,E
        ADD     HL,HL           ; *2
        ADD     HL,HL           ; *4
        ADD     HL,DE           ; *5
        ADD     HL,HL           ; *10
        EX      DE,HL           ; DE = DE * 10

        ; Restore position to get digit value
        POP     BC              ; Restore count
        POP     HL              ; Restore position

        ; Add digit to DE
        LD      A,(HL)
        SUB     '0'
        PUSH    HL              ; Save position again
        LD      H,0
        LD      L,A             ; HL = digit value
        ADD     HL,DE           ; HL = DE + digit
        EX      DE,HL           ; DE = result
        POP     HL              ; Restore position

        INC     HL              ; Next character
        INC     B               ; Count fractional digit
        JR      .frac_loop

.frac_done:
        ; DE = fractional digits as integer
        ; B = number of fractional digits
        ; HL = pointer after last digit
        ; ARG = integer part as float
        PUSH    HL              ; Save position
        PUSH    BC              ; Save digit count

        ; Convert fractional to float
        EX      DE,HL           ; HL = fractional value
        CALL    FP_FROM_UINT    ; FAC = fractional as float (unsigned)

        ; Divide by 10^B to get actual fractional value
        POP     BC              ; B = digit count
        LD      A,B
        OR      A
        JR      Z,.add_parts    ; No fractional digits

        ; Divide FAC by 10, B times
.div_loop:
        PUSH    BC

        ; Save current FAC to temp
        LD      HL,FAC
        LD      DE,FP_TEMP
        LD      BC,4
        LDIR

        ; Load 10.0 into ARG
        LD      HL,FP_TEN
        CALL    FP_LOAD_ARG

        ; Restore FAC from temp
        LD      HL,FP_TEMP
        CALL    FP_LOAD_FAC

        ; FAC = FAC / ARG
        CALL    FP_DIV

        POP     BC
        DJNZ    .div_loop

.add_parts:
        ; FAC = fractional part as float
        ; Need to restore integer part from LEX_FLOAT_VALUE and add
        ; Save fractional to FP_TEMP
        LD      HL,FAC
        LD      DE,FP_TEMP
        LD      BC,4
        LDIR

        ; Load integer part into FAC
        LD      HL,LEX_FLOAT_VALUE
        CALL    FP_LOAD_FAC

        ; Load fractional part into ARG
        LD      HL,FP_TEMP
        CALL    FP_LOAD_ARG

        ; FAC = integer + fractional
        CALL    FP_ADD

.store_float:
        ; Store FAC to LEX_FLOAT_VALUE
        LD      HL,FAC
        LD      DE,LEX_FLOAT_VALUE
        LD      BC,4
        LDIR

        POP     HL              ; Restore position
        LD      (LEX_PTR),HL
        LD      A,TOK_REAL
        LD      (LEX_TOKEN),A
        RET

.not_float:
        ; Was just a period after number, backup
        DEC     HL

.done_integer:
        LD      (LEX_PTR),HL
        LD      (LEX_VALUE),DE
        LD      A,TOK_INTEGER
        LD      (LEX_TOKEN),A
        RET

;----------------------------------------------------------------------
; LEX_IDENT_OR_KW - Parse identifier, check if keyword
;
; Input:  HL = pointer to first letter
; Output: A = token type (TOK_IDENT or keyword token)
;         LEX_IDENT = identifier string (uppercase)
;----------------------------------------------------------------------
LEX_IDENT_OR_KW:
        LD      HL,(LEX_PTR)
        LD      DE,LEX_IDENT
        LD      B,15            ; Max identifier length
        LD      C,0             ; Length counter

.loop:
        LD      A,(HL)
        CALL    IS_ALNUM
        JR      NC,.done

        ; Store uppercase character
        CALL    TO_UPPER
        LD      (DE),A
        INC     HL
        INC     DE
        INC     C
        DJNZ    .loop

        ; Skip remaining characters if identifier too long
.skip_rest:
        LD      A,(HL)
        CALL    IS_ALNUM
        JR      NC,.done
        INC     HL
        JR      .skip_rest

.done:
        XOR     A
        LD      (DE),A          ; Null terminate
        LD      A,C
        LD      (LEX_IDENT_LEN),A
        LD      (LEX_PTR),HL

        ; Check keyword table
        CALL    LEX_LOOKUP_KW
        JR      NC,.is_ident

        ; It's a keyword
        LD      (LEX_TOKEN),A
        RET

.is_ident:
        LD      A,TOK_IDENT
        LD      (LEX_TOKEN),A
        RET

;----------------------------------------------------------------------
; LEX_STRING - Parse string literal
;
; Input:  HL = pointer to opening quote
; Output: A = TOK_STRING
;         LEX_STRING_BUF = string contents
;         LEX_STRING_LEN = string length
;----------------------------------------------------------------------
LEX_STRING:
        LD      HL,(LEX_PTR)
        INC     HL              ; Skip opening quote
        LD      DE,LEX_STRING_BUF
        LD      B,63            ; Max string length
        LD      C,0             ; Length counter

.loop:
        LD      A,(HL)
        OR      A               ; End of input?
        JR      Z,.error
        CP      ''''            ; Closing quote?
        JR      Z,.check_escape

        ; Store character
        LD      (DE),A
        INC     HL
        INC     DE
        INC     C
        DJNZ    .loop

        ; String too long, skip rest
.skip_rest:
        LD      A,(HL)
        OR      A
        JR      Z,.error
        CP      ''''
        JR      Z,.check_escape
        INC     HL
        JR      .skip_rest

.check_escape:
        ; Check for escaped quote ('')
        INC     HL
        LD      A,(HL)
        CP      ''''            ; Another quote = escaped quote
        JR      NZ,.done

        ; It's an escaped quote, store it
        LD      A,B
        OR      A               ; Buffer full?
        JR      Z,.skip_rest
        LD      A,''''
        LD      (DE),A
        INC     DE
        INC     C
        DEC     B
        INC     HL
        JR      .loop

.done:
        XOR     A
        LD      (DE),A          ; Null terminate
        LD      A,C
        LD      (LEX_STRING_LEN),A
        LD      (LEX_PTR),HL
        LD      A,TOK_STRING
        LD      (LEX_TOKEN),A
        RET

.error:
        LD      (LEX_PTR),HL
        LD      A,TOK_ERROR
        LD      (LEX_TOKEN),A
        RET

;----------------------------------------------------------------------
; LEX_OPERATOR - Parse operator or punctuation
;
; Input:  HL = pointer to character
; Output: A = token type
;----------------------------------------------------------------------
LEX_OPERATOR:
        LD      HL,(LEX_PTR)
        LD      A,(HL)

        ; Single character operators
        CP      '+'
        JR      Z,.plus
        CP      '-'
        JR      Z,.minus
        CP      '*'
        JR      Z,.star
        CP      '/'
        JR      Z,.slash
        CP      '('
        JR      Z,.lparen
        CP      ')'
        JR      Z,.rparen
        CP      ';'
        JR      Z,.semi
        CP      ','
        JR      Z,.comma
        CP      '.'
        JR      Z,.period
        CP      '='
        JR      Z,.eq
        CP      '['
        JR      Z,.lbracket
        CP      ']'
        JR      Z,.rbracket

        ; Two character operators
        CP      ':'
        JP      Z,.colon_or_assign
        CP      '<'
        JP      Z,.lt_or_le_or_ne
        CP      '>'
        JP      Z,.gt_or_ge

        ; Unknown character - error
        INC     HL
        LD      (LEX_PTR),HL
        LD      A,TOK_ERROR
        LD      (LEX_TOKEN),A
        RET

.plus:
        LD      A,TOK_PLUS
        JR      .single_char
.minus:
        LD      A,TOK_MINUS
        JR      .single_char
.star:
        LD      A,TOK_STAR
        JR      .single_char
.slash:
        LD      A,TOK_DIV
        JR      .single_char
.lparen:
        LD      A,TOK_LPAREN
        JR      .single_char
.rparen:
        LD      A,TOK_RPAREN
        JR      .single_char
.semi:
        LD      A,TOK_SEMI
        JR      .single_char
.comma:
        LD      A,TOK_COMMA
        JR      .single_char
.period:
        LD      A,TOK_PERIOD
        JR      .single_char
.eq:
        LD      A,TOK_EQ
        JR      .single_char
.lbracket:
        LD      A,TOK_LBRACKET
        JR      .single_char
.rbracket:
        LD      A,TOK_RBRACKET
        JR      .single_char

.single_char:
        INC     HL
        LD      (LEX_PTR),HL
        LD      (LEX_TOKEN),A
        RET

.colon_or_assign:
        INC     HL
        LD      A,(HL)
        CP      '='
        JR      NZ,.just_colon
        ; It's :=
        INC     HL
        LD      (LEX_PTR),HL
        LD      A,TOK_ASSIGN
        LD      (LEX_TOKEN),A
        RET
.just_colon:
        LD      (LEX_PTR),HL
        LD      A,TOK_COLON
        LD      (LEX_TOKEN),A
        RET

.lt_or_le_or_ne:
        INC     HL
        LD      A,(HL)
        CP      '='
        JR      NZ,.check_ne
        ; It's <=
        INC     HL
        LD      (LEX_PTR),HL
        LD      A,TOK_LE
        LD      (LEX_TOKEN),A
        RET
.check_ne:
        CP      '>'
        JR      NZ,.just_lt
        ; It's <>
        INC     HL
        LD      (LEX_PTR),HL
        LD      A,TOK_NE
        LD      (LEX_TOKEN),A
        RET
.just_lt:
        LD      (LEX_PTR),HL
        LD      A,TOK_LT
        LD      (LEX_TOKEN),A
        RET

.gt_or_ge:
        INC     HL
        LD      A,(HL)
        CP      '='
        JR      NZ,.just_gt
        ; It's >=
        INC     HL
        LD      (LEX_PTR),HL
        LD      A,TOK_GE
        LD      (LEX_TOKEN),A
        RET
.just_gt:
        LD      (LEX_PTR),HL
        LD      A,TOK_GT
        LD      (LEX_TOKEN),A
        RET

;----------------------------------------------------------------------
; LEX_LOOKUP_KW - Look up identifier in keyword table
;
; Input:  LEX_IDENT = identifier to look up
; Output: CF = 1 if keyword found, A = token
;         CF = 0 if not a keyword
;----------------------------------------------------------------------
LEX_LOOKUP_KW:
        LD      HL,KEYWORD_TABLE

.loop:
        LD      A,(HL)
        OR      A               ; End of table?
        JR      Z,.not_found

        PUSH    HL              ; Save table position
        LD      B,A             ; B = token value
        INC     HL              ; Skip token byte

        ; Compare with LEX_IDENT
        LD      DE,LEX_IDENT
.cmp_loop:
        LD      A,(DE)
        LD      C,(HL)
        OR      A               ; End of LEX_IDENT?
        JR      Z,.check_end
        CP      C
        JR      NZ,.no_match
        INC     HL
        INC     DE
        JR      .cmp_loop

.check_end:
        ; LEX_IDENT ended, check if table entry also ended
        LD      A,C
        OR      A
        JR      NZ,.no_match

        ; Match found!
        POP     HL              ; Clean up stack
        LD      A,B             ; A = token
        SCF                     ; Set carry
        RET

.no_match:
        POP     HL              ; Restore table position
        ; Skip to next entry
        INC     HL              ; Already past token byte
.skip_string:
        LD      A,(HL)
        INC     HL
        OR      A
        JR      NZ,.skip_string
        JR      .loop

.not_found:
        OR      A               ; Clear carry
        RET

;======================================================================
; Keyword Table
;
; Format: token_byte, "KEYWORD", 0
;======================================================================

KEYWORD_TABLE:
        DB      TOK_PROGRAM,    "PROGRAM",0
        DB      TOK_VAR,        "VAR",0
        DB      TOK_BEGIN,      "BEGIN",0
        DB      TOK_END,        "END",0
        DB      TOK_IF,         "IF",0
        DB      TOK_THEN,       "THEN",0
        DB      TOK_ELSE,       "ELSE",0
        DB      TOK_WHILE,      "WHILE",0
        DB      TOK_DO,         "DO",0
        DB      TOK_FOR,        "FOR",0
        DB      TOK_TO,         "TO",0
        DB      TOK_DOWNTO,     "DOWNTO",0
        DB      TOK_PROCEDURE,  "PROCEDURE",0
        DB      TOK_WRITE,      "WRITE",0
        DB      TOK_WRITELN,    "WRITELN",0
        DB      TOK_READ,       "READ",0
        DB      TOK_READLN,     "READLN",0
        DB      TOK_INTEGER_T,  "INTEGER",0
        DB      TOK_BOOLEAN_T,  "BOOLEAN",0
        DB      TOK_CHAR_T,     "CHAR",0
        DB      TOK_REAL_T,     "REAL",0
        DB      TOK_TRUE,       "TRUE",0
        DB      TOK_FALSE,      "FALSE",0
        DB      TOK_AND,        "AND",0
        DB      TOK_OR,         "OR",0
        DB      TOK_NOT,        "NOT",0
        DB      TOK_DIV,        "DIV",0
        DB      TOK_MOD,        "MOD",0
        DB      0               ; End of table

;======================================================================
; Token Name Table (for debugging)
;======================================================================

TOKEN_NAMES:
        DW      TN_EOF          ; 0
        DW      TN_INTEGER      ; 1
        DW      TN_IDENT        ; 2
        DW      TN_STRING       ; 3

TN_EOF:         DB      "EOF",0
TN_INTEGER:     DB      "INT",0
TN_IDENT:       DB      "ID",0
TN_STRING:      DB      "STR",0
