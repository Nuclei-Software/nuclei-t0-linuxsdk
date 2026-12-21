#!/bin/sh
# DMA mem2mem (memcpy) test script (based on the kernel dmatest module)
#
# Usage:
#   sh dma_mem2mem_test.sh [iterations] [buf_size] [threads_per_chan] [channel]
#
# Examples:
#   sh dma_mem2mem_test.sh                      # default: 100 iterations, 4096 bytes, 1 thread per channel
#   sh dma_mem2mem_test.sh 500 16384 2
#   sh dma_mem2mem_test.sh 100 4096 1 dma0chan0

ITERATIONS=${1:-100}
BUF_SIZE=${2:-4096}
THREADS=${3:-1}
CHANNEL=${4:-}

# Max seconds to wait for all dmatest threads to finish
# (threads that hit a DMA timeout keep retrying until iterations end,
# so this may need to be large; default 600s)
WAIT_TIMEOUT=${WAIT_TIMEOUT:-600}

# Optional: dmatest per-transfer timeout in ms (sets the 'timeout' param)
DMATEST_TIMEOUT=${DMATEST_TIMEOUT:-}

DMATEST_DIR=/sys/module/dmatest/parameters
DMATEST_MOD=/sys/module/dmatest

PRINTK_ORIG=""
VERBOSE_ORIG=""

restore_printk() {
    if [ -n "$PRINTK_ORIG" ]; then
        echo "$PRINTK_ORIG" > /proc/sys/kernel/printk 2>/dev/null
        PRINTK_ORIG=""
    fi
}

restore_verbose() {
    if [ -n "$VERBOSE_ORIG" ] && [ -f "$DMATEST_DIR/verbose" ]; then
        echo "$VERBOSE_ORIG" > "$DMATEST_DIR/verbose" 2>/dev/null
        VERBOSE_ORIG=""
    fi
}

fail() {
    restore_printk
    restore_verbose
    echo "[FAIL] $1"
    exit 1
}

pass() {
    echo "[PASS] $1"
}

stop_test() {
    # Writing 0 to 'run' stops dmatest threads (dmatest_run_set -> stop_threaded_test)
    echo 0 > "$DMATEST_DIR/run" 2>/dev/null
}

trap 'stop_test; restore_printk; restore_verbose; echo ""; echo "[INFO] Interrupted, dmatest stopped"; exit 130' INT TERM

echo "=========================================="
echo " DMA mem2mem (dmatest) Test"
echo "=========================================="
echo "iterations       : $ITERATIONS"
echo "buf_size         : $BUF_SIZE"
echo "threads_per_chan : $THREADS"
echo "channel          : ${CHANNEL:-<all>}"
echo "------------------------------------------"

# 1. Check/load the dmatest module
if [ ! -d "$DMATEST_MOD" ]; then
    echo ">>> Loading dmatest module..."
    modprobe dmatest 2>/dev/null || \
        insmod /lib/modules/$(uname -r)/kernel/drivers/dma/dmatest.ko 2>/dev/null || \
        fail "Failed to load dmatest module (make sure CONFIG_DMATEST is enabled)"
fi
[ -d "$DMATEST_DIR" ] || fail "$DMATEST_DIR not found"

# 2. Configure parameters
echo ">>> Configuring parameters..."
echo "$ITERATIONS" > "$DMATEST_DIR/iterations" || fail "Failed to set iterations"
# Kernel >= 6.x uses test_buf_size, older kernels use buf_size
if [ -f "$DMATEST_DIR/test_buf_size" ]; then
    echo "$BUF_SIZE" > "$DMATEST_DIR/test_buf_size" || fail "Failed to set test_buf_size"
elif [ -f "$DMATEST_DIR/buf_size" ]; then
    echo "$BUF_SIZE" > "$DMATEST_DIR/buf_size" || fail "Failed to set buf_size"
else
    fail "Neither test_buf_size nor buf_size found in $DMATEST_DIR"
fi
echo "$THREADS"    > "$DMATEST_DIR/threads_per_chan" || fail "Failed to set threads_per_chan"

if [ -n "$CHANNEL" ] && [ -f "$DMATEST_DIR/channel" ]; then
    echo "$CHANNEL" > "$DMATEST_DIR/channel" || fail "Failed to set channel"
elif [ -f "$DMATEST_DIR/channel" ]; then
    echo "" > "$DMATEST_DIR/channel" 2>/dev/null
fi

if [ -n "$DMATEST_TIMEOUT" ] && [ -f "$DMATEST_DIR/timeout" ]; then
    echo "$DMATEST_TIMEOUT" > "$DMATEST_DIR/timeout" || fail "Failed to set timeout"
fi

# Disable verbose "test passed" messages so the small kernel ring buffer does
# not overflow during fast tests (original value is restored at exit)
if [ -f "$DMATEST_DIR/verbose" ]; then
    VERBOSE_ORIG=$(cat "$DMATEST_DIR/verbose" 2>/dev/null)
    echo 0 > "$DMATEST_DIR/verbose" 2>/dev/null
fi

# 3. Start the test
echo ""
echo ">>> Starting test (run=1)..."
# Only log lines produced by this run should be parsed.
# Preferred: clear the ring buffer and consume it incrementally with
# 'dmesg -c' (avoids losing lines when the ring buffer wraps).
# Fallback: remember the current dmesg line count.
DMESG_BASE=$(dmesg | wc -l)
DMESG_BASE=$((DMESG_BASE + 0))
DMESG_CLEAR=0
if dmesg -c >/dev/null 2>&1; then
    DMESG_CLEAR=1
fi
LOG=""

# Silence kernel console messages during the test (dmesg still records them)
if [ -w /proc/sys/kernel/printk ]; then
    PRINTK_ORIG=$(cat /proc/sys/kernel/printk)
    echo "1 4 1 7" > /proc/sys/kernel/printk 2>/dev/null
fi

echo 1 > "$DMATEST_DIR/run" || fail "Failed to start dmatest (no available DMA channel?)"

# Fallback helper: dmesg lines produced after the test started
# (pure shell line filter: avoids awk/tail portability issues on busybox)
get_run_log() {
    n=0
    dmesg | while IFS= read -r line; do
        n=$((n + 1))
        [ "$n" -gt "$DMESG_BASE" ] || continue
        case "$line" in
            *dmatest*|*nuclei-dmac*) printf '%s\n' "$line" ;;
        esac
    done
}

# Collect all dmatest / driver log lines of this run into $LOG
read_new_log() {
    if [ "$DMESG_CLEAR" = "1" ]; then
        NEW=$(dmesg -c 2>/dev/null | grep -iE "dmatest|nuclei-dmac")
        if [ -n "$NEW" ]; then
            if [ -n "$LOG" ]; then
                LOG="$LOG
$NEW"
            else
                LOG=$NEW
            fi
        fi
    else
        LOG=$(get_run_log)
    fi
}

# Parse thread status from $LOG into STARTED / DONE / SUMMARY_FAILS
count_threads() {
    STARTED=0
    DONE=0
    SUMMARY_TESTS=0
    SUMMARY_FAILS=0
    while IFS= read -r line; do
        case "$line" in
            *"dmatest: Started "*)
                num=${line#*dmatest: Started }
                num=${num%% *}
                STARTED=$((STARTED + ${num:-0}))
                ;;
        esac
        case "$line" in
            *": summary "*)
                DONE=$((DONE + 1))
                rest=${line#*: summary }
                tests=${rest%% *}
                case "$tests" in
                    ''|*[!0-9]*) tests=0 ;;
                esac
                SUMMARY_TESTS=$((SUMMARY_TESTS + tests))
                rest=${rest#*tests, }
                fails=${rest%% *}
                case "$fails" in
                    ''|*[!0-9]*) fails=0 ;;
                esac
                SUMMARY_FAILS=$((SUMMARY_FAILS + fails))
                ;;
        esac
    done <<EOF
$LOG
EOF
}

# 4. Wait for all started threads to print their summary line, or stop early
# on the first failure/timeout
# (note: reading 'run' returns Y/N, not 1/0, so it cannot be used as a busy flag)
echo ">>> Waiting for test to finish (timeout ${WAIT_TIMEOUT}s)..."
ELAPSED=0
STARTED=0
DONE=0
while :; do
    read_new_log
    count_threads
    if [ "$DONE" -gt 0 ] && [ "$DONE" -ge "$STARTED" ]; then
        break
    fi
    # Any failed/timed-out transfer: stop at once instead of waiting for all iterations
    if echo "$LOG" | grep -qE "test failed|test timed out|completion .* status|submit error"; then
        echo "[INFO] Failure/timeout detected, stopping dmatest early..."
        stop_test
        sleep 1
        break
    fi
    if [ "$ELAPSED" -ge "$WAIT_TIMEOUT" ]; then
        echo "[WARN] Timeout after ${WAIT_TIMEOUT}s: only $DONE/$STARTED threads finished, stopping dmatest..."
        stop_test
        sleep 1
        break
    fi
    if [ "$ELAPSED" -gt 0 ] && [ $((ELAPSED % 10)) -eq 0 ]; then
        echo "[INFO] Waiting... $DONE/$STARTED threads finished (${ELAPSED}s)"
    fi
    sleep 1
    ELAPSED=$((ELAPSED + 1))
done
restore_printk
restore_verbose
echo "Test duration: about ${ELAPSED}s (threads finished: $DONE/$STARTED)"

# 5. Check results
echo ""
echo ">>> Checking kernel log..."
read_new_log
count_threads
SUMMARY_LINES=$(echo "$LOG" | grep "summary")
FAIL_CNT=$(echo "$LOG" | grep -c "test failed")
TO_CNT=$(echo "$LOG" | grep -c "test timed out")

echo "--- per-channel summary ---"
echo "$SUMMARY_LINES"
echo "--- failed / timed out results (first 20) ---"
echo "$LOG" | grep -E "test failed|test timed out" | head -20
DMAC_LINES=$(echo "$LOG" | grep -iE "nuclei-dmac")
if [ -n "$DMAC_LINES" ]; then
    echo "--- driver messages ---"
    echo "$DMAC_LINES"
fi
echo "------------------------------------------"
echo "Summary tests  : $SUMMARY_TESTS"
echo "Failed results : $FAIL_CNT"
echo "Timed out      : $TO_CNT"
echo "Summary fails  : $SUMMARY_FAILS"
echo "Threads done   : $DONE/$STARTED"

if [ "$STARTED" = "0" ] && [ "$DONE" = "0" ]; then
    fail "No dmatest threads started, please check the DMA controller/channels"
fi
if [ "$FAIL_CNT" != "0" ] || [ "$TO_CNT" != "0" ] || [ "$SUMMARY_FAILS" != "0" ]; then
    fail "dmatest reported failures/timeouts, check the log above"
fi
if [ "$STARTED" -gt 0 ] && [ "$DONE" -lt "$STARTED" ]; then
    fail "Not all dmatest threads finished (test may still be running in background)"
fi
if [ "$SUMMARY_TESTS" = "0" ]; then
    fail "No dmatest summary found, please check the DMA driver/channels"
fi
pass "DMA mem2mem test passed"

echo "=========================================="
echo " Test finished: PASS"
echo "=========================================="
exit 0
