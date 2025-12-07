# Retro Pascal

A minimal Pascal interpreter for the RetroShield Z80 running on Arduino Mega.

## Features

- Native Z80 Pascal interpreter (runs on the Z80, not the Arduino)
- MC6850 ACIA serial I/O (emulated by Arduino)
- Interactive expression evaluation mode
- Integer and boolean arithmetic
- Floating point support (experimental)

## Current Status: v0.1.3

Expression evaluation mode is working. You can enter Pascal expressions at the prompt and see results.

```
Retro Pascal v0.1.3
For RetroShield Z80
(Expression Eval Mode)

> 2 + 3
5
> 10 * 4 + 2
42
> TRUE AND FALSE
FALSE
```

## Pascal Subset

### Implemented
- Integer literals and arithmetic: `+`, `-`, `*`, `DIV`, `MOD`
- Boolean literals: `TRUE`, `FALSE`
- Boolean operators: `AND`, `OR`, `NOT`
- Comparison operators: `=`, `<>`, `<`, `>`, `<=`, `>=`
- Parenthesized expressions
- Unary minus

### Planned
- `PROGRAM`, `VAR`, `BEGIN`/`END`
- Types: `INTEGER`, `BOOLEAN`, `CHAR`
- Statements: `:=`, `IF`/`THEN`/`ELSE`, `WHILE`/`DO`, `FOR`/`TO`/`DO`
- I/O: `WRITE`, `WRITELN`, `READ`, `READLN`
- `PROCEDURE` declarations

## Building

### Prerequisites

- [sjasmplus](https://github.com/z00m128/sjasmplus) Z80 assembler
- Arduino CLI or Arduino IDE
- RetroShield Z80 + Arduino Mega

### Build Commands

```bash
# Build the Z80 ROM
make

# Upload to Arduino Mega
arduino-cli compile -b arduino:avr:mega kz80_pascal.ino
arduino-cli upload -b arduino:avr:mega -p /dev/ttyACM0 kz80_pascal
```

## Memory Map

### ROM ($0000-$1FFF, 8KB)
- $0000-$003F: Reset and interrupt vectors
- $0040-$00FF: ACIA driver routines
- $0100+: Lexer, parser, runtime

### RAM ($2000-$37FF, 6KB)
- $2000-$20FF: Serial buffer
- $2100-$21FF: Input line buffer
- $2200-$22FF: Token buffer
- $2300-$24FF: Symbol table
- $2500-$25FF: Expression stack
- $2600+: Program and variable storage

## Hardware

Uses the [RetroShield Z80](https://www.interlockelectronics.com/retroshield-z80/) with Arduino Mega emulating:
- MC6850 ACIA at I/O ports $80 (control) and $81 (data)
- 8KB ROM at $0000-$1FFF
- 6KB RAM at $2000-$37FF

## Project Structure

```
kz80_pascal/
├── kz80_pascal.ino      # Arduino sketch
├── pins2_arduino.h      # Fast GPIO library
├── rom_pascal.h         # Generated ROM (PROGMEM)
├── makefile             # Build automation
├── bin2header.sh        # Binary to C header converter
└── firmware/
    ├── pascal.z80.asm   # Main source (includes others)
    ├── lexer.z80.asm    # Tokenizer
    ├── parser.z80.asm   # Recursive descent parser
    ├── runtime.z80.asm  # Math, I/O, symbol table
    ├── statements.z80.asm
    ├── program.z80.asm
    └── float.z80.asm    # Floating point (experimental)
```

## License

Copyright (c) 2025 Alex Jokela

Licensed under the BSD 3-Clause License. See [LICENSE](LICENSE) for details.
