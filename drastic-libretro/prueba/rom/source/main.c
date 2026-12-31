// SPDX-License-Identifier: MIT
// Test ROM: a spinning 3D cube on top, buttons and pen below, and a tone.
#include <nds.h>
#include <stdio.h>

static void quad(int r, int g, int b, const int v[4][3])
{
    glColor3b(r, g, b);
    for (int i = 0; i < 4; i++)
        glVertex3v16(v[i][0] * floattov16(0.7), v[i][1] * floattov16(0.7), v[i][2] * floattov16(0.7));
}

int main(void)
{
    static const int f[6][4][3] = {
        {{-1,-1,1},{1,-1,1},{1,1,1},{-1,1,1}}, {{-1,-1,-1},{-1,1,-1},{1,1,-1},{1,-1,-1}},
        {{-1,1,-1},{-1,1,1},{1,1,1},{1,1,-1}}, {{-1,-1,-1},{1,-1,-1},{1,-1,1},{-1,-1,1}},
        {{1,-1,-1},{1,1,-1},{1,1,1},{1,-1,1}}, {{-1,-1,-1},{-1,-1,1},{-1,1,1},{-1,1,-1}} };
    static const char *names[] = { "A", "B", "SELECT", "START", "RIGHT", "LEFT", "UP", "DOWN", "R", "L", "X", "Y" };
    int angle = 0, frame = 0;
    u8 save[4], back[4] = { 0 };
    unsigned seen = 0;

    videoSetMode(MODE_0_3D);
    consoleDemoInit();
    glInit();
    glClearColor(4, 8, 20, 31);
    glClearPolyID(63);
    glClearDepth(0x7FFF);
    glViewport(0, 0, 255, 191);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    gluPerspective(60, 256.0 / 192.0, 0.1, 40);
    glMatrixMode(GL_MODELVIEW);
    sysSetCardOwner(BUS_OWNER_ARM9);
    cardReadEeprom(0, save, 4, 3);
    if (save[0] != 'O' || save[1] != 'K') { save[0] = 'O'; save[1] = 'K'; save[2] = 0; save[3] = 0; }
    soundEnable();
    soundPlayPSG(DutyCycle_50, 440, 100, 64);

    while (1) {
        touchPosition t;
        scanKeys();
        unsigned held = keysHeld();
        seen |= held;
        if (keysDown() & KEY_START) {
            save[2]++;
            cardEepromSectorErase(0);
            cardWriteEeprom(0, save, 4, 3);
            cardReadEeprom(0, back, 4, 3);
        }
        printf("\x1b[0;0HDraStic core test\nframe %d\n\nheld:", frame++);
        for (int i = 0; i < 12; i++) printf(" %s", held >> i & 1 ? names[i] : "-");
        printf("            \n\nseen: %04x\nsaved: %d\nread back: %02x%02x%02x\n", seen, save[2], back[0], back[1], back[2]);
        if (held & KEY_TOUCH) { touchRead(&t); printf("pen: %3d %3d  ", t.px, t.py); }

        glLoadIdentity();
        gluLookAt(0, 0, 3, 0, 0, 0, 0, 1, 0);
        glRotateY(angle);
        glRotateX(angle / 2);
        angle++;
        glPolyFmt(POLY_ALPHA(31) | POLY_CULL_NONE);
        glBegin(GL_QUADS);
        for (int i = 0; i < 6; i++) quad(i & 1 ? 255 : 60, i & 2 ? 255 : 60, i & 4 ? 255 : 60, f[i]);
        glEnd();
        glFlush(0);
        swiWaitForVBlank();
    }
}
