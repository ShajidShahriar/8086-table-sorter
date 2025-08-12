; ============================================================
; 8086 emu8086  Interactive Table with Sort
; Spec
;   up to 10 columns, up to 50 rows, 8 bytes per cell
;   column name 8 bytes plus 1 byte type 0 numeric 1 string
;   sort rule numeric descending, string ASCII ascending
; ============================================================

.MODEL SMALL
.STACK 100h

.DATA
MAX_COLS        EQU 10
MAX_ROWS        EQU 50
CELL_SIZE       EQU 8
COL_DEF_SIZE    EQU 9

NUM_COLS        DB 0
NUM_ROWS        DB 0
ROW_SIZE        DB 0                 ; NUM_COLS * 8
SORT_COL_IDX    DB 0                 ; 0 based
SORT_COL_TYPE   DB 0                 ; 0 num 1 str
COL_OFFSET      DW 0                 ; SORT_COL_IDX * 8
CUR_COL         DB 0

COL_DEFS        DB MAX_COLS * COL_DEF_SIZE DUP(0)
TABLE_DATA      DB MAX_ROWS * MAX_COLS * CELL_SIZE DUP(0)
TEMP_ROW        DB MAX_COLS * CELL_SIZE DUP(0)
TEMP_PRINT      DB '        ','$'

IN_NUM          DB 6,0,6 DUP(0)
IN_CELL         DB 8,0,8 DUP(0)

MSG_WELCOME     DB 13,10,'--- 8086 Table Sorter ---',13,10,'$'
ASK_NCOL        DB 'How many columns 1..10? $'
ASK_NROW        DB 'How many rows 1..50? $'
ASK_COLNAME     DB 13,10,'Enter name for column #$'
ASK_COLTYPE     DB '  Type [N=number, S=string]: $'
ASK_ROW         DB 13,10,'Row #$'
ASK_VALUE1      DB '  Enter value for "$'
ASK_VALUE2      DB '" : $'
LAB_SORT        DB 13,10,'Select column to sort by 1..', '$'
MSG_SORTING     DB 13,10,'Sorting...',13,10,'$'
MSG_TABLE       DB 13,10,'Table:',13,10,'$'
MSG_DONE        DB 13,10,'Sorted table:',13,10,'$'
MSG_ERR         DB 13,10,'Invalid input. Try again.',13,10,'$'
SEP_BAR         DB '|$'
SPC1            DB ' $'
NEWLINE         DB 13,10,'$'  
MSG_ERR_STR     DB 13,10,'Invalid string. Numeric-only value not allowed.',13,10,'$'
MSG_ERR_NAME    DB 13,10,'Invalid column name. Must contain a non-space.',13,10,'$'



.CODE
MAIN PROC
    mov ax, @DATA
    mov ds, ax
    mov es, ax 
    cld

    lea dx, MSG_WELCOME
    call Puts

GET_NCOL:
    lea dx, ASK_NCOL
    call Puts
    call ReadNumber              ; AX
    cmp ax, 1
    jb  BAD_NCOL
    cmp ax, 10
    ja  BAD_NCOL
    mov [NUM_COLS], al
    jmp OK_NCOL
BAD_NCOL:
    lea dx, MSG_ERR
    call Puts
    jmp GET_NCOL
OK_NCOL:

    mov al, [NUM_COLS]
    mov ah, 0
    mov cl, 3
    shl ax, cl
    mov [ROW_SIZE], al

    mov bl, 0
DEF_COL_LOOP:
    mov al, [NUM_COLS]
    cmp bl, al
    jae DEF_COL_DONE

    lea dx, ASK_COLNAME
    call Puts
    mov al, bl
    inc al
    xor ah, ah
    call PrintSmallDec

    lea dx, SPC1
    call Puts

READ_COLNAME:
    call ReadCellNonEmpty 
        ; reject all-space names
    mov si, OFFSET IN_CELL+2
    mov cl, [IN_CELL+1]
    mov bh, 0                 ; flag: found non-space
RCN_SCAN:
    jcxz RCN_SCAN_DONE
    mov al, [si]
    inc si
    dec cl
    cmp al, ' '
    je  RCN_SCAN
    mov bh, 1
    jmp RCN_SCAN_DONE
RCN_SCAN_DONE:
    cmp bh, 1
    je  RCN_NAME_OK
    lea dx, MSG_ERR_NAME
    call Puts
    jmp READ_COLNAME
RCN_NAME_OK:

    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, bl
    mul dl
    add di, ax
    mov si, OFFSET IN_CELL+2
    mov cx, 8
    mov dh, [IN_CELL+1]
RCN_COPY:
    cmp dh, 0
    je  RCN_SPACE
    mov al, [si]
    inc si
    dec dh
    jmp RCN_STORE
RCN_SPACE:
    mov al, ' '
RCN_STORE:
    cmp al, '$'
    jne RCN_ST
    mov al, ' '
RCN_ST:
    stosb

    loop RCN_COPY

    lea dx, ASK_COLTYPE
    call Puts
GET_TYPE:
    call ReadCharUpper
    cmp al, 'N'
    je  SET_NUM
    cmp al, 'S'
    je  SET_STR
    lea dx, MSG_ERR
    call Puts
    jmp GET_TYPE
SET_NUM:
    ; write type 0 at COL_DEFS + col*9 + 8
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, bl
    mul dl
    add di, ax
    add di, 8
    mov byte ptr [di], 0
    jmp TYPE_OK

SET_STR:
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, bl
    mul dl
    add di, ax
    add di, 8
    mov byte ptr [di], 1
    jmp TYPE_OK

TYPE_OK:
    inc bl
    jmp DEF_COL_LOOP
DEF_COL_DONE:

GET_NROW:
    lea dx, ASK_NROW
    call Puts
    call ReadNumber
    cmp ax, 1
    jb  BAD_NROW
    cmp ax, 50
    ja  BAD_NROW
    mov [NUM_ROWS], al
    jmp OK_NROW
BAD_NROW:
    lea dx, MSG_ERR
    call Puts
    jmp GET_NROW
OK_NROW:

    mov bl, 0
READ_ROWS_OUTER:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae READ_ROWS_DONE

    lea dx, ASK_ROW
    call Puts
    mov al, bl
    inc al
    xor ah, ah
    call PrintSmallDec

    lea dx, NEWLINE
    call Puts

    mov byte ptr [CUR_COL], 0
READ_ROWS_INNER:
    mov al, [NUM_COLS]
    mov dl, [CUR_COL]
    cmp dl, al
    jae ROW_NEXT

    lea dx, ASK_VALUE1
    call Puts

    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [CUR_COL]
    mul dl
    add di, ax

    push di
    mov si, di
    mov di, OFFSET TEMP_PRINT
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$'
    lea dx, TEMP_PRINT
    call Puts
    pop di

    lea dx, ASK_VALUE2
    call Puts

READ_CELL_VALUE:
    call ReadCellNonEmpty
       ; type byte at [di+8]   0 = numeric   1 = string
    mov al, [di+8]
    cmp al, 0
    je  NUM_COLUMN

; -------- string column: reject if it looks like a number --------
STR_COLUMN:
    push si
    mov si, OFFSET IN_CELL+2
    mov cl, [IN_CELL+1]
    call ValidateNumeric          ; CF clear means it IS numeric
    pop si
    jnc STR_IS_NUMERIC            ; then reject and re-prompt
    jmp STORE_CELL

STR_IS_NUMERIC:
    lea dx, MSG_ERR_STR
    call Puts
    jmp READ_CELL_VALUE

; -------- numeric column: must be numeric --------
NUM_COLUMN:
    push si
    mov si, OFFSET IN_CELL+2
    mov cl, [IN_CELL+1]
    call ValidateNumeric          ; CF clear means OK
    pop si
    jc NOT_NUMERIC
    jmp STORE_CELL

NOT_NUMERIC:
    lea dx, MSG_ERR
    call Puts
    jmp READ_CELL_VALUE


STORE_CELL:
    mov si, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add si, ax
    mov al, [CUR_COL]
    mov ah, 0
    mov cl, 3
    shl ax, cl
    add si, ax

mov di, si
mov cx, 8
mov si, OFFSET IN_CELL+2     ; use SI as the source pointer
mov dh, [IN_CELL+1]
COPY_CELL_LOOP:
    cmp dh, 0
    je  PAD_CELL
    lodsb                     ; AL = [SI], SI++
    dec dh
    jmp STORE_CELL_BYTE
PAD_CELL:
    mov al, ' '
STORE_CELL_BYTE:
    cmp al, '$'
    jne SCB_ST
    mov al, ' '
SCB_ST:
    stosb
                     ; [DI] = AL, DI++
    loop COPY_CELL_LOOP


    inc byte ptr [CUR_COL]
    jmp READ_ROWS_INNER

ROW_NEXT:
    inc bl
    jmp READ_ROWS_OUTER
READ_ROWS_DONE:

    lea dx, MSG_TABLE
    call Puts
    call PrintTable

ASK_SORT:
    lea dx, LAB_SORT
    call Puts
    mov al, [NUM_COLS]
    mov ah, 0
    call PrintSmallDec
    lea dx, SPC1
    call Puts
    call ReadNumber
    cmp ax, 1
    jb  BAD_SCOL
    mov dl, [NUM_COLS]
    cmp al, dl
    ja  BAD_SCOL
    dec al
    mov [SORT_COL_IDX], al
    jmp OK_SCOL
BAD_SCOL:
    lea dx, MSG_ERR
    call Puts
    jmp ASK_SORT
OK_SCOL:

    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [SORT_COL_IDX]
    mul dl
    add di, ax
    mov al, [di+8]
    mov [SORT_COL_TYPE], al

    mov al, [SORT_COL_IDX]
    mov ah, 0
    mov cl, 3
    shl ax, cl
    mov [COL_OFFSET], ax

    lea dx, MSG_SORTING
    call Puts

    call SelectionSortRows

    lea dx, MSG_DONE
    call Puts
    call PrintTable

    mov ah, 4Ch
    int 21h
MAIN ENDP

; ---------------- helpers ----------------

Puts PROC
    mov ah, 09h
    int 21h
    ret
Puts ENDP

NewLn PROC
    lea dx, NEWLINE
    mov ah, 09h
    int 21h
    ret
NewLn ENDP

ReadCharUpper PROC
    mov ah, 01h
    int 21h
    cmp al, 'a'
    jb  RCU_OK
    cmp al, 'z'
    ja  RCU_OK
    sub al, 32
RCU_OK:
    ret
ReadCharUpper ENDP

; Read unsigned small integer to AX
; ---------- ReadNumber: returns AX, retries on bad input ----------
ReadNumber PROC 
    push bx
RN_AGAIN:
    mov byte ptr [IN_NUM+1], 0
    lea dx, IN_NUM
    mov ah, 0Ah
    int 21h

    xor cx, cx
    mov cl, [IN_NUM+1]
    jcxz RN_BAD

    mov si, OFFSET IN_NUM+2
    xor ax, ax                ; accumulator

RN_LOOP:
    mov dl, [si]
    inc si
    cmp dl, '0'
    jb RN_BAD
    cmp dl, '9'
    ja RN_BAD
    sub dl, '0'               ; DL = digit 0..9

    mov bl, dl                ; preserve digit
    xor bh, bh                ; BX = digit

    ; AX = AX*10 + BX   (safe, DL no longer touched)
    mov dx, ax
    shl ax, 1                 ; *2
    shl dx, 3                 ; *8
    add ax, dx                ; *10
    add ax, bx                ; + digit

    loop RN_LOOP
    pop bx
    ret
RN_BAD:
    lea dx, MSG_ERR
    call Puts
    jmp RN_AGAIN
ReadNumber ENDP


ReadCellNonEmpty PROC
RC_AGAIN:
    mov byte ptr [IN_CELL+1], 0
    lea dx, IN_CELL
    mov ah, 0Ah
    int 21h
    mov cl, [IN_CELL+1]
    jcxz RC_BAD
    ret
RC_BAD:
    lea dx, MSG_ERR
    call Puts
    jmp RC_AGAIN
ReadCellNonEmpty ENDP

; accept optional sign then digits only
; DS:SI points to text, CL is length
; CF clear on ok, set on error
ValidateNumeric PROC
    push ax
    push cx
    push si
    stc
    cmp cl, 0
    je VN_DONE
    mov al, [si]
    cmp al, '+'
    je VN_SIGN
    cmp al, '-'
    je VN_SIGN
    jmp VN_DIG
VN_SIGN:
    inc si
    dec cl
    cmp cl, 0
    je VN_DONE
VN_DIG:
VN_LOOP:
    mov al, [si]
    inc si
    cmp al, '0'
    jb VN_BAD
    cmp al, '9'
    ja VN_BAD
    dec cl
    jnz VN_LOOP
    clc
    jmp VN_EXIT
VN_BAD:
    stc
VN_EXIT:
VN_DONE:
    pop si
    pop cx
    pop ax
    ret
ValidateNumeric ENDP

; parse fixed 8 char numeric field at DS:SI to AX signed
; ---------- Str8ToInt: parse 8-char field at DS:SI into AX signed ----------
Str8ToInt PROC
    push bx
    push cx
    push si
    push di
    push dx

    xor ax, ax
    xor di, di                ; sign flag 0 plus, 1 minus
    mov cx, 8

; skip leading spaces
S2I_SKIP:
    cmp cx, 0
    je  S2I_APPLY
    mov dl, [si]
    cmp dl, ' '
    jne S2I_SIGNCHK
    inc si
    dec cx
    jmp S2I_SKIP

S2I_SIGNCHK:
    cmp dl, '-'
    jne S2I_PLS
    mov di, 1
    inc si
    dec cx
    jmp S2I_BODY
S2I_PLS:
    cmp dl, '+'
    jne S2I_BODY
    inc si
    dec cx

S2I_BODY:
    cmp cx, 0
    je  S2I_APPLY
S2I_LOOP:
    cmp cx, 0
    je  S2I_APPLY
    mov dl, [si]
    cmp dl, '0'
    jb  S2I_APPLY
    cmp dl, '9'
    ja  S2I_APPLY
    sub dl, '0'               ; DL = digit

     mov bl, dl
    xor bh, bh                ; BX = digit

    ; precheck for overflow before AX = AX*10 + BX
    cmp di, 0                 ; di = 0 positive, 1 negative
    jne S2I_NEG_LIMIT

    ; positive limit 32767
    cmp ax, 3276
    ja  S2I_POS_CLAMP
    jne S2I_OK_ADD
    cmp bl, 7
    ja  S2I_POS_CLAMP
    jmp S2I_OK_ADD

S2I_NEG_LIMIT:
    ; negative limit magnitude 32768
    cmp ax, 3276
    ja  S2I_NEG_CLAMP
    jne S2I_OK_ADD
    cmp bl, 8
    ja  S2I_NEG_CLAMP

S2I_OK_ADD:
    mov dx, ax
    shl ax, 1                 ; *2
    shl dx, 3                 ; *8
    add ax, dx                ; *10
    add ax, bx                ; + digit
    jmp S2I_ADD_DONE

S2I_POS_CLAMP:
    mov ax, 32767
    jmp S2I_CONSUME_TAIL

S2I_NEG_CLAMP:
    mov ax, 8000h             ; magnitude 32768, sign will be applied later
    ; fall through to consume tail
S2I_CONSUME_TAIL:
    ; consume remaining digit characters so SI and CX stay consistent
S2I_CONSUME_LOOP:
    cmp cx, 0
    je  S2I_ADD_DONE
    mov dl, [si]
    cmp dl, '0'
    jb  S2I_ADD_DONE
    cmp dl, '9'
    ja  S2I_ADD_DONE
    inc si
    dec cx
    jmp S2I_CONSUME_LOOP

S2I_ADD_DONE:


    inc si
    dec cx
    jmp S2I_LOOP

S2I_APPLY:
    cmp di, 0
    je  S2I_DONE
    neg ax
S2I_DONE:
    pop dx
    pop di
    pop si
    pop cx
    pop bx
    ret
Str8ToInt ENDP


; compare 8 byte fields at DS:SI and DS:DI
; CF set if left < right, ZF set if equal
Str8Cmp PROC
    push ax
    push cx
    push si
    push di
    mov cx, 8
S8_LOOP:
    mov al, [si]
    mov ah, [di]
    cmp al, ah
    jne S8_DECIDE
    inc si
    inc di
    loop S8_LOOP
    ; equal: set ZF=1, CF=0
    xor ax, ax
    cmp ax, ax
    pop di
    pop si
    pop cx
    pop ax
    ret

S8_DECIDE:
    pop di
    pop si
    pop cx
    pop ax
    ret
Str8Cmp ENDP

MemCopy PROC
    push cx
    push si
    push di
    cld
    rep movsb
    pop di
    pop si
    pop cx
    ret
MemCopy ENDP

SwapRows PROC
    push ax
    push bx
    push cx
    push si
    push di

    mov si, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add si, ax

    mov di, OFFSET TABLE_DATA
    mov al, bh
    mul byte ptr [ROW_SIZE]
    add di, ax

    mov cl, [ROW_SIZE]
    mov ch, 0

    push di
    mov di, OFFSET TEMP_ROW
    push cx
    call MemCopy
    pop cx
    pop di

    push si
    mov si, di
    mov di, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add di, ax
    call MemCopy
    pop si

    mov si, OFFSET TEMP_ROW
    mov di, OFFSET TABLE_DATA
    mov al, bh
    mul byte ptr [ROW_SIZE]
    add di, ax
    call MemCopy

    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret
SwapRows ENDP

; CF = 1 if row DL is better than row DH
; better means larger numeric or lexicographically smaller string
; CF = 1 if row DL is better than row DH
; better = larger numeric, or lexicographically smaller string
CmpRowsOnKey PROC
    push ax
    push bx
    push si
    push di

    ; SI -> key of row DL
    mov si, OFFSET TABLE_DATA
    mov al, dl
    mul byte ptr [ROW_SIZE]
    add si, ax
    mov ax, [COL_OFFSET]
    add si, ax

    ; DI -> key of row DH
    mov di, OFFSET TABLE_DATA
    mov al, dh
    mul byte ptr [ROW_SIZE]
    add di, ax
    mov ax, [COL_OFFSET]
    add di, ax

    ; dispatch by type (0=num, 1=str)
    mov al, [SORT_COL_TYPE]
    cmp al, 0
    jne C_STRING

    ; -------- numeric: j is better if value(j) > value(best)
    call Str8ToInt          ; AX = val at SI
    mov bx, ax
    mov si, di
    call Str8ToInt          ; AX = val at DI
    cmp bx, ax
    jle C_NOT_BETTER_NUM
    stc                      ; j better
    jmp C_DONE
C_NOT_BETTER_NUM:
    clc                      ; j not better
    jmp C_DONE

    ; -------- string: j is better if SI < DI (ASCII ascending)
C_STRING:
    call Str8Cmp             ; leaves CF set if left < right

C_DONE:
    pop di
    pop si
    pop bx
    pop ax
    ret
CmpRowsOnKey ENDP


SelectionSortRows PROC
    push ax
    push bx
    push dx

    mov bl, 0
SS_OUTER:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae SS_DONE

    mov dh, bl
    mov dl, bl
    inc dl
SS_INNER:
    mov al, [NUM_ROWS]
    cmp dl, al
    jae SS_AFTER

    call CmpRowsOnKey
    jnc SS_NEXTJ
    mov dh, dl
SS_NEXTJ:
    inc dl
    jmp SS_INNER

SS_AFTER:
    cmp dh, bl
    je  SS_NEXTI
    push bx
    mov bh, dh
    call SwapRows          ; BL=i  BH=best
    pop bx
SS_NEXTI:
    inc bl
    jmp SS_OUTER

SS_DONE:
    pop dx
    pop bx
    pop ax
    ret
SelectionSortRows ENDP

PrintSmallDec PROC
    push ax
    push bx
    push cx
    push dx
    mov bx, 10
    xor cx, cx
PSD_L1:
    xor dx, dx
    div bx
    push dx
    inc cx
    test ax, ax
    jnz PSD_L1
PSD_L2:
    pop dx
    add dl, '0'
    mov ah, 02h
    int 21h
    loop PSD_L2
    pop dx
    pop cx
    pop bx
    pop ax
    ret
PrintSmallDec ENDP

PrintTable PROC
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov byte ptr [CUR_COL], 0
PT_HEAD_LOOP:
    mov al, [NUM_COLS]
    mov dl, [CUR_COL]
    cmp dl, al
    jae PT_HEAD_DONE
    lea dx, SEP_BAR
    call Puts

    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [CUR_COL]
    mul dl
    add di, ax

    mov si, di
    mov di, OFFSET TEMP_PRINT
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$'
    lea dx, TEMP_PRINT
    call Puts

    inc byte ptr [CUR_COL]
    jmp PT_HEAD_LOOP
PT_HEAD_DONE:
    lea dx, SEP_BAR
    call Puts
    call NewLn

    mov bl, 0
PT_ROW_LOOP:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae PT_DONE

    mov byte ptr [CUR_COL], 0
PT_CELL_LOOP:
    mov al, [NUM_COLS]
    mov dl, [CUR_COL]
    cmp dl, al
    jae PT_ROW_NEXT

    lea dx, SEP_BAR
    call Puts

    mov di, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add di, ax
    mov al, [CUR_COL]
    mov ah, 0
    mov cl, 3
    shl ax, cl
    add di, ax

    push si
    mov si, di
    mov di, OFFSET TEMP_PRINT
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$'
    lea dx, TEMP_PRINT
    call Puts
    pop si

    inc byte ptr [CUR_COL]
    jmp PT_CELL_LOOP

PT_ROW_NEXT:
    lea dx, SEP_BAR
    call Puts
    call NewLn
    inc bl
    jmp PT_ROW_LOOP

PT_DONE:
    call NewLn
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
PrintTable ENDP

END MAIN
