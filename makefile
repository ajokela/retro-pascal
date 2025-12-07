# kz80_pascal Makefile
# Builds Z80 Pascal interpreter using sjasmplus

ASM = sjasmplus
ASMFLAGS = --lst --lstlab --msg=war

SRC = firmware/pascal.z80.asm
BIN = firmware/pascal.z80.bin
LST = firmware/pascal.z80.lst
ROM_H = rom_pascal.h

.PHONY: all clean rom analyze

all: $(ROM_H)

$(BIN): $(SRC) firmware/*.z80.asm
	$(ASM) $(ASMFLAGS) $(SRC)

$(ROM_H): $(BIN)
	./bin2header.sh $(BIN) $(ROM_H)

clean:
	rm -f $(BIN) $(LST) $(ROM_H) firmware/*.lst

analyze:
	scan-build-15 arduino-cli -b arduino:avr:mega compile kz80_pascal.ino
