#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""
Turn the vendor (Android BSP) device tree of an Allwinner H616 box into a
U-Boot defconfig fragment with its DRAM and PMIC settings.

  adb root && adb pull /sys/firmware/fdt vendor.dtb        # read-only
  adb shell 'for r in /sys/class/regulator/regulator.*; do \
      echo "$(cat $r/name) $(cat $r/microvolts)"; done' > regulators.txt
  vendor-dram-to-uboot.py vendor.dtb [regulators.txt] > dram.config

regulators.txt is required when the PMIC is an AXP313/AXP1530, whose vendor
DT gives only rail ranges, not the voltages actually programmed.

Nothing is guessed: every value is copied from the vendor DT. If a required
value is missing the tool stops with an error naming it.
Pure Python, no dependencies (minimal FDT reader).
"""
import struct
import sys

FDT_MAGIC = 0xD00DFEED
FDT_BEGIN_NODE, FDT_END_NODE, FDT_PROP, FDT_NOP, FDT_END = 1, 2, 3, 4, 9


def parse_fdt(blob):
    (magic, totalsize, off_struct, off_strings, _off_rsv, _ver, _lcv,
     _boot_cpu, size_strings, size_struct) = struct.unpack_from(">10I", blob, 0)
    if magic != FDT_MAGIC:
        raise SystemExit("not a flattened device tree (bad magic)")
    if totalsize > len(blob):
        raise SystemExit("truncated device tree blob")
    strings = blob[off_strings:off_strings + size_strings]
    nodes = []          # list of (path, {prop: bytes})
    stack = []
    pos = off_struct
    end = off_struct + size_struct
    while pos < end:
        (tok,) = struct.unpack_from(">I", blob, pos)
        pos += 4
        if tok == FDT_BEGIN_NODE:
            nul = blob.index(b"\0", pos)
            name = blob[pos:nul].decode("ascii", "replace")
            pos = (nul + 4) & ~3
            path = "/" if not stack else (stack[-1][0].rstrip("/") + "/" + name)
            node = (path, {})
            stack.append(node)
            nodes.append(node)
        elif tok == FDT_END_NODE:
            stack.pop()
        elif tok == FDT_PROP:
            ln, nameoff = struct.unpack_from(">II", blob, pos)
            pos += 8
            val = blob[pos:pos + ln]
            pos = (pos + ln + 3) & ~3
            pname = strings[nameoff:strings.index(b"\0", nameoff)].decode()
            stack[-1][1][pname] = val
        elif tok == FDT_NOP:
            continue
        elif tok == FDT_END:
            break
        else:
            raise SystemExit("corrupt structure block (token %#x)" % tok)
    return nodes


def u32(val):
    if len(val) != 4:
        raise ValueError("expected one u32 cell, got %d bytes" % len(val))
    return struct.unpack(">I", val)[0]


def strlist(val):
    return [s.decode("ascii", "replace") for s in val.split(b"\0") if s]


# Newer sun50iw9 BSPs (Android 12+, kernel 5.4) no longer write named
# dram_* properties into /dram; boot0 copies its raw __dram_para_t instead,
# as dram_para[00] .. dram_para[31]. Field order of that struct (H616 libdram):
DRAM_PARA_ARRAY = [
    "dram_clk", "dram_type", "dram_dx_odt", "dram_dx_dri", "dram_ca_dri",
    "dram_odt_en", "dram_para1", "dram_para2",
    "dram_mr0", "dram_mr1", "dram_mr2", "dram_mr3", "dram_mr4", "dram_mr5",
    "dram_mr6", "dram_mr11", "dram_mr12", "dram_mr13", "dram_mr14",
    "dram_mr16", "dram_mr17", "dram_mr22",
    "dram_tpr0", "dram_tpr1", "dram_tpr2", "dram_tpr3", "dram_tpr6",
    "dram_tpr10", "dram_tpr11", "dram_tpr12", "dram_tpr13", "dram_tpr14",
]


def array_to_named(props):
    named = {}
    for i, name in enumerate(DRAM_PARA_ARRAY):
        key = "dram_para[%02d]" % i
        if key not in props:
            raise SystemExit("DRAM array incomplete: %s missing" % key)
        named[name] = props[key]
    if "dram_para[%02d]" % len(DRAM_PARA_ARRAY) in props:
        raise SystemExit("DRAM array longer than the known H616 layout; refusing to map it")
    return named


def find_dram_node(nodes):
    hits = [n for n in nodes if "dram_clk" in n[1] and "dram_type" in n[1]]
    if not hits:
        arr = [n for n in nodes if "dram_para[00]" in n[1]]
        if arr:
            if len(arr) > 1:
                sys.stderr.write("note: several DRAM nodes, using %s\n" % arr[0][0])
            return arr[0][0] + " (dram_para[] array)", array_to_named(arr[0][1])
        raise SystemExit("no node with dram_clk/dram_type or dram_para[] in this DT; "
                         "dump boot0 instead (see docs/H616-PORT.md)")
    if len(hits) > 1:
        sys.stderr.write("note: several DRAM nodes, using %s\n" % hits[0][0])
    return hits[0]


DRAM_TYPES = {
    3: "CONFIG_SUNXI_DRAM_H616_DDR3_1333=y",
    7: "CONFIG_SUNXI_DRAM_H616_LPDDR3=y",
    8: "CONFIG_SUNXI_DRAM_H616_LPDDR4=y",
}

# vendor property -> U-Boot Kconfig symbol (H616 DRAM driver)
DRAM_MAP = [
    ("dram_dx_odt", "CONFIG_DRAM_SUNXI_DX_ODT"),
    ("dram_dx_dri", "CONFIG_DRAM_SUNXI_DX_DRI"),
    ("dram_ca_dri", "CONFIG_DRAM_SUNXI_CA_DRI"),
    ("dram_odt_en", "CONFIG_DRAM_SUNXI_ODT_EN"),
    ("dram_tpr0", "CONFIG_DRAM_SUNXI_TPR0"),
    ("dram_tpr1", "CONFIG_DRAM_SUNXI_TPR1"),
    ("dram_tpr2", "CONFIG_DRAM_SUNXI_TPR2"),
    ("dram_tpr6", "CONFIG_DRAM_SUNXI_TPR6"),
    ("dram_tpr10", "CONFIG_DRAM_SUNXI_TPR10"),
    ("dram_tpr11", "CONFIG_DRAM_SUNXI_TPR11"),
    ("dram_tpr12", "CONFIG_DRAM_SUNXI_TPR12"),
]

PMIC_I2C_BLOCK = [
    "CONFIG_R_I2C_ENABLE=y",
    "CONFIG_SPL_I2C=y",
    "CONFIG_SPL_SYS_I2C_LEGACY=y",
    "CONFIG_SYS_I2C_MVTWSI=y",
    "CONFIG_SYS_I2C_SLAVE=0x7f",
    "CONFIG_SYS_I2C_SPEED=400000",
]


def read_regulators(fname):
    """'name microvolts' per line, as dumped on the running box with
    for r in /sys/class/regulator/regulator.*; do echo "$(cat $r/name) $(cat $r/microvolts)"; done"""
    regs = {}
    for line in open(fname, encoding="ascii", errors="replace"):
        parts = line.split()
        if len(parts) == 2 and parts[1].isdigit():
            regs[parts[0]] = int(parts[1])
    return regs


def opp_max_uv(nodes, hz):
    """Highest vendor CPU OPP voltage at `hz` over all speed bins."""
    best = None
    for path, props in nodes:
        if "opp-hz" not in props:
            continue
        val = props["opp-hz"]
        f = struct.unpack(">Q", val)[0] if len(val) == 8 else u32(val)
        if f != hz:
            continue
        for name, v in props.items():
            if name.startswith("opp-microvolt"):
                uv = struct.unpack(">I", v[:4])[0]
                best = uv if best is None else max(best, uv)
    return best


# U-Boot SPL runs the H616 CPUs at CONFIG_SYS_CLK_FREQ (1008 MHz) before Linux
SPL_CPU_HZ = 1008000000


def pmic_lines(nodes, regs):
    pmics = []
    for path, props in nodes:
        if "compatible" not in props:
            continue
        compat = " ".join(strlist(props["compatible"])).lower()
        for key in ("axp305", "axp806", "axp313", "axp1530", "axp707", "axp2202"):
            if key in compat:
                pmics.append((key, path, props))
                break
    if not pmics:
        return ["# PMIC: none found in the vendor DT (discrete regulators?)"]
    key, path, _ = pmics[0]
    out = ["# PMIC: %s at %s (from vendor DT)" % (key, path)]
    if key in ("axp305", "axp806"):
        out += PMIC_I2C_BLOCK + ["CONFIG_AXP305_POWER=y"]
    elif key in ("axp313", "axp1530"):
        # The vendor DT only lists each rail's *range* (min 0.5 V): never use
        # it as a voltage. Fixed rails come from the running box (sysfs dump);
        # the CPU rail from the vendor OPP table at the SPL CPU clock.
        if regs is None:
            raise SystemExit("AXP313/AXP1530: pass the regulator dump of the running box "
                             "as 2nd argument (see read_regulators())")

        def rail(name):
            for k, v in regs.items():
                if k.endswith("-" + name):
                    return v
            raise SystemExit("AXP313/AXP1530: rail %s missing in the regulator dump" % name)
        dcdc1, dcdc3 = rail("dcdc1"), rail("dcdc3")
        dcdc2 = opp_max_uv(nodes, SPL_CPU_HZ)
        if dcdc2 is None:
            raise SystemExit("no vendor CPU OPP at %d Hz for the SPL CPU voltage" % SPL_CPU_HZ)
        out += PMIC_I2C_BLOCK + [
            "CONFIG_AXP313_POWER=y",
            "# dcdc3 (VCC-DRAM) %d uV: measured on the box. dcdc1 (VDD-SYS/GPU, %d uV)"
            " has no U-Boot symbol for the AXP313 and is left at its power-on value" % (dcdc3, dcdc1),
            "# dcdc2 (VDD-CPU): highest vendor OPP voltage at %d MHz over all bins" % (SPL_CPU_HZ // 1000000),
            "CONFIG_AXP_DCDC2_VOLT=%d" % (dcdc2 // 1000),
            "CONFIG_AXP_DCDC3_VOLT=%d" % (dcdc3 // 1000)]
    else:
        raise SystemExit("PMIC %s has no SPL support in U-Boot; needs manual work" % key)
    return out


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    nodes = parse_fdt(open(sys.argv[1], "rb").read())
    regs = read_regulators(sys.argv[2]) if len(sys.argv) == 3 else None
    path, props = find_dram_node(nodes)

    dtype = u32(props["dram_type"])
    if dtype not in DRAM_TYPES:
        raise SystemExit("dram_type %d is not supported by the U-Boot H616 driver" % dtype)
    clk = u32(props["dram_clk"])
    if clk % 24 and clk % 12:
        sys.stderr.write("warning: dram_clk %d MHz is not a PLL multiple\n" % clk)

    out = ["# Generated by vendor-dram-to-uboot.py from %s" % sys.argv[1],
           "# DRAM node: %s" % path,
           DRAM_TYPES[dtype],
           "CONFIG_DRAM_CLK=%d" % clk]
    missing = []
    for vprop, sym in DRAM_MAP:
        if vprop in props:
            out.append("%s=%#x" % (sym, u32(props[vprop])))
        else:
            missing.append(vprop)
    hard = [m for m in missing if m in ("dram_dx_odt", "dram_dx_dri", "dram_ca_dri",
                                       "dram_tpr10", "dram_tpr11", "dram_tpr12")]
    if hard:
        raise SystemExit("required DRAM values missing in %s: %s" % (path, ", ".join(hard)))
    for m in missing:
        out.append("# %s not in vendor DT, U-Boot default kept" % m)
    out += pmic_lines(nodes, regs)
    print("\n".join(out))


if __name__ == "__main__":
    main()
