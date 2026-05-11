#!/bin/bash
# Round 6: IO Interface Performance Testing
# Tests USB3.0, Ethernet, and other IO interfaces
#
# Usage: ./run_round6_io.sh

RESULT_DIR="$(dirname "$0")/../results/phase_io"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/io_performance_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== IO Interface Performance Testing ==="
log "Date: $(date)"
log "Host: $(hostname)"
log ""

# System IO inventory
log "--- IO Inventory ---"
log "USB devices:"
lsusb 2>/dev/null | tee -a "$LOG" || log "  lsusb not available"
log ""

log "Network interfaces:"
ip link show 2>/dev/null | tee -a "$LOG" || ifconfig -a 2>/dev/null | tee -a "$LOG" || log "  No network tool available"
log ""

log "PCIe devices:"
lspci 2>/dev/null | tee -a "$LOG" || log "  lspci not available"
log ""

log "Block devices:"
lsblk 2>/dev/null | tee -a "$LOG" || log "  lsblk not available"
log ""

# Test 1: Ethernet Performance (if iperf3 server available)
log "=== Test 1: Ethernet Throughput ==="
log "Checking for network connectivity..."

if command -v iperf3 &>/dev/null; then
    # Check if we have an IP address
    IP_ADDR=$(ip addr show | grep 'inet ' | grep -v '127.0.0.1' | head -1 | awk '{print $2}' | cut -d'/' -f1)
    if [ -n "$IP_ADDR" ]; then
        log "Local IP: $IP_ADDR"
        log ""
        log "To test external iperf3 server, run:"
        log "  iperf3 -c <server_ip> -t 30"
        log ""
        
        # Loopback test (already done in network phase, but brief check here)
        log "Loopback quick check:"
        timeout 10 iperf3 -c 127.0.0.1 -t 5 2>&1 | tee -a "$LOG" || log "  iperf3 server not running locally"
    else
        log "No network interface with IP found"
    fi
else
    log "iperf3 not installed"
fi
log ""

# Test 2: USB Storage Performance (if USB drive detected)
log "=== Test 2: USB Storage Performance ==="
log "Scanning for USB mass storage devices..."

USB_DEVICES=$(lsblk -d -o NAME,TRAN,TYPE,SIZE | grep -E "usb|usb-storage" | awk '{print $1}' || true)
if [ -n "$USB_DEVICES" ]; then
    for dev in $USB_DEVICES; do
        log "Found USB device: /dev/$dev"
        MOUNT_POINT=$(findmnt -n -o TARGET "/dev/$dev" 2>/dev/null || true)
        if [ -n "$MOUNT_POINT" ]; then
            log "  Mounted at: $MOUNT_POINT"
            log "  Testing sequential write..."
            dd if=/dev/zero of="$MOUNT_POINT/test_write_$$" bs=1M count=100 oflag=direct 2>&1 | tail -3 | tee -a "$LOG"
            rm -f "$MOUNT_POINT/test_write_$$"
            
            log "  Testing sequential read..."
            dd if="$MOUNT_POINT" of=/dev/null bs=1M count=100 iflag=direct 2>&1 | tail -3 | tee -a "$LOG"
        fi
    done
else
    log "No USB storage devices detected"
    log "To test, mount a USB drive and re-run this script"
fi
log ""

# Test 3: SD Card Performance (if present)
log "=== Test 3: SD/eMMC Performance ==="
log "Testing boot/storage device..."

ROOT_DEV=$(findmnt -n -o SOURCE / 2>/dev/null | head -1)
if [ -n "$ROOT_DEV" ]; then
    log "Root filesystem on: $ROOT_DEV"
    
    # Get device name
    DEV_NAME=$(echo "$ROOT_DEV" | sed 's/[0-9]*$//' | sed 's/^\/dev\///')
    
    log "Device info:"
    cat "/sys/class/block/$DEV_NAME/device/model" 2>/dev/null | tee -a "$LOG" || true
    cat "/sys/class/block/$DEV_NAME/device/vendor" 2>/dev/null | tee -a "$LOG" || true
    
    log ""
    log "Fio random read test (30s):"
    if command -v fio &>/dev/null; then
        fio --name=randread --ioengine=libaio --iodepth=32 --rw=randread \
            --bs=4k --direct=1 --size=256M --numjobs=4 --runtime=30 \
            --group_reporting --directory=/tmp 2>&1 | tee -a "$LOG"
    else
        log "fio not installed, using dd fallback"
        dd if=/dev/zero of=/tmp/fio_test_$$ bs=1M count=256 conv=fsync 2>&1 | tail -3 | tee -a "$LOG"
        rm -f /tmp/fio_test_$$
    fi
else
    log "Cannot determine root device"
fi
log ""

# Test 4: Network latency (ping test)
log "=== Test 4: Network Latency ==="
log "Testing to common targets..."

# Local gateway
GATEWAY=$(ip route | grep default | head -1 | awk '{print $3}')
if [ -n "$GATEWAY" ]; then
    log "Gateway ($GATEWAY):"
    ping -c 10 -i 0.2 "$GATEWAY" 2>&1 | tail -3 | tee -a "$LOG"
    log ""
fi

# DNS servers
log "DNS (8.8.8.8):"
ping -c 5 -i 0.2 8.8.8.8 2>&1 | tail -3 | tee -a "$LOG" || log "  No internet connectivity"
log ""

# Test 5: IO scheduler and settings
log "=== Test 5: IO Scheduler Settings ==="
for dev in /sys/class/block/sd* /sys/class/block/mmc* /sys/class/block/nvme* 2>/dev/null; do
    if [ -d "$dev" ]; then
        DEV=$(basename "$dev")
        log "Device: $DEV"
        cat "$dev/queue/scheduler" 2>/dev/null | tee -a "$LOG" || true
        cat "$dev/queue/read_ahead_kb" 2>/dev/null | tee -a "$LOG" || true
        cat "$dev/queue/nr_requests" 2>/dev/null | tee -a "$LOG" || true
        log ""
    fi
done

log "=== IO Interface Testing Complete ==="
log "Results: $LOG"
