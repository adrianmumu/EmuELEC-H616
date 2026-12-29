#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Source changes for the SV6160 on the skw_sdio_lite platform layer."""
import re
import shutil
import sys
from pathlib import Path


def read(path):
    return path.read_text(encoding="utf-8", errors="surrogateescape")


def write(path, text):
    path.write_text(text, encoding="utf-8", errors="surrogateescape")


def sub(path, pattern, repl, count):
    new, n = re.subn(pattern, lambda m: m.expand(repl), read(path), flags=re.S)
    if n != count:
        sys.exit(f"{path.name}: {n} matches, expected {count}: {pattern[:70]}")
    write(path, new)


def lite(src):
    # The BT command and audio ports have pdev == NULL (only the data port owns
    # the platform device), so every HCI event of an SDIO v1 chip was dropped.
    # rx_submit is already checked by the enclosing condition.
    rx = src / "seekwaveplatform_lite/sdio/skw_sdio_rx.c"
    sub(rx, r"if \(header->len && port->pdev\)", "if (header->len)", 2)
    # A failed Bluetooth start must not crash the whole chip: Wi-Fi shares it.
    sub(src / "swtbt4l/skw_btdriver.c",
        r"        if\(skw_data\)\s*\{\s*skw_data->pdata->modem_assert\(\);\s*\}\n", "", 1)


def wifi(root, litesrc):
    drv = root / "drivers/net/wireless/ea6621q"
    # only the Wi-Fi module; platform and Bluetooth come from the lite stack
    for mk, target in ((drv / "Makefile", "skwifi/"),
                       (root / "Makefile", "drivers/net/wireless/ea6621q/")):
        write(mk, re.sub(r"(?m)^obj-.*\n?", "", read(mk)) + f"\nobj-m += {target}\n")
    shutil.copy(litesrc / "include/linux/platform_data/skw_platform_data.h",
                root / "include/linux/platform_data/skw_platform_data.h")

    hdr, core = drv / "skwifi/skw_core.h", drv / "skwifi/skw_core.c"
    for op in ("start", "stop"):
        sub(hdr, rf"return skw_{op}_wifi_service\(\);",
            f"return (skw_wifi_pdata && skw_wifi_pdata->service_{op}) ?\n"
            f"\t\tskw_wifi_pdata->service_{op}() : -ENODEV;", 1)
    sub(hdr, r"extern int skw_start_wifi_service\(void\);",
        "extern struct sv6160_platform_data *skw_wifi_pdata;", 1)
    sub(hdr, r"extern int skw_stop_wifi_service\(void\);\n", "", 1)

    # strncpy() is gone in Linux 7.4
    sub(drv / "skwifi/skw_vendor.c",
        r"strncpy\(version, SKW_VERSION, sizeof\(version\)\);",
        "strscpy(version, SKW_VERSION, sizeof(version));", 1)

    text = read(core)
    head ="static int skw_drv_probe(struct platform_device *pdev)\n{"
    idx = "\tint idx = atomic_inc_return(&skw_chip_idx);\n"
    steps = ("\tskw_wifi_enable();\n\n\tif (skw_sync_cmd_event_version(wiphy) ||\n"
             "\t    skw_sync_chip_info(wiphy, &chip))\n\t\tgoto core_deinit;\n")
    for part in (head, idx, steps):
        if text.count(part) != 1:
            sys.exit(f"skw_core.c: {text.count(part)} matches: {part[:60]!r}")
    text = text.replace(head, "struct sv6160_platform_data *skw_wifi_pdata;\n\n" + head)
    text = text.replace(idx, """\tint idx;

\tskw_wifi_pdata = dev_get_platdata(&pdev->dev);
\tif (skw_wifi_pdata && skw_wifi_pdata->service_ready &&
\t    !skw_wifi_pdata->service_ready())
\t\treturn -EPROBE_DEFER;

\tidx = atomic_inc_return(&skw_chip_idx);
""")
    # report the failing step instead of returning 0
    checks = "".join(f"""\tret = {call};
\tif (ret) {{
\t\tskw_err("{name} failed, ret: %d\\n", ret);
\t\tgoto core_deinit;
\t}}

""" for name, call in (("service start", "skw_wifi_enable()"),
                       ("version check", "skw_sync_cmd_event_version(wiphy)"),
                       ("chip info", "skw_sync_chip_info(wiphy, &chip)")))
    text = text.replace(steps, checks + '\tskw_info("calib file: %s\\n", skw->fw.calib_file);\n')
    write(core, text)

    # Linux 7.4: key callbacks take enum nl80211_key_type
    cfg = drv / "skwifi/skw_cfg80211.c"
    text = read(cfg)
    for name in ("get", "add", "del"):
        m = re.search(r"static int skw_wdev_%s_key\(.*?\n\}\n" % name, text, re.S)
        if not m:
            sys.exit(f"skw_wdev_{name}_key not found")
        body = m.group().replace("bool pairwise", "enum nl80211_key_type key_type")
        body = re.sub(r"\bpairwise\b", "key_type == NL80211_KEYTYPE_PAIRWISE", body)
        text = text[:m.start()] + body + text[m.end():]
    write(cfg, text)
    for f in sorted(drv.glob("skwifi/*.[ch]")):
        if re.search(r"skw_(start|stop)_wifi_service", read(f)):
            print("still uses the legacy service symbols:", f.name)


if __name__ == "__main__":
    {"lite": lite, "wifi": wifi}[sys.argv[1]](*map(Path, sys.argv[2:]))
