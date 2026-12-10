10 rem c128 keyboard test - chameleon c128 core
20 bank 15:dim n$(88):for i=0 to 88:read n$(i):next
30 sp$="                            "
40 lk=-1:ls=-1:ld=-1:lm=-1
100 scnclr
110 char 1,0,0,"c128 keyboard test  (chameleon c128)"
120 char 1,0,2,"key      :"
130 char 1,0,3,"from     :"
140 char 1,0,4,"code     :"
150 char 1,0,5,"modifiers:"
160 char 1,0,7,"caps lock  :       ctrl+c=+c"
170 char 1,0,8,"40/80 key  :       ctrl+c=+8"
180 char 1,0,9,"keypad lock:       ctrl+c=+k"
190 char 1,0,11,"c64 keyboard, hold ctrl+c= and press:"
200 char 1,0,12," e esc  t tab  h help  a alt"
210 char 1,0,13," l line feed  n no scroll"
220 char 1,0,14,"keypad lock on: 0-9 + - . return are"
230 char 1,0,15," the keypad, crsr keys the c128 cursor"
240 char 1,0,16," keys (shift+crsr = up/left)"
250 char 1,0,18,"ps/2: keypad, arrows, tab, esc (key"
260 char 1,0,19," left of 1), f12 help, insert alt,"
270 char 1,0,20," end line feed, scroll lock no scroll"
280 char 1,0,22,"no scroll pauses output: press again"
290 char 1,0,23,"run/stop exits.  40/80 is read at reset"
300 k=peek(212):s=peek(211):d=peek(53295):m=peek(54533)
310 if k=lk and s=ls and d=ld and m=lm then 300
320 lk=k:ls=s:ld=d:lm=m
330 b$="":if k<64 then b$="c64 keyboard"
340 if k>63 and k<88 then b$="c128 extra key"
350 char 1,11,2,left$(n$(k)+sp$,28)
360 char 1,11,3,left$(b$+sp$,28)
370 char 1,11,4,left$(str$(k)+sp$,5)
380 t$="":if s and 1 then t$=t$+"shift "
390 if s and 2 then t$=t$+"c= "
400 if s and 4 then t$=t$+"ctrl "
410 if s and 8 then t$=t$+"alt "
420 if t$="" then t$="none"
430 char 1,11,5,left$(t$+sp$,28)
440 if s and 16 then t$="on ":else t$="off"
450 char 1,13,7,t$
460 if m and 128 then t$="40 ":else t$="80 "
470 char 1,13,8,t$
480 if d and 128 then t$="off":else t$="on "
490 char 1,13,9,t$
500 goto 300
1000 data "inst/del","return","crsr right/left (c64)","f7/f8","f1/f2","f3/f4","f5/f6","crsr down/up (c64)"
1010 data "3 (top row)","w","a","4 (top row)","z","s","e","left shift"
1020 data "5 (top row)","r","d","6 (top row)","c","f","t","x"
1030 data "7 (top row)","y","g","8 (top row)","b","h","u","v"
1040 data "9 (top row)","i","j","0 (top row)","m","k","o","n"
1050 data "+ (main keys)","p","l","- (main keys)",". (main keys)",":","@",","
1060 data "pound","*",";","clr/home","right shift","=","up arrow","/"
1070 data "1 (top row)","left arrow","ctrl","2 (top row)","space","c=","q","run/stop"
1080 data "help","8 (keypad)","5 (keypad)","tab","2 (keypad)","4 (keypad)","7 (keypad)","1 (keypad)"
1090 data "esc","+ (keypad)","- (keypad)","line feed","enter (keypad)","6 (keypad)","9 (keypad)","3 (keypad)"
1100 data "alt","0 (keypad)",". (keypad)","cursor up (c128)","cursor down (c128)","cursor left (c128)","cursor right (c128)","no scroll"
1110 data "(none)"
