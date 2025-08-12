; =========================================================================
;                8086 Interactive Table Sorter (Refactored)
;
; This program allows a user to define a table with custom columns,
; populate it with data, and then sort it based on a chosen column.
;
; Core Features:
; - Up to 10 columns and 50 rows.
; - Columns can be either numeric or string type.
; - Data cells are fixed at 8 bytes.
; - Sorting Rules:
;   - Numeric columns are sorted in DESCENDING order (largest to smallest).
;   - String columns are sorted in ASCENDING order (A-Z).
;
; Author: Refactored and Commented by AI for Clarity
; =========================================================================

.MODEL SMALL
.STACK 100h

.DATA
; --- Constants for Table Dimensions ---
MAX_COLS        EQU 10
MAX_ROWS        EQU 50
CELL_SIZE       EQU 8
COL_DEF_SIZE    EQU 9  ; 8 bytes for name, 1 byte for type

; --- Global Variables ---
NUM_COLS        DB 0   ; Actual number of columns the user chose.
NUM_ROWS        DB 0   ; Actual number of rows the user chose.
ROW_SIZE        DB 0   ; Calculated once: NUM_COLS * CELL_SIZE. For fast row offset math.
SORT_COL_IDX    DB 0   ; The 0-based index of the column to sort by.
SORT_COL_TYPE   DB 0   ; The type of the sort column (0=numeric, 1=string).
COL_OFFSET      DW 0   ; The byte offset of the sort column within a row.
CurrentColumnIndex DB 0 ; A helper variable for loops.

; --- Buffers and Memory Structures ---
COL_DEFS        DB MAX_COLS * COL_DEF_SIZE DUP(0)  ; Stores all column definitions.
TABLE_DATA      DB MAX_ROWS * MAX_COLS * CELL_SIZE DUP(0) ; The main table data.
TEMP_ROW        DB MAX_COLS * CELL_SIZE DUP(0)     ; A temporary buffer for swapping rows.
TEMP_PRINT      DB '        ','$'                     ; A temporary 8-char buffer for printing.

; --- Input Buffers for DOS INT 21h/0Ah ---
NumberInputBuffer DB 6,0,6 DUP(0)   ; Buffer for reading numbers.
CellInputBuffer   DB 9,0,9 DUP(0)   ; Buffer for reading cell/name data (8 chars + terminator).

; --- User-Facing Messages and Strings ---
MSG_WELCOME     DB 13,10,'--- 8086 Table Sorter ---',13,10,'$'
PROMPT_HowManyCols DB 'How many columns 1..10? $'
PROMPT_HowManyRows DB 'How many rows 1..50? $'
PROMPT_ColName  DB 13,10,'Enter name for column #$'
PROMPT_ColType  DB '  Type [N=number, S=string]: $'
PROMPT_RowNumber DB 13,10,'Row #$'
PROMPT_EnterValue1 DB '  Enter value for "$'
PROMPT_EnterValue2 DB '" : $'
PROMPT_SortColumn DB 13,10,'Select column to sort by 1..', '$'
MSG_Sorting     DB 13,10,'Sorting...',13,10,'$'
MSG_OriginalTable DB 13,10,'Table:',13,10,'$'
MSG_SortedTable DB 13,10,'Sorted table:',13,10,'$'
MSG_Error       DB 13,10,'Invalid input. Try again.',13,10,'$'
MSG_ErrorString DB 13,10,'Invalid string. Numeric-only value not allowed.',13,10,'$'
MSG_ErrorBadName DB 13,10,'Invalid column name. Must contain a non-space.',13,10,'$'
MSG_SeparatorBar DB '|$'
MSG_Space       DB ' $'
MSG_Newline     DB 13,10,'$'

.CODE
MAIN PROC
    ; --- Program Initialization ---
    mov ax, @DATA
    mov ds, ax
    mov es, ax 
    cld                         ; Set direction flag to forward for string operations.

    lea dx, MSG_WELCOME
    call PrintString

    ; =======================================================
    ;                 1. GET TABLE DEFINITIONS
    ; =======================================================

    ; --- Get Number of Columns ---
GetNumCols_Loop:
    lea dx, PROMPT_HowManyCols
    call PrintString
    call ReadNumber             ; Reads user input into AX.
    cmp ax, 1                   ; Must be at least 1.
    jb  GetNumCols_Error
    cmp ax, 10                  ; Must be at most 10.
    ja  GetNumCols_Error
    mov [NUM_COLS], al          ; Store the valid number.
    jmp GetNumCols_OK
GetNumCols_Error:
    lea dx, MSG_Error
    call PrintString
    jmp GetNumCols_Loop
GetNumCols_OK:

    ; Calculate and store the total size of one row in bytes.
    ; This is an optimization to avoid recalculating it in loops.
    mov al, [NUM_COLS]
    xor ah, ah                  ; Clear high byte of AX.
    mov cl, 3
    shl ax, cl                  ; AX = AX * 8 (same as AL * 8 since AH is 0).
    mov [ROW_SIZE], al

    ; --- Loop to Define Each Column ---
    mov bl, 0                   ; bl will be the column index (0, 1, 2...).
DefineColumn_Loop:
    mov al, [NUM_COLS]
    cmp bl, al
    jae DefineColumn_Done       ; If we've defined all columns, exit loop.

    ; Prompt for the column name, e.g., "Enter name for column #1"
    lea dx, PROMPT_ColName
    call PrintString
    mov al, bl
    inc al                      ; Convert 0-based index to 1-based for display.
    xor ah, ah
    call PrintUnsignedNumber

    lea dx, MSG_Space
    call PrintString

    ; Read the column name from the user.
ReadColName_Loop:
    call ReadNonEmptyCellString ; Reads into CellInputBuffer.
    
    ; Validate that the name is not just spaces.
    mov si, OFFSET CellInputBuffer+2
    mov cl, [CellInputBuffer+1]
    mov bh, 0                   ; Use bh as a flag (0 = only spaces, 1 = non-space found).
ValidateName_ScanLoop:
    jcxz ValidateName_Done      ; If length is 0, end scan.
    mov al, [si]
    inc si
    dec cl
    cmp al, ' '
    je  ValidateName_ScanLoop   ; If it's a space, keep scanning.
    mov bh, 1                   ; Found a non-space character! Set flag.
ValidateName_Done:
    cmp bh, 1
    je  StoreColName_OK         ; If flag is set, name is valid.
    lea dx, MSG_ErrorBadName    ; Otherwise, show error and re-prompt.
    call PrintString
    jmp ReadColName_Loop
StoreColName_OK:

    ; Calculate address in COL_DEFS for this column: base + (index * 9).
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, bl
    mul dl                      ; AX = 9 * bl.
    add di, ax

    ; Copy the name from the input buffer, padding with spaces to 8 chars.
    mov si, OFFSET CellInputBuffer+2
    mov cx, 8
    mov dh, [CellInputBuffer+1] ; dh = length of the typed name.
StoreName_CopyLoop:
    cmp dh, 0
    je  StoreName_PadSpace      ; If we've copied the whole name, pad with spaces.
    mov al, [si]
    inc si
    dec dh
    jmp StoreName_WriteChar
StoreName_PadSpace:
    mov al, ' '
StoreName_WriteChar:
    cmp al, '$'                 ; Sanitize input to prevent breaking print functions.
    jne StoreName_NoDollar
    mov al, ' '
StoreName_NoDollar:
    stosb                       ; Store byte from AL into [DI] and increment DI.
    loop StoreName_CopyLoop

    ; Get the column type (Numeric or String).
    lea dx, PROMPT_ColType
    call PrintString
GetType_Loop:
    call ReadAndUppercaseChar
    cmp al, 'N'
    je  SetType_Numeric
    cmp al, 'S'
    je  SetType_String
    lea dx, MSG_Error           ; If not 'N' or 'S', show error.
    call PrintString
    jmp GetType_Loop
SetType_Numeric:
    ; The pointer DI is already at the correct position (offset +8).
    mov byte ptr [di], 0        ; 0 = Numeric.
    jmp SetType_OK
SetType_String:
    mov byte ptr [di], 1        ; 1 = String.
SetType_OK:
    inc bl                      ; Move to the next column index.
    jmp DefineColumn_Loop
DefineColumn_Done:

    ; =======================================================
    ;                 2. GET TABLE DATA
    ; =======================================================

    ; --- Get Number of Rows ---
GetNumRows_Loop:
    lea dx, PROMPT_HowManyRows
    call PrintString
    call ReadNumber
    cmp ax, 1
    jb  GetNumRows_Error
    cmp ax, 50
    ja  GetNumRows_Error
    mov [NUM_ROWS], al
    jmp GetNumRows_OK
GetNumRows_Error:
    lea dx, MSG_Error
    call PrintString
    jmp GetNumRows_Loop
GetNumRows_OK:

    ; --- Outer Loop: Iterate Through Each Row to Populate ---
    mov bl, 0                   ; bl = current row index.
ReadRows_OuterLoop:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae ReadRows_Done

    ; Print "Row #X"
    lea dx, PROMPT_RowNumber
    call PrintString
    mov al, bl
    inc al
    xor ah, ah
    call PrintUnsignedNumber
    lea dx, MSG_Newline
    call PrintString

    ; --- Inner Loop: Iterate Through Each Column in the Current Row ---
    mov byte ptr [CurrentColumnIndex], 0
ReadRows_InnerLoop:
    mov al, [NUM_COLS]
    mov dl, [CurrentColumnIndex]
    cmp dl, al
    jae ReadRows_NextRow

    ; Prompt with the column name, e.g., "Enter value for "name" : "
    lea dx, PROMPT_EnterValue1
    call PrintString

    ; Calculate address of current column's definition.
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [CurrentColumnIndex]
    mul dl
    add di, ax

    ; Print the column name.
    push di
    mov si, di
    mov di, OFFSET TEMP_PRINT   ; Use a temporary buffer for printing.
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$' ; Null-terminate for printing.
    lea dx, TEMP_PRINT
    call PrintString
    pop di

    lea dx, PROMPT_EnterValue2
    call PrintString

    ; Read and validate the cell value based on column type.
ReadCellValue_Loop:
    call ReadNonEmptyCellString
    
    ; Get the column type (0=num, 1=str) from the definition.
    mov al, [di+8]
    cmp al, 0
    je  Validate_AsNumeric

    ; It's a string column. We'll just accept it.
    ; (An enhancement could be to reject numeric-only strings).
    jmp StoreCellData

Validate_AsNumeric:
    ; It's a numeric column, so we must validate the input.
    push si
    mov si, OFFSET CellInputBuffer+2
    mov cl, [CellInputBuffer+1]
    call ValidateIsNumeric      ; Checks if the string is a valid number.
    pop si
    jc  Validation_Failed       ; If Carry Flag is set, it's not a valid number.
    jmp StoreCellData           ; If valid, proceed to store.
Validation_Failed:
    lea dx, MSG_Error           
    call PrintString
    jmp ReadCellValue_Loop

StoreCellData:
    ; Calculate the memory address for the current cell:
    ; address = TABLE_DATA + (row_index * row_size) + (col_index * cell_size)
    mov si, OFFSET TABLE_DATA
    mov al, bl                  ; bl = row_index
    mul byte ptr [ROW_SIZE]
    add si, ax
    mov al, [CurrentColumnIndex]
    xor ah, ah
    mov cl, 3
    shl ax, cl                  ; ax = col_index * 8
    add si, ax

    ; Copy the validated input into the table cell, padding to 8 bytes.
    mov di, si
    mov cx, 8
    mov si, OFFSET CellInputBuffer+2
    mov dh, [CellInputBuffer+1]
CopyCell_Loop:
    cmp dh, 0
    je  CopyCell_PadSpace
    lodsb                       ; AL = [SI], SI++
    dec dh
    jmp CopyCell_WriteByte
CopyCell_PadSpace:
    mov al, ' '
CopyCell_WriteByte:
    cmp al, '$'                 ; Sanitize input.
    jne CopyCell_NoDollar
    mov al, ' '
CopyCell_NoDollar:
    stosb                       ; [DI] = AL, DI++
    loop CopyCell_Loop

    inc byte ptr [CurrentColumnIndex]
    jmp ReadRows_InnerLoop

ReadRows_NextRow:
    inc bl
    jmp ReadRows_OuterLoop
ReadRows_Done:

    ; =======================================================
    ;              3. DISPLAY AND SORT TABLE
    ; =======================================================

    ; --- Display the Original, Unsorted Table ---
    lea dx, MSG_OriginalTable
    call PrintString
    call PrintTable

    ; --- Ask User for Sort Column ---
AskSortColumn_Loop:
    lea dx, PROMPT_SortColumn
    call PrintString
    mov al, [NUM_COLS]
    xor ah, ah
    call PrintUnsignedNumber
    lea dx, MSG_Space
    call PrintString
    call ReadNumber
    cmp ax, 1
    jb  AskSortColumn_Error
    mov dl, [NUM_COLS]
    cmp al, dl
    ja  AskSortColumn_Error
    dec al                      ; Convert 1-based input to 0-based index.
    mov [SORT_COL_IDX], al
    jmp AskSortColumn_OK
AskSortColumn_Error:
    lea dx, MSG_Error
    call PrintString
    jmp AskSortColumn_Loop
AskSortColumn_OK:

    ; Get the type and offset of the chosen sort column.
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [SORT_COL_IDX]
    mul dl
    add di, ax
    mov al, [di+8]
    mov [SORT_COL_TYPE], al

    mov al, [SORT_COL_IDX]
    xor ah, ah
    mov cl, 3
    shl ax, cl
    mov [COL_OFFSET], ax

    ; --- Sort the Table ---
    lea dx, MSG_Sorting
    call PrintString
    call SelectionSortRows

    ; --- Display the Final, Sorted Table ---
    lea dx, MSG_SortedTable
    call PrintString
    call PrintTable

    ; --- Exit Program ---
    mov ah, 4Ch
    int 21h
MAIN ENDP

; =========================================================================
;                            HELPER PROCEDURES
; =========================================================================

; --- Prints a null-terminated string at DS:DX ---
PrintString PROC
    mov ah, 09h
    int 21h
    ret
PrintString ENDP

; --- Prints a newline character ---
PrintNewline PROC
    lea dx, MSG_Newline
    mov ah, 09h
    int 21h
    ret
PrintNewline ENDP

; --- Reads a single character and converts it to uppercase ---
ReadAndUppercaseChar PROC
    mov ah, 01h
    int 21h
    cmp al, 'a'
    jb  NotLowercase
    cmp al, 'z'
    ja  NotLowercase
    sub al, 32                  ; Convert to uppercase.
NotLowercase:
    ret
ReadAndUppercaseChar ENDP

; --- Reads a string of digits and converts to a number in AX ---
ReadNumber PROC 
    push bx
ReadNum_Again:
    mov byte ptr [NumberInputBuffer+1], 0
    lea dx, NumberInputBuffer
    mov ah, 0Ah
    int 21h

    xor cx, cx
    mov cl, [NumberInputBuffer+1]
    jcxz ReadNum_Bad

    mov si, OFFSET NumberInputBuffer+2
    xor ax, ax                  ; Clear accumulator.

ReadNum_Loop:
    mov dl, [si]
    inc si
    cmp dl, '0'
    jb ReadNum_Bad
    cmp dl, '9'
    ja ReadNum_Bad
    sub dl, '0'                 ; DL = digit 0-9.

    mov bl, dl
    xor bh, bh                  ; BX = digit.

    ; Perform AX = (AX * 10) + BX using shifts (fast multiplication).
    mov dx, ax
    shl ax, 1                   ; ax * 2
    shl dx, 3                   ; dx * 8
    add ax, dx                  ; ax = (ax*2) + (ax*8) = ax*10.
    add ax, bx                  ; Add the new digit.

    loop ReadNum_Loop
    pop bx
    ret
ReadNum_Bad:
    lea dx, MSG_Error
    call PrintString
    jmp ReadNum_Again
ReadNumber ENDP

; --- Reads a non-empty string into CellInputBuffer ---
ReadNonEmptyCellString PROC
ReadCell_Again:
    mov byte ptr [CellInputBuffer+1], 0
    lea dx, CellInputBuffer
    mov ah, 0Ah
    int 21h
    mov cl, [CellInputBuffer+1] ; Get length.
    jcxz ReadCell_Bad           ; If length is 0, it's an error.
    ret
ReadCell_Bad:
    lea dx, MSG_Error
    call PrintString
    jmp ReadCell_Again
ReadNonEmptyCellString ENDP

; --- Validates if a string at DS:SI with length CL is a valid number ---
; A valid number can have an optional leading sign (+/-).
; Returns with Carry Flag (CF) set on error, clear on success.
ValidateIsNumeric PROC
    push ax
    push cx
    push si
    stc                         ; Assume error (set CF) until proven otherwise.
    cmp cl, 0
    je Validate_Done            ; Empty string is an error.
    
    ; Check for optional sign.
    mov al, [si]
    cmp al, '+'
    je  Validate_IsSign
    cmp al, '-'
    je  Validate_IsSign
    jmp Validate_DigitsOnly
Validate_IsSign:
    inc si
    dec cl
    cmp cl, 0
    je Validate_Done            ; String with only a sign is an error.
Validate_DigitsOnly:
Validate_DigitLoop:
    mov al, [si]
    inc si
    cmp al, '0'
    jb Validate_Bad
    cmp al, '9'
    ja Validate_Bad
    dec cl
    jnz Validate_DigitLoop
    clc                         ; Success! Clear the Carry Flag.
    jmp Validate_Exit
Validate_Bad:
    stc                         ; Error! Ensure Carry Flag is set.
Validate_Exit:
Validate_Done:
    pop si
    pop cx
    pop ax
    ret
ValidateIsNumeric ENDP

; --- Parses a fixed 8-character string at DS:SI into a signed integer in AX ---
Parse8CharStringAsInt PROC
    push bx
    push cx
    push si
    push di
    push dx

    xor ax, ax
    xor di, di                  ; Use DI as a sign flag (0 for positive, 1 for negative).
    mov cx, 8

; Skip any leading spaces.
Parse_SkipSpaces:
    cmp cx, 0
    je  Parse_ApplySign
    mov dl, [si]
    cmp dl, ' '
    jne Parse_CheckSign
    inc si
    dec cx
    jmp Parse_SkipSpaces

Parse_CheckSign:
    cmp dl, '-'
    jne Parse_IsPlus
    mov di, 1                   ; Set sign flag to negative.
    inc si
    dec cx
    jmp Parse_Body
Parse_IsPlus:
    cmp dl, '+'
    jne Parse_Body
    inc si
    dec cx

Parse_Body:
    cmp cx, 0
    je  Parse_ApplySign
Parse_DigitLoop:
    cmp cx, 0
    je  Parse_ApplySign
    mov dl, [si]
    cmp dl, '0'                 ; If not a digit, we're done parsing.
    jb  Parse_ApplySign
    cmp dl, '9'
    ja  Parse_ApplySign
    sub dl, '0'

    mov bl, dl
    xor bh, bh

    ; Pre-check for overflow before doing AX = AX*10 + BX.
    cmp di, 0
    jne Parse_NegativeLimitCheck

    ; Positive limit is 32767.
    cmp ax, 3276
    ja  Parse_ClampToPositive
    jne Parse_OK_ToAdd
    cmp bl, 7
    ja  Parse_ClampToPositive
    jmp Parse_OK_ToAdd

Parse_NegativeLimitCheck:
    ; Negative limit is -32768.
    cmp ax, 3276
    ja  Parse_ClampToNegative
    jne Parse_OK_ToAdd
    cmp bl, 8
    ja  Parse_ClampToNegative

Parse_OK_ToAdd:
    ; Perform AX = (AX * 10) + BX using shifts.
    mov dx, ax
    shl ax, 1
    shl dx, 3
    add ax, dx
    add ax, bx
    jmp Parse_AddDone

Parse_ClampToPositive:
    mov ax, 32767
    jmp Parse_ConsumeTail
Parse_ClampToNegative:
    mov ax, 8000h               ; Magnitude of -32768.
Parse_ConsumeTail:
    ; Consume remaining digits in the string so the loop terminates correctly.
Parse_ConsumeLoop:
    cmp cx, 0
    je  Parse_AddDone
    mov dl, [si]
    cmp dl, '0'
    jb  Parse_AddDone
    cmp dl, '9'
    ja  Parse_AddDone
    inc si
    dec cx
    jmp Parse_ConsumeLoop

Parse_AddDone:
    inc si
    dec cx
    jmp Parse_DigitLoop

Parse_ApplySign:
    cmp di, 0
    je  Parse_Done
    neg ax                      ; Apply negative sign if needed.
Parse_Done:
    pop dx
    pop di
    pop si
    pop cx
    pop bx
    ret
Parse8CharStringAsInt ENDP

; --- Compares two 8-byte string fields at DS:SI and DS:DI ---
; Sets flags like the CMP instruction: CF set if left < right, ZF set if equal.
Compare8CharStrings PROC
    push ax
    push cx
    push si
    push di
    mov cx, 8
Compare_Loop:
    mov al, [si]
    mov ah, [di]
    cmp al, ah
    jne Compare_Decide
    inc si
    inc di
    loop Compare_Loop
    ; If loop finishes, strings are equal. Set ZF=1, CF=0.
    xor ax, ax
    cmp ax, ax
    pop di
    pop si
    pop cx
    pop ax
    ret
Compare_Decide:
    ; The flags are already set correctly by the `cmp al, ah` instruction.
    pop di
    pop si
    pop cx
    pop ax
    ret
Compare8CharStrings ENDP

; --- A generic memory copy utility ---
CopyMemory PROC
    push cx
    push si
    push di
    cld
    rep movsb
    pop di
    pop si
    pop cx
    ret
CopyMemory ENDP

; --- Swaps two full rows in the table, using a temporary buffer ---
; Row indices are passed in BL and BH.
SwapRows PROC
    push ax
    push bx
    push cx
    push si
    push di

    ; 1. Copy row BL into TEMP_ROW.
    mov si, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add si, ax                  ; SI -> start of row BL.
    mov di, OFFSET TEMP_ROW
    mov cl, [ROW_SIZE]
    xor ch, ch
    call CopyMemory

    ; 2. Copy row BH into row BL's position.
    mov si, OFFSET TABLE_DATA
    mov al, bh
    mul byte ptr [ROW_SIZE]
    add si, ax                  ; SI -> start of row BH.
    mov di, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add di, ax                  ; DI -> start of row BL.
    mov cl, [ROW_SIZE]
    xor ch, ch
    call CopyMemory

    ; 3. Copy TEMP_ROW into row BH's position.
    mov si, OFFSET TEMP_ROW
    mov di, OFFSET TABLE_DATA
    mov al, bh
    mul byte ptr [ROW_SIZE]
    add di, ax                  ; DI -> start of row BH.
    mov cl, [ROW_SIZE]
    xor ch, ch
    call CopyMemory

    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret
SwapRows ENDP

; --- Compares two rows based on the selected sort key ---
; Row indices passed in DL and DH.
; Returns CF=1 if row DL is "better" than row DH.
; "Better" means: larger value for numeric, or smaller string for string.
CompareRowsBySortKey PROC
    push ax
    push bx
    push si
    push di

    ; SI -> points to the key field of row DL.
    mov si, OFFSET TABLE_DATA
    mov al, dl
    mul byte ptr [ROW_SIZE]
    add si, ax
    mov ax, [COL_OFFSET]
    add si, ax

    ; DI -> points to the key field of row DH.
    mov di, OFFSET TABLE_DATA
    mov al, dh
    mul byte ptr [ROW_SIZE]
    add di, ax
    mov ax, [COL_OFFSET]
    add di, ax

    ; Dispatch based on the sort column's type.
    mov al, [SORT_COL_TYPE]
    cmp al, 0
    jne Compare_AsString

    ; --- Numeric comparison (descending) ---
    ; DL is better if its value is greater than DH's value.
    call Parse8CharStringAsInt      ; AX = value at SI (row DL).
    mov bx, ax
    mov si, di
    call Parse8CharStringAsInt      ; AX = value at DI (row DH).
    cmp bx, ax
    jg  Compare_IsBetter            ; If value(DL) > value(DH), DL is better.
    jmp Compare_NotBetter

Compare_AsString:
    ; --- String comparison (ascending) ---
    ; DL is better if its string is lexicographically smaller than DH's.
    call Compare8CharStrings       ; Sets CF if SI < DI.
    jc  Compare_IsBetter
    jmp Compare_NotBetter

Compare_IsBetter:
    stc                             ; Set Carry Flag to indicate "better".
    jmp Compare_Done
Compare_NotBetter:
    clc                             ; Clear Carry Flag.
Compare_Done:
    pop di
    pop si
    pop bx
    pop ax
    ret
CompareRowsBySortKey ENDP

; --- Sorts the rows in TABLE_DATA using the Selection Sort algorithm ---
SelectionSortRows PROC
    push ax
    push bx
    push dx

    ; Outer loop: iterates from i = 0 to NUM_ROWS - 1.
    mov bl, 0                   ; bl = i.
Sort_OuterLoop:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae Sort_Done

    ; In each pass, find the "best" element in the unsorted part.
    mov dh, bl                  ; dh = index_of_best, initially i.
    mov dl, bl
    inc dl                      ; dl = j, starts at i + 1.
Sort_InnerLoop:
    mov al, [NUM_ROWS]
    cmp dl, al
    jae Sort_AfterInnerLoop

    call CompareRowsBySortKey   ; Compares row j (DL) with current best (DH).
    jnc Sort_NextJ              ; If j is not better, continue.
    mov dh, dl                  ; Otherwise, j is the new best.
Sort_NextJ:
    inc dl
    jmp Sort_InnerLoop

Sort_AfterInnerLoop:
    ; After the inner loop, dh holds the index of the best element.
    cmp dh, bl
    je  Sort_NextI              ; If the best element is already in place, no swap needed.
    
    ; Swap element i (BL) with the best element found (DH).
    push bx
    mov bh, dh
    call SwapRows
    pop bx
Sort_NextI:
    inc bl
    jmp Sort_OuterLoop

Sort_Done:
    pop dx
    pop bx
    pop ax
    ret
SelectionSortRows ENDP

; --- Prints a small, unsigned decimal number from AX ---
PrintUnsignedNumber PROC
    push ax
    push bx
    push cx
    push dx
    mov bx, 10
    xor cx, cx
PrintNum_L1:
    xor dx, dx
    div bx
    push dx
    inc cx
    test ax, ax
    jnz PrintNum_L1
PrintNum_L2:
    pop dx
    add dl, '0'
    mov ah, 02h
    int 21h
    loop PrintNum_L2
    pop dx
    pop cx
    pop bx
    pop ax
    ret
PrintUnsignedNumber ENDP

; --- Prints the entire table, including headers ---
PrintTable PROC
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; --- Print the Table Header ---
    mov byte ptr [CurrentColumnIndex], 0
PrintHeader_Loop:
    mov al, [NUM_COLS]
    mov dl, [CurrentColumnIndex]
    cmp dl, al
    jae PrintHeader_Done
    lea dx, MSG_SeparatorBar
    call PrintString

    ; Get the column name from COL_DEFS.
    mov di, OFFSET COL_DEFS
    mov al, 9
    mov dl, [CurrentColumnIndex]
    mul dl
    add di, ax
    
    ; Copy it to the temporary print buffer and print it.
    mov si, di
    mov di, OFFSET TEMP_PRINT
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$'
    lea dx, TEMP_PRINT
    call PrintString

    inc byte ptr [CurrentColumnIndex]
    jmp PrintHeader_Loop
PrintHeader_Done:
    lea dx, MSG_SeparatorBar
    call PrintString
    call PrintNewline

    ; --- Print the Table Body (All Rows) ---
    mov bl, 0                   ; bl = current row index.
PrintRow_Loop:
    mov al, [NUM_ROWS]
    cmp bl, al
    jae PrintTable_Done

    mov byte ptr [CurrentColumnIndex], 0
PrintCell_Loop:
    mov al, [NUM_COLS]
    mov dl, [CurrentColumnIndex]
    cmp dl, al
    jae PrintRow_Next

    lea dx, MSG_SeparatorBar
    call PrintString

    ; Calculate the address of the current cell.
    mov di, OFFSET TABLE_DATA
    mov al, bl
    mul byte ptr [ROW_SIZE]
    add di, ax
    mov al, [CurrentColumnIndex]
    xor ah, ah
    mov cl, 3
    shl ax, cl
    add di, ax

    ; Copy the cell data to the temp buffer and print.
    push si
    mov si, di
    mov di, OFFSET TEMP_PRINT
    mov cx, 8
    rep movsb
    mov byte ptr [TEMP_PRINT+8], '$'
    lea dx, TEMP_PRINT
    call PrintString
    pop si

    inc byte ptr [CurrentColumnIndex]
    jmp PrintCell_Loop

PrintRow_Next:
    lea dx, MSG_SeparatorBar
    call PrintString
    call PrintNewline
    inc bl
    jmp PrintRow_Loop

PrintTable_Done:
    call PrintNewline
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
PrintTable ENDP

END MAIN