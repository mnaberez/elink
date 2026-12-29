;E-Link
;Reverse-engineered source code
;Assembles with AS6500 (part of Alan R. Baldwin's ASXXXX cross-assemblers package)
;
;The E-Link lets a computer with a Commodore serial bus (IEC), such as a
;VIC-20 or C64, use IEEE-488 peripherals.  It sits on the IEC bus like any
;other serial peripheral, so no software is needed in the computer.  It
;does the same job as the Interpod with much less hardware: a CPU, a VIA,
;an EPROM, two bus transceivers, and no RAM at all.
;
;On the IEC bus the E-Link is a device.  On the IEEE-488 bus it is the
;controller.  It has no device number of its own and never looks at the
;device number in a command.
;
;Summary of operation:
;
; - The only interrupt is the falling edge of IEC ATN.  The interrupt
;   handler never returns: it is where the program starts over each time
;   the computer asserts ATN.  Everything else the E-Link does follows
;   from the command bytes it then receives.  When it has nothing to do it
;   sits in an idle loop with all bus lines released.
;
; - Every command byte the computer sends under ATN (LISTEN, TALK, SECOND,
;   OPEN, CLOSE, UNLISTEN, UNTALK) is acknowledged on IEC and repeated on
;   IEEE-488 with IEEE-488 ATN asserted, whatever the device number.  If
;   no IEEE-488 device takes the byte, the E-Link goes idle.
;
; - After a LISTEN, when the computer releases ATN, the E-Link looks at
;   IEEE-488 NRFD and NDAC to see if an IEEE-488 device has become a
;   listener.  If one has, data bytes are copied from IEC to IEEE-488 one
;   at a time.  If none has, the E-Link lets go of the IEC lines so that a
;   serial device with that address can take the data.
;
; - After a TALK, the E-Link becomes the IEC talker and copies bytes from
;   IEEE-488 to IEC one at a time.  If no IEEE-488 device offers a byte
;   within 1 ms, the E-Link lets go of the IEC lines so that a serial
;   device with that address can be the talker instead.  That and the
;   LISTEN test above are how serial and IEEE-488 devices can share the
;   bus.
;
; - EOI is carried across in both directions.
;
; - A byte offered by the IEEE-488 talker is read from the bus, but NRFD
;   is not pulled low until the computer has said on IEC that it is ready
;   for a byte.  A CBM drive does not go on to its next byte until it sees
;   NRFD go low, and if the listener goes away before that, the drive
;   keeps the byte for the next TALK (TLK20 and TLK30 in the 4040 DOS).
;   So when the computer sends UNTALK instead of taking the byte, nothing
;   is lost and nothing has to be saved.  This is why the E-Link does not
;   need the read-ahead buffers that the Interpod has.  See
;   lab_fafb_talk_loop.
;
; - IEEE-488 errors are passed to the computer by withholding the IEC
;   handshake: the E-Link goes idle and the computer's KERNAL times out
;   and sets its own error bits in ST.
;
;Hardware:
;
;  65C02 CPU, about 1 MHz (the timing only makes sense at 1 MHz).  No
;    65C02-only instructions are used, so an NMOS 6502 would also work.
;  6522 VIA: all of the I/O, the timer, and the stack (see below)
;  2732 EPROM (4K).  Only the upper half is used.
;  Two 20-pin IEEE-488 bus transceivers
;
;  The VIA is a 6522 and could not be a 6532 RIOT.  The program uses the
;  6522's register layout (ORB, DDRB, DDRA, T2, ACR, PCR, IFR, IER, and
;  ORA at offsets 0x00, 0x02, 0x03, 0x08, 0x09, and 0x0b-0x0f), its CA2
;  and CB2 outputs, and its T1 latches.  It has no use for the RAM that a
;  6532 would add.
;
;  The VIA is at 0x0100-0x010f, which is in the 6502's stack page.  The
;  EPROM is at the top of memory.  Nothing else is ever addressed.  How
;  much of the address is decoded is not known.
;
;  All bus lines are active low.  For CLK and the IEEE-488 lines, a 0 in
;  the port bit pulls the line low (true) and a 1 releases it.  IEC DATA
;  out is the other way around.  The IEEE-488 data lines carry inverted
;  data, so data is complemented in software.
;
;  The pin assignments below were worked out from this code alone.  No
;  schematic was available.  The transceiver part numbers are not known.
;  The way CA2 is used fits the TE (talk enable) input of a 75160 (data)
;  and 75161 (handshake and ATN) pair: it is high when the VIA drives the
;  data lines, DAV, and EOI, and low when it drives NRFD and NDAC.
;  Nothing in the program drives IEEE-488 IFC or REN or looks at SRQ.
;
;Connections:
;
;  Every VIA pin that the program uses, and where it has to go if the
;  transceivers are a 75160 and a 75161.  The VIA pin for each signal
;  comes from the code.  The transceiver pins are the ones those parts
;  have for that signal.  Bit n of port A has to be data line DIO n+1,
;  but which of the eight 75160 channels carries which line is a guess.
;  IEEE-488 pin numbers are for the standard 24-pin connector.
;
;  VIA           Signal  Transceiver, VIA side and bus side    IEEE-488
;  ------------  ------  ------------------------------------  --------
;  pin  2  PA0   DIO1    75160 pin 19 (D1) and pin 2 (B1)      pin 1
;  pin  3  PA1   DIO2    75160 pin 18 (D2) and pin 3 (B2)      pin 2
;  pin  4  PA2   DIO3    75160 pin 17 (D3) and pin 4 (B3)      pin 3
;  pin  5  PA3   DIO4    75160 pin 16 (D4) and pin 5 (B4)      pin 4
;  pin  6  PA4   DIO5    75160 pin 15 (D5) and pin 6 (B5)      pin 13
;  pin  7  PA5   DIO6    75160 pin 14 (D6) and pin 7 (B6)      pin 14
;  pin  8  PA6   DIO7    75160 pin 13 (D7) and pin 8 (B7)      pin 15
;  pin  9  PA7   DIO8    75160 pin 12 (D8) and pin 9 (B8)      pin 16
;  pin 12  PB2   NDAC    75161 pin 17 and pin 4                pin 8
;  pin 13  PB3   NRFD    75161 pin 16 and pin 5                pin 7
;  pin 14  PB4   DAV     75161 pin 15 and pin 6                pin 6
;  pin 15  PB5   EOI     75161 pin 14 and pin 7                pin 5
;  pin 19  CB2   ATN     75161 pin 13 and pin 8                pin 11
;  pin 39  CA2   TE      75160 pin 1 and 75161 pin 1
;
;  VIA           Signal                                        Serial bus
;  ------------  --------------------------------------------  ----------
;  pin 10  PB0   IEC DATA in                                   pin 5
;  pin 11  PB1   IEC DATA out, through an inverting driver     pin 5
;  pin 16  PB6   IEC ATN in                                    pin 3
;  pin 40  CA1   IEC ATN in                                    pin 3
;  pin 17  PB7   IEC CLK in and out                            pin 4
;
;  CB1 (pin 18) is not used.
;
;  Transceiver pins that do not go to the VIA:
;
;  75161 pin 11 (DC)     Has to be low, or the 75161 would not drive
;                        ATN onto the bus.
;  75160 pin 11 (PE)     Not known.  High gives the data lines active
;                        pull-up drivers, low gives open-collector.
;  75161 pins 19, 18     REN and IFC, VIA side.  With DC low the 75161
;                        drives the REN and IFC bus lines (pins 2 and 3)
;                        from these, so they have to be tied to
;                        something.  Not known.
;  75161 pin 12          SRQ, VIA side.  An output with DC low.  The
;                        program has nowhere to read it.
;
;No RAM:
;
;  There is no zero page and no real stack.  Everything the program has
;  to remember is in the A, X, and Y registers, in the overflow flag (V),
;  and in where the program is.  V is set with BIT on a byte in the EPROM
;  that has bit 6 set (mem_f99c_bit6) and cleared with CLV.  It is the
;  only flag that is used as a variable.
;
;  The stack pointer is set to 0x07, so a JSR pushes its return address
;  to 0x0107 and 0x0106.  Those are the VIA's T1 latches, which read back
;  what was written and are not used for anything else.  That is the
;  whole stack: two bytes, enough for one JSR.  Subroutines can not call
;  each other and nothing is ever pushed with PHA or PHP.
;
;  An interrupt pushes three bytes.  With the stack pointer at 0x07, PCH
;  and PCL go to the T1 latches and P goes to 0x0105 (T1 counter high),
;  which puts P in the high latch too and starts T1.  The return address
;  is lost but the interrupt handler never returns.  T1 running does
;  nothing: its interrupt is not enabled and its PB7 output is off.
;
;  With the stack pointer at 0x05 (inside a subroutine), an interrupt
;  would push to 0x0105-0x0103 instead, and P would be written to DDRA
;  (0x0103).  That never happens.  Interrupts are turned off (SEI) before
;  every JSR.  The one subroutine that turns them back on
;  (sub_fcb7_iec_acptr) first sets the stack pointer back to 0x07.  It
;  sets it to 0x05 again just before its RTS.
;
;Port B:
;
;  Port B is changed one bit at a time with read-modify-write sequences
;  (LDA, then AND or ORA, then STA).  Reading port B gives the pin for a
;  bit that is an input but the output register for a bit that is an
;  output, and writing it sets the output register for all eight bits.
;  So each of these sequences also copies the level of every input line
;  into the output register.  That copy is what comes out when the line
;  is next made an output, unless the bit is written again first.  NRFD,
;  NDAC, DAV, and EOI all change direction, so this matters.  See
;  lab_fa55_talk_mode and lab_faa5_turnaround.
;
;Things in this version that look odd or unfinished are marked NOTE where
;they occur.  None have been confirmed on hardware.
;
; - Four instructions at the end of iec_clk_in and iec_clk_out do nothing
;   (see iec_clk_in).
; - After a TALK, NRFD is held low until the first byte is wanted, as it
;   has to be, but only as a side effect of how port B is written
;   (lab_faa5_turnaround).
; - A byte is sent to IEC the way a last byte is if DATA is already high
;   when the E-Link is ready to send it (lab_fb72_data_hi).
; - A 0 bit sent to IEC has no setup time (lab_fbe9_send_0).
; - When the E-Link stands aside for a serial listener, it can be late
;   letting go of DATA, which the serial device may take to mean EOI
;   (lab_feb1_stand_aside).
; - lab_fdd0_untalk does nothing that lab_f904_idle does not do again.
; - The stack pointer value loaded at lab_feb1_stand_aside is not used.

;6522 VIA
    via = 0x0100
    via_portb = via+0x00    ;Input/Output Register B
    via_ddrb = via+0x02     ;Data Direction Register B
    via_ddra = via+0x03     ;Data Direction Register A
    via_t1ch = via+0x05     ;T1 counter, high-order.  Not used, but see "No RAM" above.
    via_t1ll = via+0x06     ;T1 latch, low-order.   Used as the stack.
    via_t1lh = via+0x07     ;T1 latch, high-order.  Used as the stack.
    via_t2cl = via+0x08     ;T2 latch, low-order (on write)
    via_t2ch = via+0x09     ;T2 counter, high-order.  Writing starts T2.
    via_acr = via+0x0b      ;Auxiliary Control Register
    via_pcr = via+0x0c      ;Peripheral Control Register
    via_ifr = via+0x0d      ;Interrupt Flag Register
    via_ier = via+0x0e      ;Interrupt Enable Register
    via_porta_nh = via+0x0f ;Input/Output Register A (No Handshaking)

;VIA Port A: IEEE-488 data lines (DIO1-8), inverted
;DDRA is 0x00 to listen and 0xff to talk.

;VIA Port B: IEC lines and IEEE-488 handshake lines
    via_pb7_iec_clk = 0x80          ;IEC CLK.  Normally an input.  To drive CLK, DDRB
                                    ;  bit 7 is set: 0=hold CLK low, 1=CLK high.
    via_pb6_iec_atn_in = 0x40       ;IEC ATN in (also on CA1, which interrupts)
    via_pb5_ieee_eoi = 0x20         ;IEEE-488 EOI   \ In for listen mode,
    via_pb4_ieee_dav = 0x10         ;IEEE-488 DAV   / out for talk mode
    via_pb3_ieee_nrfd = 0x08        ;IEEE-488 NRFD  \ Out for listen mode,
    via_pb2_ieee_ndac = 0x04        ;IEEE-488 NDAC  / in for talk mode
    via_pb1_iec_data_out = 0x02     ;IEC DATA out, inverted: 1=hold DATA low, 0=release it
    via_pb0_iec_data_in = 0x01      ;IEC DATA in

;VIA CA1: IEC ATN in.  Interrupts on the falling edge.
;VIA CB1: Not used.

;VIA CA2 and CB2: IEEE-488 outputs
;Both are set to manual output mode in the PCR, so they are changed by
;writing the PCR.
    pcr_ca1_pos_edge = 0b00000001   ;PCR bit 0: 0=CA1 interrupts on a negative edge
    pcr_ca2_te_hi = 0b00001110      ;PCR bits 3-1 = 111: CA2 high (transceivers talk)
    pcr_ca2_te_bit = 0b00000010     ;  Clearing bit 1 makes them 110: CA2 low (listen)
    pcr_cb2_atn_hi = 0b11100000     ;PCR bits 7-5 = 111: CB2 high (IEEE-488 ATN released)
    pcr_cb2_atn_bit = 0b00100000    ;  Clearing bit 5 makes them 110: CB2 low (ATN asserted)
    pcr_cb2_mask = 0b11100000       ;PCR bits 7-5.  Only used by code that does nothing.
    pcr_cb2_lo = 0b11000000         ;PCR bits 7-5 = 110.  Only used by code that does nothing.

;VIA Interrupt Flag Register
    via_ifr_t2 = 0x20       ;T2 timed out
    via_ifr_ca1 = 0x02      ;CA1 active edge (IEC ATN asserted)

;Stack pointer values (see "No RAM" above)
    sp_main = 0x07          ;Nothing on the stack
    sp_in_sub = 0x05        ;A return address is at 0x0106-0x0107

;Flags in the X register
;Returned by sub_fcb7_iec_acptr.  sub_fd63_ieee_out looks at xf_eoi only.
    xf_eoi = 0x80           ;The byte is the last one (EOI)
    xf_atn = 0x40           ;The byte was sent with IEC ATN asserted: it is a command
    xf_8_bits = 0x08        ;Bits 3-0 count the bits received.  Bit 3 set = all 8.

;Times for VIA T2, in microseconds at 1 MHz
    t2_ieee_timeout = 65000 ;IEEE-488: Longest wait for a handshake
    t2_ieee_first = 1000    ;IEEE-488: Longest wait for the first byte after a TALK
    t2_ieee_settle = 180    ;IEEE-488: Time for a new listener to pull NRFD or NDAC low
    t2_iec_ready = 24       ;IEC talker: Delay before saying ready to send
    t2_iec_ack = 1024       ;IEC talker: Longest wait for the listener to acknowledge
    t2_iec_eoi = 256        ;IEC listener: A talker that waits this long means EOI
    t2_iec_eoi_ack = 100    ;IEC listener: Delay that times the pulse acknowledging EOI.
                            ;  With overhead the pulse is about 140 us long.
    t2_iec_eoi_late = 32768 ;IEC bystander: Longest wait before acknowledging an EOI
                            ;  that was meant for some other device

;Bus commands (the same on IEC and IEEE-488)
    cmd_unlisten = 0x3f     ;UNLISTEN
    cmd_talk = 0x40         ;TALK (low 5 bits = primary address)
    cmd_untalk = 0x5f       ;UNTALK

;==================================================================================================
;Macros
;==================================================================================================

;The program looks like it was written with macros, or was the output of
;a compiler.  A few sequences of instructions are repeated in line many
;times, sometimes twice in a row, and several JMPs go to the very next
;instruction.

;IEEE-488 listen mode (29 bytes)
;
;The VIA reads the data lines, DAV, and EOI, and drives NRFD and NDAC.
;Nothing here sets the levels of NRFD and NDAC.  They come out at
;whatever levels are in port B's output register (see "Port B" above).
;Used 4 times on its own and at the end of ieee_release.
;
    .macro ieee_listen
    lda #0x00
    sta via_ddra                            ;Data lines are inputs
    lda via_ddrb
    ora #via_pb3_ieee_nrfd|via_pb2_ieee_ndac
    sta via_ddrb                            ;NRFD and NDAC are outputs
    lda via_pcr
    and #~pcr_ca2_te_bit
    sta via_pcr                             ;CA2 low: transceivers listen
    lda via_ddrb
    and #~(via_pb5_ieee_eoi|via_pb4_ieee_dav)
    sta via_ddrb                            ;DAV and EOI are inputs
    .endm

;IEEE-488 talk mode (26 bytes)
;
;The VIA drives the data lines, DAV, and EOI, and reads NRFD and NDAC.
;The data lines are released.  Nothing here sets the levels of DAV and
;EOI.  They come out at whatever levels are in port B's output register
;(see "Port B" above).  Used once, at lab_fa55_talk_mode.
;
    .macro ieee_talk
    lda #0xff
    sta via_porta_nh                        ;Data lines high
    sta via_ddra                            ;Data lines are outputs
    lda via_ddrb
    and #~(via_pb3_ieee_nrfd|via_pb2_ieee_ndac)
    ora #via_pb5_ieee_eoi|via_pb4_ieee_dav
    sta via_ddrb                            ;NRFD and NDAC are inputs, DAV and EOI are outputs
    lda via_pcr
    ora #pcr_ca2_te_hi
    sta via_pcr                             ;CA2 high: transceivers talk
    .endm

;IEEE-488 release (82 bytes)
;
;Release ATN, set every handshake line and data line high, then go to
;listen mode.  Each bit is set by its own lda, ora, sta, even the two in
;the PCR and the four in port B.  Used 5 times.
;
    .macro ieee_release
    lda via_pcr
    ora #pcr_ca2_te_hi
    sta via_pcr                             ;CA2 high: transceivers talk
    lda via_pcr
    ora #pcr_cb2_atn_hi
    sta via_pcr                             ;Release ATN
    lda via_portb
    ora #via_pb4_ieee_dav
    sta via_portb                           ;DAV high
    lda via_portb
    ora #via_pb5_ieee_eoi
    sta via_portb                           ;EOI high
    lda via_portb
    ora #via_pb3_ieee_nrfd
    sta via_portb                           ;NRFD high
    lda via_portb
    ora #via_pb2_ieee_ndac
    sta via_portb                           ;NDAC high
    lda #0xff
    sta via_porta_nh                        ;Data lines high
    ieee_listen                             ;IEEE-488 listen mode
    .endm

;IEC CLK in (18 bytes)
;
;PB7 is made an input, which lets go of CLK.  Used 4 times.
;
;NOTE: The last four instructions do nothing.  They work out a PCR value
;with CB2 high, but the last one is an lda where an sta would be needed
;to use it.  iec_clk_out has the same thing with CB2 low.  If they did
;store, IEEE-488 ATN would follow the direction of CLK, which would be
;wrong.  They may be left over from hardware that used CB2 differently.
;
    .macro iec_clk_in
    lda via_ddrb
    and #~via_pb7_iec_clk
    sta via_ddrb                            ;CLK is an input
    lda via_pcr
    and #~pcr_cb2_mask
    ora #pcr_cb2_atn_hi
    lda via_pcr                             ;NOTE: Does nothing (see above)
    .endm

;IEC CLK out (18 bytes)
;
;PB7 is made an output, which puts the level in bit 7 of port B's output
;register on CLK.  Used once, at lab_faa5_turnaround.
;
    .macro iec_clk_out
    lda via_ddrb
    ora #via_pb7_iec_clk
    sta via_ddrb                            ;CLK is an output
    lda via_pcr
    and #~pcr_cb2_mask
    ora #pcr_cb2_lo
    lda via_pcr                             ;NOTE: Does nothing (see iec_clk_in)
    .endm

    .list (me)              ;Show the instructions inside macros in the listing file

    .area CODE1 (ABS)
    .org 0xf000

;==================================================================================================
;Lower half of the EPROM (not used)
;==================================================================================================

;These 2048 bytes are not code and nothing in the upper half refers to
;them.  They are only here so that this file assembles to the same 4K
;image as the EPROM.  Whether the CPU can even see them at 0xf000 depends
;on the address decoding, which is not known.
;
;The bytes are 0x00 for 128 addresses, then 0xff for 128, over and over
;(every bit is the same as address bit 7), except for 38 bytes that have
;one or two bits the other way.  Most of those are at addresses that end
;in 0x8 or 0xb.  That is what RAM looks like before anything is written
;to it, so this is probably whatever was in the unused part of the EPROM
;programmer's buffer.
;
unused_f000:
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f000
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f010
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f020
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f030
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f040
    .byte 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f050
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x90, 0x00, 0x00, 0x00, 0x00 ;f060
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f070
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f080
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f090
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f0f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f100
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f110
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f120
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f130
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f140
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f150
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f160
    .byte 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f170
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f180
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfc, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f190
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfd, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfd, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f1f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f200
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f210
    .byte 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f220
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x90, 0x00, 0x00, 0x00, 0x00 ;f230
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f240
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f250
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00 ;f260
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x01, 0x00 ;f270
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f280
    .byte 0xff, 0xff, 0xff, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f290
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2b0
    .byte 0xf7, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f2f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f300
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00 ;f310
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f320
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f330
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f340
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f350
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f360
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f370
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f380
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f390
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfd, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfd, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f3f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f400
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f410
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f420
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f430
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f440
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f450
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f460
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f470
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f480
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f490
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe ;f4a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f4b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f4c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f4d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f4e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f4f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f500
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f510
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f520
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f530
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f540
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f550
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f560
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f570
    .byte 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f580
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f590
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f5a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f5b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xdf, 0xff, 0xff, 0xff, 0xff ;f5c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f5d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f5e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f5f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f600
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00 ;f610
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f620
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f630
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00 ;f640
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f650
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f660
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f670
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f680
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f690
    .byte 0xff, 0xff, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f6a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f6b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f6c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xdf ;f6d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f6e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f6f0
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f700
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f710
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f720
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f730
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f740
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f750
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f760
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ;f770
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f780
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f790
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7a0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xdf, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7b0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7c0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7d0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7e0
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff ;f7f0

;==================================================================================================
;Reset and idle
;==================================================================================================

;Reset
;
;Entered from the RESET vector.  The NMI vector also points here.
;
lab_f800_reset:
    ldx #sp_main
    txs                                     ;Set the stack pointer (see "No RAM" above)
    cld
    clv                                     ;V = 0

    ieee_release                            ;Release every IEEE-488 line, then listen mode
    iec_clk_in                              ;CLK is an input

    lda via_ddrb
    and #~via_pb0_iec_data_in
    sta via_ddrb                            ;DATA in is an input
    lda via_portb
    ora #via_pb7_iec_clk
    sta via_portb                           ;CLK high (for when it is made an output)
    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA
    lda via_ddrb
    ora #via_pb1_iec_data_out
    sta via_ddrb                            ;DATA out is an output

    lda #0b00000000                         ;Set up VIA ACR:
                                            ;ACR7=0 \ Timer 1 = One-shot,
                                            ;ACR6=0 / no output on PB7
                                            ;ACR5=0 Timer 2 = One-shot
                                            ;ACR4=0 \
                                            ;ACR3=0  Shift Register Disabled
                                            ;ACR2=0 /
                                            ;ACR1=0 Port B Latch = Disabled
                                            ;ACR0=0 Port A Latch = Disabled
    sta via_acr

    lda via_pcr
    and #~pcr_ca1_pos_edge
    sta via_pcr                             ;CA1 interrupts on a negative edge

    ;Delay about 26 ms

    ldx #20
    ldy #0xff
lab_f89a_delay:
    dey
    bne lab_f89a_delay
    dex
    bne lab_f89a_delay

    lda #0x80|via_ifr_ca1
    sta via_ier                             ;Enable the CA1 interrupt (IEC ATN asserted).
                                            ;  It can not happen until the cli at
                                            ;  lab_f998_enable.
    ;Fall through

;Start over
;
;Jumped to when a byte can not be sent to IEEE-488 (sub_fd63_ieee_out) and
;when the E-Link has finished standing aside for a serial device
;(lab_feb1_stand_aside).  The first of those jumps out of a subroutine, so
;the stack pointer is set again here.
;
lab_f8a5_restart:
    ldx #sp_main
    txs                                     ;Set the stack pointer
    cld
    clv                                     ;V = 0

    ieee_release                            ;Release every IEEE-488 line, then listen mode

    lda #0b00000000
    sta via_acr                             ;Set up VIA ACR as in lab_f800_reset

    jmp lab_f904_idle                       ;Jumps to the next instruction

;Idle: release every line and wait for the computer to assert ATN
;
;Jumped to when there is nothing more to do: after UNLISTEN or UNTALK,
;and when the E-Link gives up because of a timeout.  The only way out of
;here is the ATN interrupt (lab_f99d_irq).
;
lab_f904_idle:
    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA
    lda via_portb
    ora #via_pb7_iec_clk
    sta via_portb                           ;CLK high

    iec_clk_in                              ;CLK is an input
    ieee_listen                             ;IEEE-488 listen mode
    ieee_release                            ;Release every IEEE-488 line, then listen mode again

    jmp lab_f998_enable                     ;Jumps to the next instruction

lab_f998_enable:
    cli                                     ;Allow the ATN interrupt

lab_f999_wait_atn:
    jmp lab_f999_wait_atn                   ;Loop until the interrupt

;A byte with bit 6 set.  BIT on this byte sets the V flag (see
;lab_faec_wait_data_lo).  It is the opcode for RTI but is never executed.
mem_f99c_bit6:
    .byte 0x40

;==================================================================================================
;IEC ATN: receive command bytes and repeat them on IEEE-488
;==================================================================================================

;Interrupt handler: the computer has asserted IEC ATN
;
;The only interrupt enabled is CA1, the falling edge of IEC ATN.  This is
;not a subroutine and it does not return.  Whatever the E-Link was doing
;is abandoned and it starts over from here.  It does the jobs of ATNIRQ
;and ATNSRV in the 1541 DOS.
;
;IEC DATA is pulled low, as the response to ATN, about 200 us after ATN
;falls.
;
;If an IEEE-488 device was talking, it may be holding DAV low with a byte
;that the computer has not taken.  ieee_release below makes it let go:
;NRFD and NDAC both go high while DAV is low.  The 4040 DOS takes that to
;mean the listener has gone away.  It releases DAV and keeps the byte for
;the next TALK (TLK20 in the 4040 DOS).
;
lab_f99d_irq:
    lda #via_ifr_ca1
    sta via_ifr                             ;Clear the CA1 interrupt flag

    ldx #sp_main
    txs                                     ;Reset the stack pointer.  Nothing that the
                                            ;  interrupt pushed is used (see "No RAM" above).

    iec_clk_in                              ;CLK is an input.  If the E-Link was the IEC
                                            ;  talker, it is not any more.

    lda via_portb
    ora #via_pb7_iec_clk
    sta via_portb                           ;CLK high (for when it is made an output)

    ieee_listen                             ;IEEE-488 listen mode
    ieee_release                            ;Release every IEEE-488 line, then listen mode again.
                                            ;  This is what makes an IEEE-488 talker let go
                                            ;  (see above).

    cli                                     ;Allow the next ATN interrupt
    clv                                     ;V = 0

    lda via_portb
    ora #via_pb1_iec_data_out
    sta via_portb                           ;Pull DATA low as the response to ATN

    iec_clk_in                              ;CLK is an input (it already is)

    lda via_pcr
    and #~pcr_cb2_atn_bit
    sta via_pcr                             ;Assert IEEE-488 ATN

    jmp lab_fa55_talk_mode                  ;Jumps to the next instruction

lab_fa55_talk_mode:
    ieee_talk                               ;IEEE-488 talk mode.  DAV and EOI come out at the
                                            ;  levels last copied into port B's output register
                                            ;  (see "Port B" above).  That was when DATA was
                                            ;  pulled low just above, so they are high unless
                                            ;  something was still holding them low on the bus
                                            ;  then.

    jmp lab_fa72_first_cmd                  ;Jumps to the next instruction

;Receive the first command byte and repeat it on IEEE-488
;
;The byte is acknowledged on IEC before it is sent to IEEE-488, whatever
;it is.  If no IEEE-488 device takes it, sub_fd63_ieee_out does not
;return and the E-Link goes idle.
;
lab_fa72_first_cmd:
    sei                                     ;No interrupts while there is a return address
                                            ;  on the stack (see "No RAM" above)
    jsr sub_fcb7_iec_acptr                  ;Receive the command byte from IEC into Y
    jsr sub_fd63_ieee_out                   ;Send it to IEEE-488 (ATN is asserted there)
    cli

    cpy #cmd_talk
    bcs lab_fa81_not_listen                 ;Branch if the command is 0x40 or higher
    jmp lab_fe42_listen                     ;0x00-0x3f: UNLISTEN, or treat as LISTEN

lab_fa81_not_listen:
    cpy #cmd_untalk
    bne lab_fa88_talk                       ;Branch if it is not UNTALK
    jmp lab_fdd0_untalk

;==================================================================================================
;TALK: copy bytes from IEEE-488 to IEC
;==================================================================================================

;TALK
;
;Any first command byte from 0x40 up that is not UNTALK is treated as
;TALK.  The computer will now either send one more command byte (the
;secondary address) or release ATN.  Either way it lets CLK go high first.
;
lab_fa88_talk:
    lda via_portb
    cmp via_portb
    bne lab_fa88_talk                       ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    beq lab_fa88_talk                       ;Wait for CLK high

    lda via_portb
    and #via_pb6_iec_atn_in
    eor #via_pb6_iec_atn_in
    beq lab_faa5_turnaround                 ;Branch if ATN has been released

    ;ATN is still asserted, so this is another command byte

    sei
    jsr sub_fcb7_iec_acptr                  ;Receive the command byte from IEC into Y
    jsr sub_fd63_ieee_out                   ;Send it to IEEE-488 (ATN is asserted there)
    cli
    ;Fall through.  IEC ATN is not looked at again: if the computer sent a
    ;third command byte, it would not be received.

;Turn around: become the IEC talker and an IEEE-488 listener
;
;The computer pulls DATA low, releases ATN and CLK, and waits for the
;talker to pull CLK low.  Like ATN100 in the 1541 DOS.
;
lab_faa5_turnaround:
    ieee_listen                             ;IEEE-488 listen mode

    ;NOTE: Nothing here sets the levels of NRFD and NDAC.  They come out at
    ;the levels last copied into port B's output register (see "Port B"
    ;above).  That was at lab_fdc2_accepted, where the device that took the
    ;command byte was holding NDAC high and NRFD low (ATN30 in the 4040
    ;DOS).  So the E-Link now holds NRFD low and leaves NDAC high until
    ;lab_fafe_ieee_in.  It matters that NRFD is low.  The 4040 DOS waits
    ;for NRFD high before it sends (TLK10), and if it found NRFD and NDAC
    ;both high after it asserted DAV it would stop talking (TLK20).

    lda via_pcr
    ora #pcr_cb2_atn_hi
    sta via_pcr                             ;Release IEEE-488 ATN

    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA
    lda via_portb
    and #~via_pb7_iec_clk
    sta via_portb                           ;CLK low (for when it is made an output, next)

    iec_clk_out                             ;CLK is an output: pull CLK low.
                                            ;  The E-Link is the IEC talker now.

lab_faec_wait_data_lo:
    lda via_portb
    cmp via_portb
    bne lab_faec_wait_data_lo               ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    bne lab_faec_wait_data_lo               ;Wait for DATA low: the computer is the listener

    bit mem_f99c_bit6                       ;V = 1: the next byte will be the first one
    ;Fall through

;Copy bytes from IEEE-488 to IEC
;
;Each pass reads one byte from IEEE-488 and sends it to IEC.  The loop
;only ends when the computer asserts ATN (lab_f99d_irq) or when one of
;the timeouts in it sends the E-Link to lab_f904_idle.
;
;The order of the steps is what lets the E-Link do without a read-ahead
;buffer:
;
;  1. Set NRFD high (ready for data) and wait for the IEEE-488 talker to
;     assert DAV.
;  2. Read the byte and EOI from the bus, but do not answer DAV yet.
;  3. Release IEC CLK (ready to send) and wait for the computer to
;     release DATA (ready for data).  The EOI handshake, if there is
;     one, is also done here.
;  4. Pull CLK low.  The computer is now receiving the byte.
;  5. Only now pull NRFD low and set NDAC high (data accepted), and wait
;     for the IEEE-488 talker to release DAV.
;  6. Set NDAC low and NRFD high again.
;  7. Send the eight bits to IEC and wait for the computer to
;     acknowledge them.
;
;If the computer does not want the byte, it asserts ATN instead of
;releasing DATA in step 3.  That ends the loop before step 4 is reached.
;The 4040 DOS does not fetch its next byte until it sees NRFD go low
;(TLK20 and TLK30 in the 4040 DOS), which has not happened, and the
;interrupt handler then makes it let go of the byte it is holding (see
;lab_f99d_irq).  It will send the same byte after the next TALK.
;
;From step 6 on, the IEEE-488 talker is free to put its next byte on the
;bus while this one is still being sent to IEC, but it is no further
;along than that until step 5 comes around again.
;
;On entry at lab_fafb_talk_loop, V is 1 for the first byte after a TALK
;and 0 for every other byte.  CLK is held low.
;
lab_fafb_talk_loop:
    jmp lab_fafe_ieee_in                    ;Jumps to the next instruction

;Step 1
lab_fafe_ieee_in:
    ldx #0                                  ;X = flags: not the last byte

    lda via_portb
    and #~via_pb2_ieee_ndac
    sta via_portb                           ;NDAC low (data not accepted)
    lda via_portb
    ora #via_pb3_ieee_nrfd
    sta via_portb                           ;NRFD high (ready for data)

    bvc lab_fb20_not_first                  ;Branch if this is not the first byte

    ;This is the first byte after a TALK.  If the IEEE-488 device is going
    ;to talk at all, it has been waiting for NRFD high and asserts DAV
    ;almost at once.  If the address belongs to a serial device, or to
    ;nothing, no byte will come.  Give up quickly in that case because the
    ;E-Link is holding IEC CLK low, which is in the way of a serial talker.

    lda #<t2_ieee_first
    sta via_t2cl
    lda #>t2_ieee_first
    sta via_t2ch                            ;Start T2 for 1 ms
    clv                                     ;V = 0: the following bytes are not the first
    jmp lab_fb2a_wait_dav_lo

lab_fb20_not_first:
    lda #<t2_ieee_timeout
    sta via_t2cl
    lda #>t2_ieee_timeout
    sta via_t2ch                            ;Start T2 for 65 ms

lab_fb2a_wait_dav_lo:
    lda via_portb
    and #via_pb4_ieee_dav
    beq lab_fb3b_dav_lo                     ;Branch if DAV is low (data valid)
    lda via_ifr
    and #via_ifr_t2
    beq lab_fb2a_wait_dav_lo                ;Keep waiting until T2 times out

    ;Timed out: there is no byte.  Going idle releases CLK.  The computer
    ;takes that to mean a byte is coming, and when none does its KERNAL
    ;sets the read timeout bit in ST.  This is also what happens after the
    ;last byte of a file if the computer keeps reading.

lab_fb38_to_idle:
    jmp lab_f904_idle

;Step 2
lab_fb3b_dav_lo:
    lda via_portb
    and #via_pb5_ieee_eoi
    bne lab_fb44_get_data                   ;Branch if EOI is high
    ldx #xf_eoi                             ;X = flags: this is the last byte

lab_fb44_get_data:
    lda via_porta_nh
    eor #0xff                               ;Data lines are inverted
    tay                                     ;Y = the byte

    jmp lab_fb4d_iec_ready                  ;Jumps to the next instruction

;Step 3
lab_fb4d_iec_ready:
    lda #<t2_iec_ready
    sta via_t2cl
    lda #>t2_iec_ready
    sta via_t2ch                            ;Start T2 for 24 us

lab_fb57_wait_t2:
    lda via_ifr
    and #via_ifr_t2
    beq lab_fb57_wait_t2                    ;Wait for T2 to time out

    lda via_portb
    ora #via_pb7_iec_clk
    sta via_portb                           ;CLK high: ready to send

lab_fb66_check_data:
    lda via_portb
    cmp via_portb
    bne lab_fb66_check_data                 ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    beq lab_fb81_data_lo                    ;Branch if DATA is low, which it should be: the
                                            ;  listener holds it low until it sees CLK high

    ;NOTE: DATA is already high.  The byte is then sent the way a last
    ;byte is, whether it is one or not: the E-Link first waits for DATA to
    ;go low and (at lab_fb9c_wait_ready) high again.  A listener only does
    ;that to acknowledge EOI.  The flag in X is not looked at.  This
    ;happens to any byte that follows a byte sent with EOI, because the
    ;C64 KERNAL lets go of DATA once it has received one (ACPTR).

lab_fb72_data_hi:
    lda via_portb
    cmp via_portb
    bne lab_fb72_data_hi                    ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    bne lab_fb72_data_hi                    ;Wait for DATA low
    jmp lab_fb9c_wait_ready

lab_fb81_data_lo:
    txa
    bpl lab_fb9c_wait_ready                 ;Branch if this is not the last byte

    ;Do the EOI: leave CLK high until the listener pulses DATA low, which
    ;it does when it has been ready for about 250 us and nothing has come

lab_fb84_eoi_data_hi:
    lda via_portb
    cmp via_portb
    bne lab_fb84_eoi_data_hi                ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    beq lab_fb84_eoi_data_hi                ;Wait for DATA high (listener is ready for data)

lab_fb90_eoi_data_lo:
    lda via_portb
    cmp via_portb
    bne lab_fb90_eoi_data_lo                ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    bne lab_fb90_eoi_data_lo                ;Wait for DATA low (listener acknowledges EOI)

lab_fb9c_wait_ready:
    lda via_portb
    and #~via_pb7_iec_clk
    tax                                     ;X = what to write to port B to pull CLK low.
                                            ;  The flags in X are not needed any more.

lab_fba2_wait_data_hi:
    lda via_portb
    and #via_pb0_iec_data_in
    beq lab_fba2_wait_data_hi               ;Wait for DATA high (listener is ready for data)

;Step 4
    stx via_portb                           ;CLK low, at most about 17 us after DATA went
                                            ;  high.  The computer would take a delay of about
                                            ;  250 us here to mean EOI.

;Step 5
    lda via_portb
    and #~via_pb3_ieee_nrfd
    sta via_portb                           ;NRFD low (not ready for data)
    lda via_portb
    ora #via_pb2_ieee_ndac
    sta via_portb                           ;NDAC high (data accepted)

lab_fbbc_wait_dav_hi:
    lda via_portb
    and #via_pb4_ieee_dav
    beq lab_fbbc_wait_dav_hi                ;Wait for the talker to release DAV.  There is no
                                            ;  timeout on this wait.  The 4040 DOS fetches its
                                            ;  next byte first (TLK30), which may mean reading
                                            ;  the disk.  The computer waits too: CLK is low.

;Step 6
    lda via_portb
    and #~via_pb2_ieee_ndac
    sta via_portb                           ;NDAC low (data not accepted)
    lda via_portb
    ora #via_pb3_ieee_nrfd
    sta via_portb                           ;NRFD high (ready for data)

;Step 7
    nop
    nop
    nop
    nop
    nop

    ldx #7                                  ;X = bit counter.  The loop ends when it goes negative.

    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA (it already is)

    ;Send 8 bits, low bit first.  With a 1 MHz clock, CLK is high (bit
    ;valid) for 106 us and low for 58 or 59 us between bits.

lab_fbe2_bit_loop:
    tya
    ror a                                   ;Next bit into carry
    tay
    bcs lab_fc3e_send_1                     ;Branch if the bit is 1
    bcc lab_fbe9_send_0                     ;Branch always, to the next instruction.  This and
                                            ;  the nop at lab_fc3e_send_1 are there to make a 0
                                            ;  and a 1 take the same time.  They are one cycle
                                            ;  apart anyway because the bcs crosses a page.

;Send a 0 bit: DATA low while CLK is high
lab_fbe9_send_0:
    lda via_portb
    eor #via_pb7_iec_clk|via_pb1_iec_data_out
    sta via_portb                           ;CLK high and DATA low, both at once.
                                            ;  NOTE: The bit has no setup time.  Other talkers
                                            ;  (the 1541 DOS, the Interpod) put the bit on DATA
                                            ;  and wait a while before they let CLK go high.
    .rept 48                                ;48 nops = 96 us
    nop
    .endm

    lda via_portb
    eor #via_pb7_iec_clk|via_pb1_iec_data_out
    sta via_portb                           ;CLK low and DATA released, both at once

    dex
    bmi lab_fc94_wait_ack                   ;Branch if that was the last bit

    .rept 15                                ;15 nops = 30 us
    nop
    .endm

    jmp lab_fbe2_bit_loop

;Send a 1 bit: DATA stays released while CLK is high
lab_fc3e_send_1:
    nop

    lda via_portb
    ora #via_pb7_iec_clk
    sta via_portb                           ;CLK high

    .rept 48                                ;48 nops = 96 us
    nop
    .endm

    lda via_portb
    and #~via_pb7_iec_clk
    sta via_portb                           ;CLK low

    dex
    bmi lab_fc94_wait_ack                   ;Branch if that was the last bit

    .rept 15                                ;15 nops = 30 us
    nop
    .endm

    jmp lab_fbe2_bit_loop

;All 8 bits have been sent.  The listener must pull DATA low within 1 ms
;to acknowledge the byte.
lab_fc94_wait_ack:
    lda #<t2_iec_ack
    sta via_t2cl
    lda #>t2_iec_ack
    sta via_t2ch                            ;Start T2 for 1 ms

lab_fc9e_ack_loop:
    lda via_ifr
    and #via_ifr_t2
    beq lab_fca8_check_data                 ;Branch if T2 has not timed out
    jmp lab_f904_idle                       ;Not acknowledged: give up

lab_fca8_check_data:
    lda via_portb
    cmp via_portb
    bne lab_fca8_check_data                 ;Read again if anything changed (debounce)
    and #via_pb0_iec_data_in
    bne lab_fc9e_ack_loop                   ;Loop while DATA is high

    jmp lab_fafb_talk_loop                  ;Acknowledged.  Go get the next byte (V = 0).

;==================================================================================================
;Subroutines
;==================================================================================================

;Receive a byte from the IEC talker into Y and acknowledge it
;
;Like ACPTR in the 1541 DOS.  If the talker waits more than 256 us before
;it starts, that is EOI: acknowledge it and set xf_eoi.
;
;Returns the byte in Y and flags in X:
;
;  xf_eoi     The talker signalled EOI: this is the last byte
;  xf_atn     IEC ATN was asserted when the talker was ready to send,
;             so the byte is a command
;  xf_8_bits  Always set
;
;Call with interrupts off.  They are on while this routine runs, so that
;ATN can end it, and off again when it returns.  Because they are on, the
;stack pointer is moved up for as long as the routine runs (see "No RAM"
;above).  The return address stays where the jsr put it.
;
;Does not return if the talker signals EOI and then still does not start.
;
sub_fcb7_iec_acptr:
    ldx #sp_main
    txs                                     ;Stack pointer = 0x07 while interrupts are on
    cli

    ldx #0                                  ;X = flags and bit count
    ldy #0                                  ;Y = the byte

lab_fcbf_wait_clk_hi:
    lda via_portb
    cmp via_portb
    bne lab_fcbf_wait_clk_hi                ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    beq lab_fcbf_wait_clk_hi                ;Wait for CLK high (talker is ready to send)

    lda via_portb
    and #via_pb6_iec_atn_in
    eor #via_pb6_iec_atn_in
    beq lab_fcd6_ready                      ;Branch if ATN is not asserted
    ldx #xf_atn                             ;X = flags: the byte is a command

lab_fcd6_ready:
    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA (ready for data)

lab_fcde_wait_data_hi:
    lda via_portb
    and #via_pb0_iec_data_in
    beq lab_fcde_wait_data_hi               ;Wait for DATA high (all listeners are ready)

    lda #<t2_iec_eoi
    sta via_t2cl
    lda #>t2_iec_eoi
    sta via_t2ch                            ;Start T2 for 256 us

lab_fcef_wait_clk_lo:
    lda via_ifr
    and #via_ifr_t2
    bne lab_fd04_eoi                        ;Branch if T2 has timed out

lab_fcf6_debounce:
    lda via_portb
    cmp via_portb
    bne lab_fcf6_debounce                   ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    bne lab_fcef_wait_clk_lo                ;Loop while CLK is high
    beq lab_fd29_get_bits                   ;Branch always: CLK is low, the talker is starting

    ;Timer ran out.  The talker is signalling EOI.

lab_fd04_eoi:
    txa
    bpl lab_fd0a_eoi_ack                    ;Branch if this is the first time
    jmp lab_fb38_to_idle                    ;The EOI was acknowledged and the talker has still
                                            ;  not started: give up

lab_fd0a_eoi_ack:
    lda via_portb
    ora #via_pb1_iec_data_out
    sta via_portb                           ;Pull DATA low to acknowledge the EOI

    lda #<t2_iec_eoi_ack
    sta via_t2cl
    lda #>t2_iec_eoi_ack
    sta via_t2ch                            ;Start T2 for 100 us

lab_fd1c_wait_t2:
    lda via_ifr
    and #via_ifr_t2
    beq lab_fd1c_wait_t2                    ;Wait for T2 to time out

    txa
    ora #xf_eoi
    tax                                     ;X = flags: EOI received
    bne lab_fcd6_ready                      ;Branch always to release DATA, which has been
                                            ;  low for about 140 us by then, and give the
                                            ;  talker another 256 us to start

lab_fd29_get_bits:
    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA (it already is)

lab_fd31_wait_clk_hi:
    lda via_portb
    bpl lab_fd31_wait_clk_hi                ;Wait for CLK high (the bit is valid)

    lsr a                                   ;Shift DATA into carry, from the same read
    tya
    ror a                                   ;Rotate the bit in
    tay

lab_fd3a_wait_clk_lo:
    lda via_portb
    bmi lab_fd3a_wait_clk_lo                ;Wait for CLK low

    inx                                     ;Count the bit
    txa
    and #xf_8_bits
    beq lab_fd31_wait_clk_hi                ;More bits

    .rept 15                                ;15 nops = 30 us
    nop
    .endm

    lda via_portb
    ora #via_pb1_iec_data_out
    sta via_portb                           ;Pull DATA low to acknowledge the byte

    txa                                     ;Save X
    sei                                     ;No interrupts from here on
    ldx #sp_in_sub
    txs                                     ;Stack pointer = 0x05 so that rts pulls the return
                                            ;  address from 0x0106-0x0107
    tax                                     ;Restore X
    rts

;Send the byte in Y to IEEE-488
;
;Like ISOUR in the PET KERNAL.  If xf_eoi is set in X, EOI is asserted
;with the byte.  The caller sets ATN and must have put the E-Link in
;talk mode.  Y and X are not changed.
;
;Does not return if no device is present or if the byte is not accepted
;within 65 ms.  Jumps to lab_f8a5_restart instead.  The computer is not
;told: the byte was already acknowledged on IEC when it was received.
;It finds out when the E-Link does not respond to its next byte.
;
;Called with interrupts off and they stay off, so the byte goes out
;whole even if the computer asserts ATN in the middle of it.
;
sub_fd63_ieee_out:
    txa
    bpl lab_fd71_eoi_hi                     ;Branch if this is not the last byte

    lda via_portb
    and #~via_pb5_ieee_eoi
    sta via_portb                           ;Assert EOI
    jmp lab_fd79_dav_hi

lab_fd71_eoi_hi:
    lda via_portb
    ora #via_pb5_ieee_eoi
    sta via_portb                           ;Release EOI

lab_fd79_dav_hi:
    lda via_portb
    ora #via_pb4_ieee_dav
    sta via_portb                           ;Release DAV

    lda via_portb
    and #via_pb2_ieee_ndac
    beq lab_fd92_present                    ;Branch if NDAC is low
    lda via_portb
    and #via_pb3_ieee_nrfd
    beq lab_fd92_present                    ;Branch if NRFD is low
    jmp lab_f8a5_restart                    ;NRFD and NDAC both high means nobody is there

lab_fd92_present:
    tya
    eor #0xff                               ;Data lines are inverted
    sta via_porta_nh                        ;Put the data on the bus

lab_fd98_wait_nrfd_hi:
    lda via_portb
    and #via_pb3_ieee_nrfd
    beq lab_fd98_wait_nrfd_hi               ;Wait for NRFD high (ready for data).  There is no
                                            ;  timeout on this wait, and ATN can not end it
                                            ;  because interrupts are off.  The 4040 DOS keeps
                                            ;  NRFD low while it deals with the byte before,
                                            ;  which may mean reading or writing the disk.

    lda via_portb
    and #~via_pb4_ieee_dav
    sta via_portb                           ;Assert DAV (data valid)

    lda #<t2_ieee_timeout
    sta via_t2cl
    lda #>t2_ieee_timeout
    sta via_t2ch                            ;Start T2 for 65 ms

lab_fdb1_wait_ndac_hi:
    lda via_portb
    and #via_pb2_ieee_ndac
    bne lab_fdc2_accepted                   ;Branch if NDAC is high (data accepted)
    lda via_ifr
    and #via_ifr_t2
    beq lab_fdb1_wait_ndac_hi               ;Keep waiting until T2 times out
    jmp lab_f8a5_restart                    ;Timed out.  DAV and the data lines are released
                                            ;  there.

lab_fdc2_accepted:
    lda via_portb
    ora #via_pb4_ieee_dav
    sta via_portb                           ;Release DAV
    lda #0xff
    sta via_porta_nh                        ;Release the data lines
    rts

;==================================================================================================
;UNTALK
;==================================================================================================

;UNTALK
;
;The command has been acknowledged on IEC and sent to IEEE-488.
;
;NOTE: Everything done here is done again at lab_f904_idle.
;
lab_fdd0_untalk:
    ieee_listen                             ;IEEE-488 listen mode
    ieee_release                            ;Release every IEEE-488 line, then listen mode again

    jmp lab_f904_idle

;==================================================================================================
;LISTEN: copy bytes from IEC to IEEE-488
;==================================================================================================

;LISTEN or UNLISTEN
;
;Any first command byte below 0x40 comes here, and so does every command
;byte that follows it.  Y = the command byte.  It has been acknowledged
;on IEC and sent to IEEE-488.
;
lab_fe42_listen:
    cpy #cmd_unlisten
    bne lab_fe49_wait                       ;Branch if it is not UNLISTEN
    jmp lab_f904_idle                       ;UNLISTEN: there is nothing more to do.  No more
                                            ;  command bytes are received until ATN falls again.

;Wait for the computer to either release ATN or be ready to send another
;command byte (CLK high)
lab_fe49_wait:
    lda via_portb
    and #via_pb6_iec_atn_in
    eor #via_pb6_iec_atn_in
    beq lab_fe60_atn_hi                     ;Branch if ATN has been released

lab_fe52_debounce:
    lda via_portb
    cmp via_portb
    bne lab_fe52_debounce                   ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    beq lab_fe49_wait                       ;Loop while CLK is low
    bne lab_fe8d_get_byte                   ;Branch always: go receive the command byte

;The computer has released ATN.  Find out if an IEEE-488 device listens.
;
;When ATN is released on IEEE-488, a 4040 that was told to listen keeps
;NDAC low (ATN50 in the 4040 DOS) and every other 4040 releases NRFD and
;NDAC (ATN60).  Give them 180 us to do that, then look.
;
lab_fe60_atn_hi:
    lda via_pcr
    ora #pcr_cb2_atn_hi
    sta via_pcr                             ;Release IEEE-488 ATN

    lda #<t2_ieee_settle
    sta via_t2cl
    lda #>t2_ieee_settle
    sta via_t2ch                            ;Start T2 for 180 us

lab_fe72_wait_t2:
    lda via_ifr
    and #via_ifr_t2
    beq lab_fe72_wait_t2                    ;Wait for T2 to time out

    nop
    nop
    nop

    lda via_portb
    and #via_pb2_ieee_ndac
    beq lab_fe8d_get_byte                   ;Branch if NDAC is low: a device is listening
    lda via_portb
    and #via_pb3_ieee_nrfd
    beq lab_fe8d_get_byte                   ;Branch if NRFD is low: a device is listening
    jmp lab_feb1_stand_aside                ;NRFD and NDAC both high: none is

lab_fe8d_get_byte:
    sei
    jsr sub_fcb7_iec_acptr                  ;Receive a byte from IEC into Y
    cli

    txa
    and #xf_atn
    beq lab_fe9f_data                       ;Branch if it is a data byte

    ;It is a command byte (a secondary address, or UNLISTEN)

    sei
    jsr sub_fd63_ieee_out                   ;Send it to IEEE-488 (ATN is asserted there)
    cli
    jmp lab_fe42_listen

;The first data byte has been received.  Copy data bytes until the
;computer asserts ATN.
;
;This loop has no exit.  Interrupts are on inside sub_fcb7_iec_acptr, and
;the ATN interrupt (lab_f99d_irq) is what ends it.
;
lab_fe9f_data:
    lda via_pcr
    ora #pcr_cb2_atn_hi
    sta via_pcr                             ;Release IEEE-488 ATN.  It normally has been
                                            ;  released already (lab_fe60_atn_hi).

    sei

lab_fea8_data_loop:
    jsr sub_fd63_ieee_out                   ;Send the byte to IEEE-488, with EOI if xf_eoi
    jsr sub_fcb7_iec_acptr                  ;Receive the next byte from IEC into Y
    jmp lab_fea8_data_loop

;No IEEE-488 device is listening: stand aside
;
;The address belongs to a serial device or to nothing at all.  The E-Link
;is still holding IEC DATA low from when it acknowledged the last command
;byte.  It lets go of DATA when the computer is ready to send the first
;data byte, as a listener would, and starts over as soon as the computer
;begins to send it (CLK low).  It does not receive or acknowledge the
;byte.  A serial device that is listening does that.  If none is, the
;byte goes unacknowledged and the computer's KERNAL reports a timeout
;(FRMERR in the C64 KERNAL).
;
;There is one case where the E-Link has to do something.  If the byte is
;the last one, the computer signals EOI by not starting to send, and then
;waits with no timeout for a listener to acknowledge the EOI (ISR03 in
;the C64 KERNAL).  A serial device does that after about 250 us and the
;computer then starts.  If CLK is still high after 33 ms there is no such
;device, so the E-Link acknowledges the EOI itself to keep the computer
;from waiting forever.
;
;This is the first part of sub_fcb7_iec_acptr over again, with a longer
;time and different exits.
;
;NOTE: The E-Link does not get this far until nearly 0.5 ms after it
;acknowledged the last command byte.  That byte had to be sent to
;IEEE-488 first, and then there was the wait at lab_fe60_atn_hi.  If the
;computer is ready to send before then, DATA is let go late and the
;computer has to wait.  A serial listener starts timing the talker as
;soon as it has released DATA itself (ACPTR in the 1541 DOS), and takes
;256 us without a start to mean EOI.  The C64 KERNAL is ready about
;160 us after it releases ATN when it sends a file name (OPENI), which is
;close to the limit: the serial device may see an EOI that the computer
;did not send.
;
lab_feb1_stand_aside:
    ldx #sp_main                            ;NOTE: Has no effect.  There is no txs here, as
                                            ;  there is in sub_fcb7_iec_acptr, and X is
                                            ;  loaded again below.  The stack pointer is
                                            ;  already 0x07.
    cli                                     ;Interrupts are already on

    ldx #0                                  ;X = flags
    ldy #0                                  ;Y is not used here

lab_feb8_wait_clk_hi:
    lda via_portb
    cmp via_portb
    bne lab_feb8_wait_clk_hi                ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    beq lab_feb8_wait_clk_hi                ;Wait for CLK high (talker is ready to send)

    lda via_portb
    and #via_pb6_iec_atn_in
    eor #via_pb6_iec_atn_in
    beq lab_fecf_ready                      ;Branch if ATN is not asserted
    ldx #xf_atn                             ;X = flags.  This flag is not used here.

lab_fecf_ready:
    lda via_portb
    and #~via_pb1_iec_data_out
    sta via_portb                           ;Release DATA

lab_fed7_wait_data_hi:
    lda via_portb
    and #via_pb0_iec_data_in
    beq lab_fed7_wait_data_hi               ;Wait for DATA high (all listeners are ready)

    lda #<t2_iec_eoi_late
    sta via_t2cl
    lda #>t2_iec_eoi_late
    sta via_t2ch                            ;Start T2 for 33 ms

lab_fee8_wait_clk_lo:
    lda via_ifr
    and #via_ifr_t2
    bne lab_fefd_eoi                        ;Branch if T2 has timed out

lab_feef_debounce:
    lda via_portb
    cmp via_portb
    bne lab_feef_debounce                   ;Read again if anything changed (debounce)
    and #via_pb7_iec_clk
    bne lab_fee8_wait_clk_lo                ;Loop while CLK is high
    beq lab_ff22_started                    ;Branch always: CLK is low, the talker is starting

    ;Timer ran out.  The talker is signalling EOI and nothing else has
    ;acknowledged it.

lab_fefd_eoi:
    txa
    bpl lab_ff03_eoi_ack                    ;Branch if this is the first time
    jmp lab_f8a5_restart                    ;The EOI was acknowledged and the talker has still
                                            ;  not started: give up

lab_ff03_eoi_ack:
    lda via_portb
    ora #via_pb1_iec_data_out
    sta via_portb                           ;Pull DATA low to acknowledge the EOI

    lda #<t2_iec_eoi_ack
    sta via_t2cl
    lda #>t2_iec_eoi_ack
    sta via_t2ch                            ;Start T2 for 100 us

lab_ff15_wait_t2:
    lda via_ifr
    and #via_ifr_t2
    beq lab_ff15_wait_t2                    ;Wait for T2 to time out

    txa
    ora #xf_eoi
    tax                                     ;X = flags: EOI was acknowledged
    bne lab_fecf_ready                      ;Branch always to release DATA, which has been
                                            ;  low for about 140 us by then, and give the
                                            ;  talker another 33 ms to start

lab_ff22_started:
    jmp lab_f8a5_restart                    ;The computer is sending the byte.  Start over,
                                            ;  which leaves DATA released, and take no part.

;Not used.  213 bytes of 0x00.
    .rept 213
    .byte 0x00
    .endm

vectors:
    .word lab_f800_reset    ;NMI
    .word lab_f800_reset    ;RESET
    .word lab_f99d_irq      ;IRQ
