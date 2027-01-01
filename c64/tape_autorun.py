# SPDX-License-Identifier: GPL-2.0-or-later
# Usage: tape_autorun.py <vice-libretro folder>. Makes C64 tapes that fall back to BASIC start the game.
import sys

f = sys.argv[1] + "/libretro/libretro-core.c"
t = open(f, encoding="utf-8", newline="").read()
nl = "\r\n" if "\r\n" in t else "\n"
t = t.replace("\r\n", "\n")


def put(old, new):
    global t
    assert t.count(old) == 1, (t.count(old), old)
    t = t.replace(old, new)


put("#define AUTOLOADWARP_TAPE_DEBUG 0\n", """/* Some tape loaders fall back to BASIC instead of starting the game, and by
 * then autostart has already given up because the loader left the ROM area.
 * Type RUN for them, and if that comes back to BASIC, LOAD the next program. */
static unsigned tape_autorun_step = 0;
extern unsigned int reg_pc;

static void tape_autorun(void)
{
   static const uint8_t ready[] = {18, 5, 1, 4, 25, 46};
   static unsigned idle = 0;
   uint16_t screen_addr;
   uint8_t column, line_length;
   int blinking;

   if (     tape_autorun_step > 3 || noautostart || !tape_enabled || tape_motor
         || !tape_counter || autostart_in_progress()
         || machine_addr_in_ram(reg_pc)
         || !kbdbuf_is_empty() || !kbdbuf_queue_is_empty())
   {
      idle = 0;
      return;
   }

   mem_get_cursor_parameter(&screen_addr, &column, &line_length, &blinking);
   for (unsigned i = 0; i < sizeof(ready); i++)
      if (column || !blinking || mem_read_screen(screen_addr - line_length + i) != ready[i])
      {
         idle = 0;
         return;
      }

   if (++idle < 25)
      return;

   idle = 0;
   kbdbuf_feed(tape_autorun_step++ % 2 ? "LOAD\\r" : "RUN\\r");
}

#define AUTOLOADWARP_TAPE_DEBUG 0
""")
put("      /* Allow re-enabling warp during tape loading music playback by pressing Space */\n",
    "      tape_autorun();\n\n      /* Allow re-enabling warp during tape loading music playback by pressing Space */\n")
put("         request_restart = false;\n         emu_reset(0);\n",
    "         request_restart = false;\n         tape_autorun_step = 0;\n         emu_reset(0);\n")
# a power cut leaves the last tape in TEMP, and then every zip starts that one
put("         path_mkdir(retro_temp_directory);\n         if (", "         if (path_is_directory(retro_temp_directory))\n            remove_recurse(retro_temp_directory);\n         path_mkdir(retro_temp_directory);\n         if (")
# Lemmings: the alphabet puts the "(Fun Levels)" tape before the "(Game - Long)" one
put("               /* Flip memory image first if last */\n", """               /* The tape with the game goes first */
               for (int l = 1; l < zip_m3u_list.num; l++)
                  if (strstr(zip_m3u_list.list[l], "(Game"))
                  {
                     char first[RETRO_PATH_MAX];
                     strlcpy(first, zip_m3u_list.list[0], sizeof(first));
                     strlcpy(zip_m3u_list.list[0], zip_m3u_list.list[l], sizeof(zip_m3u_list.list[0]));
                     strlcpy(zip_m3u_list.list[l], first, sizeof(zip_m3u_list.list[l]));
                     break;
                  }

               /* Flip memory image first if last */
""")
# the speed was whatever the stack held: 0 is as fast as it can
put("   ff_override.fastforward    = enabled;\n", "   ff_override.ratio          = 0;\n   ff_override.notification   = false;\n   ff_override.fastforward    = enabled;\n")
open(f, "w", encoding="utf-8", newline="").write(t.replace("\n", nl))