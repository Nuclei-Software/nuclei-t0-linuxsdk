#!/bin/sh
# NOR Flash read/write test script (based on mtd_debug)
#
# Usage:
#   sh norflash_rw_test.sh [mtd_device|auto] [offset] [size]
#
# Examples:
#   sh norflash_rw_test.sh                    # auto-detect NOR MTD, offset 0x800000, size 0x100000
#   sh norflash_rw_test.sh auto 0x800000 4096
#   sh norflash_rw_test.sh /dev/mtd0 0x800000 0x100000
#
# Auto-detection: scan /sys/class/mtd/*/type and pick devices whose type is
# "nor". If several NOR devices exist, prefer a device whose name contains
# nor/flash/spi/sfc, then the largest one that can hold offset+size.
# Fallback: parse /proc/mtd and match the device name by those keywords.

MTD_ARG=${1:-auto}
OFFSET=${2:-0x800000}
SIZE=${3:-0x100000}

OFFSET_DEC=$((OFFSET))
SIZE_DEC=$((SIZE))

TMP_SRC=/tmp/nor_test_src.bin
TMP_DST=/tmp/nor_test_rd.bin
TMP_ZERO=/tmp/nor_test_erase_chk.bin

fail() {
    echo "[FAIL] $1"
    exit 1
}

pass() {
    echo "[PASS] $1"
}

# Print the /dev/mtdX path of the detected NOR MTD device on stdout
# (diagnostic messages go to stderr)
detect_nor_mtd() {
    END=$((OFFSET_DEC + SIZE_DEC))
    best_dev=""
    best_prio=-1
    best_size=-1

    if [ -d /sys/class/mtd ]; then
        for sysdir in /sys/class/mtd/mtd*; do
            [ -d "$sysdir" ] || continue
            devname=$(basename "$sysdir")
            type=$(cat "$sysdir/type" 2>/dev/null)
            pname=$(cat "$sysdir/name" 2>/dev/null)
            psize=$(cat "$sysdir/size" 2>/dev/null)
            [ -n "$psize" ] || continue
            echo "[INFO] MTD /dev/$devname: name=\"$pname\" size=$psize type=$type" >&2
            [ "$type" = "nor" ] || continue

            if [ "$psize" -lt "$END" ]; then
                echo "[INFO]   skipped: size < offset+size ($END)" >&2
                continue
            fi

            prio=0
            case "$(echo "$pname" | tr 'A-Z' 'a-z')" in
                *nor*|*flash*|*spi*|*sfc*) prio=1 ;;
            esac

            if [ "$prio" -gt "$best_prio" ] || \
               { [ "$prio" -eq "$best_prio" ] && [ "$psize" -gt "$best_size" ]; }; then
                best_prio=$prio
                best_size=$psize
                best_dev="/dev/$devname"
            fi
        done
    fi

    if [ -z "$best_dev" ] && [ -r /proc/mtd ]; then
        echo "[INFO] No NOR device found via sysfs, falling back to /proc/mtd" >&2
        while read -r dev size_hex rest; do
            case "$dev" in
                mtd*:) ;;
                *) continue ;;
            esac
            devname=${dev%:}
            psize=$((0x$size_hex))
            pname=$(echo "$rest" | tr -d '"')
            case "$(echo "$pname" | tr 'A-Z' 'a-z')" in
                *nor*|*flash*|*spi*|*sfc*) prio=1 ;;
                *) prio=0 ;;
            esac
            echo "[INFO] MTD /dev/$devname: name=\"$pname\" size=$psize" >&2
            [ "$prio" -eq 1 ] || continue
            if [ "$psize" -lt "$END" ]; then
                echo "[INFO]   skipped: size < offset+size ($END)" >&2
                continue
            fi
            if [ "$psize" -gt "$best_size" ]; then
                best_size=$psize
                best_dev="/dev/$devname"
            fi
        done < /proc/mtd
    fi

    [ -n "$best_dev" ] && echo "$best_dev"
}

echo "=========================================="
echo " NOR Flash Read/Write Test"
echo "=========================================="

if [ -z "$MTD_ARG" ] || [ "$MTD_ARG" = "auto" ]; then
    echo ">>> Auto-detecting NOR flash MTD device..."
    MTD_DEV=$(detect_nor_mtd)
    [ -n "$MTD_DEV" ] || fail "No suitable NOR flash MTD device found (check 'cat /proc/mtd' and 'ls /sys/class/mtd')"
    echo ">>> Selected: $MTD_DEV"
else
    MTD_DEV=$MTD_ARG
fi

echo "Device : $MTD_DEV"
echo "Offset : $OFFSET ($OFFSET_DEC bytes)"
echo "Size   : $SIZE ($SIZE_DEC bytes)"
echo "------------------------------------------"

# 1. Environment check
[ -e "$MTD_DEV" ]      || fail "MTD device not found: $MTD_DEV (check 'cat /proc/mtd' first)"
command -v mtd_debug >/dev/null 2>&1 || fail "mtd_debug not found"
command -v dd >/dev/null 2>&1        || fail "dd not found"

# 2. Check whether the test range exceeds the partition size
if [ -r /proc/mtd ]; then
    DEV_NAME=$(basename "$MTD_DEV")
    PART_SIZE_HEX=$(awk -v d="$DEV_NAME" '$1 ~ "^"d":" {print $2; exit}' /proc/mtd)
    if [ -n "$PART_SIZE_HEX" ]; then
        PART_SIZE=$((0x$PART_SIZE_HEX))
        END=$((OFFSET_DEC + SIZE_DEC))
        echo "Partition size: 0x$PART_SIZE_HEX ($PART_SIZE bytes)"
        [ "$END" -le "$PART_SIZE" ] || fail "Test range exceeds partition size (offset+size=$END > partition=$PART_SIZE)"
    else
        echo "[WARN] $DEV_NAME not found in /proc/mtd, skip partition range check"
    fi
fi

# 3. Erase test
echo ""
echo ">>> [1/4] Erase test (mtd_debug erase)..."
mtd_debug erase "$MTD_DEV" "$OFFSET" "$SIZE" >/dev/null 2>&1 || fail "Erase failed"
mtd_debug read "$MTD_DEV" "$OFFSET" "$SIZE" "$TMP_ZERO" >/dev/null 2>&1 || fail "Read after erase failed"
# Count non-0xFF bytes
NON_FF=$(od -An -tx1 -v "$TMP_ZERO" | tr ' ' '\n' | grep -v '^$' | grep -vc '^ff$')
[ "$NON_FF" = "0" ] || fail "Found $NON_FF non-0xFF bytes after erase"
pass "Data after erase is all 0xFF"

# 4. Generate random data and write
echo ""
echo ">>> [2/4] Write test (mtd_debug write)..."
dd if=/dev/urandom of="$TMP_SRC" bs="$SIZE_DEC" count=1 2>/dev/null || fail "Failed to generate test data"
mtd_debug write "$MTD_DEV" "$OFFSET" "$SIZE" "$TMP_SRC" >/dev/null 2>&1 || fail "Write failed"
pass "Write done ($SIZE_DEC bytes)"

# 5. Read back
echo ""
echo ">>> [3/4] Read test (mtd_debug read)..."
mtd_debug read "$MTD_DEV" "$OFFSET" "$SIZE" "$TMP_DST" >/dev/null 2>&1 || fail "Read failed"
pass "Read done ($SIZE_DEC bytes)"

# 6. Compare data
echo ""
echo ">>> [4/4] Verify data (cmp + md5sum)..."
if cmp -s "$TMP_SRC" "$TMP_DST"; then
    SRC_MD5=$(md5sum "$TMP_SRC" 2>/dev/null | awk '{print $1}')
    DST_MD5=$(md5sum "$TMP_DST" 2>/dev/null | awk '{print $1}')
    echo "Write MD5: ${SRC_MD5:-N/A}"
    echo "Read  MD5: ${DST_MD5:-N/A}"
    pass "Read and write data match, NOR Flash R/W works"
else
    echo "First difference:"
    cmp "$TMP_SRC" "$TMP_DST" 2>&1 | head -3
    fail "Read and write data mismatch"
fi

rm -f "$TMP_SRC" "$TMP_DST" "$TMP_ZERO"
echo "=========================================="
echo " Test finished: PASS"
echo "=========================================="
exit 0
