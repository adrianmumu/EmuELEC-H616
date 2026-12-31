// SPDX-License-Identifier: MIT
// ARM7 side of the test ROM: the save chip, which DraStic only answers to on this CPU.
static void chip(void)
{
    u8 d[4] = { 'O', 'K', 0, 0 };
    if (!fifoCheckValue32(FIFO_USER_01)) return;
    u32 n = fifoGetValue32(FIFO_USER_01);
    if (n < 0x100) {
        d[2] = n;
        cardEepromSectorErase(0);
        cardWriteEeprom(0, d, 4, 3);
    }
    cardReadEeprom(0, d, 4, 3);
    fifoSendValue32(FIFO_USER_01, d[0] == 'O' && d[1] == 'K' ? d[2] : 0);
}