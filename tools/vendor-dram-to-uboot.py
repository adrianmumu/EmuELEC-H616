#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""
Turn the vendor (Android BSP) device tree of an Allwinner H616 box into a
U-Boot defconfig fragment with its DRAM and PMIC settings.

  adb pull /sys/firmware/fdt vendor.dtb        # read-only, on the box
  vendor-dram-to-uboot.py vendor.dtb > dram.config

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


def find_dram_node(nodes):
    hits = [n for n in nodes if "dram_clk" in n[1] and "dram_type" in n[1]]
    if not hits:
        raise SystemExit("no node with dram_clk/dram_type in this DT; "
                         "dump boot0 instead (see docs/DEVICE-TREE.md)")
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


def pmic_lines(nodes):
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
        # DRAM rail voltage differs per board: take it from the vendor DT
        uv = None
        for p, props in nodes:
            if p.startswith(path) and p.rsplit("/", 1)[-1] in ("dcdc3", "dcdc-3"):
                for prop in ("regulator-min-microvolt", "regulator-max-microvolt"):
                    if prop in props:
                        uv = u32(props[prop])
                        break
        if uv is None:
            raise SystemExit("AXP313: DRAM rail (dcdc3) voltage not found in the vendor DT")
        out += PMIC_I2C_BLOCK + ["CONFIG_AXP313_POWER=y",
                                 "CONFIG_AXP_DCDC3_VOLT=%d" % (uv // 1000)]
    else:
        raise SystemExit("PMIC %s has no SPL support in U-Boot; needs manual work" % key)
    return out


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    nodes = parse_fdt(open(sys.argv[1], "rb").read())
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
    out += pmic_lines(nodes)
    print("\n".join(out))


if __name__ == "__main__":
    main()
