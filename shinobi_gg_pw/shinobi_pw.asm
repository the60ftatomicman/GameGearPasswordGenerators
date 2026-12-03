; The G.G. Shinobi password-entry patch (WLA-DX).
; Bank 2 free space: $BE2B-$BFFF.  Bank 15 free space: $BE74-$BFFF.

.MEMORYMAP
   SLOTSIZE $4000
   DEFAULTSLOT 0
   SLOT 0 $0000
   SLOT 1 $4000
   SLOT 2 $8000
.ENDME

.ROMBANKMAP
   BANKSTOTAL 16
   BANKSIZE $4000
   BANKS 16
.ENDRO

.BACKGROUND "GGShinobi.gg"

.DEFINE RAM_INPUT_HELD  $D1AD
.DEFINE RAM_INPUT_NEW   $D1AE
.DEFINE RAM_GAME_MODE   $D200
.DEFINE RAM_CUR_HP      $D20B
.DEFINE RAM_MAX_HP      $D20C
.DEFINE RAM_NINJAS      $D21C
.DEFINE RAM_NINJA_MAGIC $D21E
.DEFINE RAM_TEXT_CURSOR $D129
.DEFINE RAM_TEXT_FLAGS  $D10F
.DEFINE PW_BUF          $C300
.DEFINE PW_CURSOR       $C305
.DEFINE PW_ACTIVE       $C306
.DEFINE RAM_FRAME_TASKS $D300

.DEFINE ROM_CLEAR_VRAM  $0207
.DEFINE ROM_DISPLAY_ON  $0535
.DEFINE ROM_INIT_TEXT   $0949
.DEFINE ROM_RESET_SCREEN $10DC
.DEFINE ROM_SFX_PLAY    $117C
.DEFINE ROM_LOAD_PAL    $11D4
.DEFINE ROM_LOAD_FONT   $1297
.DEFINE ROM_PRINT_HEX   $7A3F
.DEFINE ROM_PRINT_STRING $1306

; Cursor position: first digit column, and the row just below the digits.
.DEFINE CUR_X $0C
.DEFINE CUR_Y $0D

; The title routine reaches this only after a newly pressed Start.  It keeps
; normal Start on state $02 and selects State $08 for held Up or Down.
.BANK 0 SLOT 0
.SLOT 0
.ORGA $3A96
    ld a, (RAM_INPUT_HELD)
    and $03
    ld a, $02
    jr z, +
    ld a, $08
+:

; State $08 starts with Bank 1 in Slot 1 and Bank 2 in Slot 2.
.BANK 1 SLOT 1
.SLOT 1
.ORGA $7974
    jp State08Bank2Thunk
    nop
    nop
    nop
    nop
    nop
    nop

; Mapper thunks fall through at the same CPU address in the newly mapped bank.
.BANK 2 SLOT 2
.SLOT 2
.ORGA $BE74
State08Bank2Thunk:
    ld a, $0F
    ld ($FFFF), a

.BANK 15 SLOT 2
.SLOT 2
.ORGA $BE79
    jp State08Bank15

State08Bank15:
    ld a, (PW_ACTIVE)
    or a
    jr nz, State08ToPasswordFrame
    ld a, (RAM_INPUT_HELD)
    bit 1, a
    jr nz, State08ToPasswordInit

; Down+Start continues the stock sound-test setup.
State08ToSoundInit:
    ld a, $02
    ld ($FFFF), a

.BANK 2 SLOT 2
.SLOT 2
.ORGA $BE8E
    jp SoundTestInitBank2

.BANK 15 SLOT 2
.SLOT 2
.ORGA $BE90
State08ToPasswordInit:
    ld a, $02
    ld ($FFFF), a

.BANK 2 SLOT 2
.SLOT 2
.ORGA $BE95
    jp PasswordInitBank2

.BANK 15 SLOT 2
.SLOT 2
.ORGA $BE9A
State08ToPasswordFrame:
    ld a, $02
    ld ($FFFF), a

.BANK 2 SLOT 2
.SLOT 2
.ORGA $BE9F
    jp PasswordFrameBank2

; Password and sound-test implementation.
.BANK 2 SLOT 2
.SLOT 2
.ORGA $BEA2
SoundTestInitBank2:
    call ROM_RESET_SCREEN
    ld hl, $201E
    call ROM_INIT_TEXT
    jp $797D

PasswordInitBank2:
    xor a
    ld (PW_ACTIVE), a
    ld (PW_CURSOR), a
    ld hl, PW_BUF
    ld b, 4
@clear:
    ld (hl), a
    inc hl
    djnz @clear
    call InitMenuScreen
    ld a, $01
    ld (PW_ACTIVE), a
    ld de, $7974
    call $0FC9
    jp $10EE

PasswordFrameBank2:
    call DrawPasswordRow
    call DrawCursor
    ld a, (RAM_INPUT_NEW)
    ld hl, PW_CURSOR
    bit 2, a
    jr nz, @left
    bit 3, a
    jr nz, @right
    bit 0, a
    jr nz, @inc
    bit 1, a
    jr nz, @dec
    bit 5, a
    jr nz, @cancel
    and $50
    jr nz, @submit
    ret
@left:
    dec (hl)
    jp p, PasswordFrameDone
    ld (hl), 3
    ret
@right:
    inc (hl)
    ld a, (hl)
    cp 4
    ret c
    ld (hl), 0
    ret
@inc:
    call GetCursorPtr
    inc (hl)
    jr @mask
@dec:
    call GetCursorPtr
    dec (hl)
@mask:
    ld a, (hl)
    and $0F
    ld (hl), a
PasswordFrameDone:
    ret
@submit:
    call ValidateAndDecode
    jr c, @bad
    ; Values have now been written directly to the GG Shinobi 1 bonus RAM.
    ; Enter State $02 only after those writes have completed.
    ld a, $02
    ld (RAM_GAME_MODE), a
    xor a
    ld (PW_ACTIVE), a
    ld (RAM_FRAME_TASKS), a
    ; $107B resets SP and dispatches the selected state.
    jp $107B
@bad:
    ld a, $02
    call ROM_SFX_PLAY
    xor a
    ld (PW_ACTIVE), a
    ld (RAM_GAME_MODE), a
    ld (RAM_FRAME_TASKS), a
    jp $107B
@cancel:
    xor a
    ld (PW_ACTIVE), a
    ld (RAM_GAME_MODE), a
    ld (RAM_FRAME_TASKS), a
    ret

ValidateAndDecode:
    ; Ninja field is a single hexadecimal value 0-F in digit 2.
    ; Digit 1 must be zero.
    ld a, (PW_BUF + 0)
    cp $02
    jr nc, @invalid

    ; Ninja magic is the high nibble of the second byte (digit 3), 0-9.
    ld a, (PW_BUF + 2)
    and $0F
    cp $0A
    jr nc, @invalid

    ; Health is the low nibble of the second byte (digit 4), 0-A.
    ld a, (PW_BUF + 3)
    and $0F
    cp $0B
    jr nc, @invalid
    ;; Test ot make sure it's above 4
    cp $04
    jr c, @invalid
    ;; Test to make sure its EVEN
    bit 0, a
    jr nz, @invalid

    ; Apply immediately here.  No later State $01 callback or pending flag
    ; is involved, so a write breakpoint on these addresses should trigger
    ; as soon as a valid password is submitted.
    ld a, (PW_BUF + 0)
    and $0F
    rlca
    rlca
    rlca
    rlca
    ld b, a

    ld a, (PW_BUF + 1)
    and $0F
    or b
    ld (RAM_NINJAS), a

    ld a, (PW_BUF + 2)
    and $0F
    ld (RAM_NINJA_MAGIC), a

    ld a, (PW_BUF + 3)
    and $0F
    ld (RAM_CUR_HP), a
    ld (RAM_MAX_HP), a
    or a
    ret
@invalid:
    scf
    ret

InitMenuScreen:
    call ROM_RESET_SCREEN
    ld hl, $201E
    call ROM_INIT_TEXT
    call ROM_CLEAR_VRAM
    ld de, $0020
    call ROM_LOAD_FONT
    call ROM_LOAD_PAL
    call ROM_DISPLAY_ON
    ld hl, $0FFF
    ld (RAM_TEXT_CURSOR), hl
    ld hl, RAM_TEXT_FLAGS
    set 0, (hl)
    ld hl, PasswordText
    jp ROM_PRINT_STRING

DrawPasswordRow:
    ld a, $01
    ld ($FFFE), a
    ld bc, (PW_BUF + 0)
    ld hl, $C318
    call PrintPair
    ld bc, (PW_BUF + 2)
    ld hl, $C31C
    jp PrintPair

PrintPair:
    ld a, c
    rlca
    rlca
    rlca
    rlca
    or b
    jp ROM_PRINT_HEX

; $1306 consumes position-prefixed strings.  The format is the same one used
; by the stock sound test at Bank 1:$7A63.
PasswordText:
    .db $0B, $09, "PASSWORD", $00
    .db $0A, $0A, "ENTER CODE", $00
    .db $0B, $0C, "-", $00
    .db $FF

; ---- Cursor + GetCursorPtr, in the free gap $BE2B-$BE73 (59 of 73 bytes) ----
.BANK 2 SLOT 2
.SLOT 2
.ORGA $BE2B
DrawCursor:
    ld a, (PW_CURSOR)
    add a, a
    add a, a
    add a, a            ; A = cursor * 8
    ld e, a
    ld d, 0
    ld hl, Cur0
    add hl, de
    jp ROM_PRINT_STRING

; Each string must stay exactly 8 bytes, or the *8 math breaks.
Cur0: .db CUR_X, CUR_Y, "-   ", $00, $FF
Cur1: .db CUR_X, CUR_Y, " -  ", $00, $FF
Cur2: .db CUR_X, CUR_Y, "  - ", $00, $FF
Cur3: .db CUR_X, CUR_Y, "   -", $00, $FF

GetCursorPtr:
    ld a, (PW_CURSOR)
    ld e, a
    ld d, 0
    ld hl, PW_BUF
    add hl, de
    ret