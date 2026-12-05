/* AK130-1000 application firmware.
 * The host streams raw 8-bit pixels through the mailbox; the CPU turns them
 * into events (pixel >> 4, zero pixels send nothing), runs the frame through
 * the neural processors, optionally lets the last one learn, and reports the
 * result on the host register, the UART and the GPIO pins.
 *
 * Mailbox words:  [31:28] = 1  pixels: [25:24] count (1..3), [23:0] pixels, first in [7:0]
 *                 [31:28] = 2  end of frame: [8] learn, [7:0] class label
 */
#define REG(r) (*(volatile unsigned *)(0x10000000u + 4u * (r)))
enum { CTRL = 0x00, STATUS = 0x01, RESULT = 0x02, ROUTE = 0x08, RESSEL = 0x09, LEARN = 0x0A,
       SWAPPED = 0x0B, NLAY = 0x10, MBOX = 0x30, MBOXSTAT = 0x31, OUT0 = 0x32, OUT1 = 0x33,
       EVENT = 0x40, UART = 0x41, UARTDIV = 0x42, GPIO = 0x43 };
#define WIDTH 28u
#define NPC_SHIFT 2u            /* 4 neurons per class */

static void putch(unsigned c)
{
    while (REG(UART) & 1u) ;
    REG(UART) = c;
}

static void event(unsigned e)
{
    while (!(REG(EVENT) & 1u)) ;
    REG(EVENT) = e;
}

void main(void)
{
    unsigned x = 0, y = 0;
    REG(UARTDIV) = 3;
    /* mesh: host -> p0, p1 ; merge(p0, p1) -> p2 -> p3 -> out */
    REG(ROUTE) = (7u << 24) | (7u << 21) | (2u << 18) | (1u << 15) | (4u << 12) | (3u << 9) | (5u << 6);
    REG(RESSEL) = 3;
    REG(NLAY + 2) = 2;
    REG(CTRL) = 0xF;
    while (REG(STATUS) & 1u) ;
    putch('A'); putch('K'); putch('\n');
    for (;;) {
        unsigned w, cmd;
        while (!(REG(MBOXSTAT) & 1u)) ;
        w = REG(MBOX);
        cmd = w >> 28;
        if (cmd == 1u) {
            unsigned n = (w >> 24) & 3u;
            while (n--) {
                unsigned v = (w >> 4) & 15u;
                if (v) event((y << 9) | (x << 4) | v);
                if (++x == WIDTH) { x = 0; y++; }
                w >>= 8;
            }
        } else if (cmd == 2u) {
            unsigned r, cls;
            REG(LEARN) = w & 0x1FFu;
            REG(STATUS) = 0;
            event(1u << 22);
            while (!(REG(STATUS) & 2u)) ;
            r = REG(RESULT);
            cls = (r & 0x1FFu) >> NPC_SHIFT;
            REG(GPIO) = cls;
            REG(OUT1) = REG(SWAPPED);
            REG(OUT0) = r;
            putch('0' + cls); putch('\n');
            x = 0; y = 0;
        }
    }
}
