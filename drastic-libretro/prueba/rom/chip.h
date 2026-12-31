// SPDX-License-Identifier: MIT
// ARM7 side of the test ROM: the save chip, driven like retail games do. They drop the
// hold bit on the last byte; libnds does not, and DraStic then never ends the command.
static u8 spi(u8 v, int last)
{
    REG_AUXSPICNT = 0xA000 | (last ? 0 : 0x40);
    REG_AUXSPIDATA = v;
    while (REG_AUXSPICNT & 0x80);
    return REG_AUXSPIDATA;
}
static void chip(void)
{
    u8 d[4] = { 'O', 'K', 0, 0 };
    if (!fifoCheckValue32(FIFO_USER_01)) return;
    u32 n = fifoGetValue32(FIFO_USER_01);
    if (n < 0x100) {
        d[2] = n;
        spi(0x06, 1);   // write enable
        spi(0x0A, 0); spi(0, 0); spi(0, 0); spi(0, 0);   // page write at 0
        for (int i = 0; i < 4; i++) spi(d[i], i == 3);
        for (int i = 0; i < 1000; i++) { spi(0x05, 0); if (!(spi(0, 1) & 1)) break; }
    }
    spi(0x03, 0); spi(0, 0); spi(0, 0); spi(0, 0);
    for (int i = 0; i < 4; i++) d[i] = spi(0, i == 3);
    fifoSendValue32(FIFO_USER_01, d[0] == 'O' && d[1] == 'K' ? d[2] : 0);
}