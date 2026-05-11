#!/bin/bash
# Round 6: Container and Virtualization Performance
# Tests Docker and KVM virtualization overhead
#
# Usage: ./run_round6_container.sh

RESULT_DIR="$(dirname "$0")/../results/phase_container"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/container_virt_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Container and Virtualization Testing ==="
log "Date: $(date)"
log "Host: $(hostname)"
log ""

# Check virtualization support
log "--- Virtualization Support ---"
log "KVM availability:"
if [ -e /dev/kvm ]; then
    log "  /dev/kvm: EXISTS"
    ls -la /dev/kvm | tee -a "$LOG"
    
    # Check KVM capabilities
    if [ -r /dev/kvm ]; then
        log "  KVM is readable"
    else
        log "  KVM not readable (permission issue)"
    fi
else
    log "  /dev/kvm: NOT FOUND"
fi

log ""
log "KVM modules:"
lsmod | grep -i kvm | tee -a "$LOG" || log "  No KVM modules loaded"
log ""

# Check for virtualization extensions in cpuinfo
log "CPU virtualization features:"
grep -E "(hypervisor|vmx|svm|kvm)" /proc/cpuinfo | head -3 | tee -a "$LOG" || log "  No hypervisor flags found"
log ""

# Docker check
log "--- Docker Container Support ---"
if command -v docker &>/dev/null; then
    log "Docker version:"
    docker --version | tee -a "$LOG"
    
    log ""
    log "Docker info:"
    docker info 2>&1 | head -20 | tee -a "$LOG"
    
    # Test container startup time
    log ""
    log "Container startup time test:"
    if docker pull hello-world:latest > /dev/null 2>&1; then
        for i in 1 2 3; do
            start=$(date +%s%N)
            docker run --rm hello-world > /dev/null 2>&1
            end=$(date +%s%N)
            elapsed=$(( (end - start) / 1000000 ))  # Convert to ms
            log "  Run $i: ${elapsed}ms"
        done
    else
        log "  Cannot pull hello-world image"
    fi
    
    # Container CPU performance test
    log ""
    log "Container CPU performance (sysbench):"
    if docker run --rm alpine:latest sh -c 'which sysbench' > /dev/null 2>&1; then
        docker run --rm alpine:latest sysbench cpu --cpu-max-prime=20000 run 2>&1 | tail -10 | tee -a "$LOG"
    else
        log "  sysbench not available in alpine image"
        log "  Run 'docker run --rm alpine sh -c \"apk add sysbench && sysbench cpu --cpu-max-prime=20000 run\"' manually"
    fi
else
    log "Docker not installed"
    log "To install: apt install docker.io"
fi
log ""

# Podman check
log "--- Podman Support ---"
if command -v podman &>/dev/null; then
    podman --version | tee -a "$LOG"
else
    log "Podman not installed"
fi
log ""

# KVM/QEMU test
log "--- KVM Virtual Machine Test ---"
if command -v qemu-system-riscv64 &>/dev/null; then
    log "QEMU version:"
    qemu-system-riscv64 --version | head -1 | tee -a "$LOG"
    
    log ""
    log "QEMU supported machines:"
    qemu-system-riscv64 -machine help 2>&1 | head -10 | tee -a "$LOG"
    
    log ""
    log "KVM acceleration test:"
    # Try to start QEMU with KVM (briefly, to test initialization)
    timeout 5 qemu-system-riscv64 \
        -machine virt,accel=kvm \
        -cpu host \
        -m 256M \
        -nographic \
        -no-reboot \
        2>&1 | head -20 | tee -a "$LOG" || log "  KVM test completed or timed out"
    
    log ""
    log "To run a full VM, you need:"
    log "  1. A RISC-V Linux kernel image (Image or vmlinux)"
    log "  2. A root filesystem (rootfs.ext4) or initrd"
    log "  3. Run: qemu-system-riscv64 -machine virt,accel=kvm -cpu host -m 1G -kernel Image -append 'root=/dev/vda rw' -drive file=rootfs.ext4,format=raw,id=hd0 -device virtio-blk-device,drive=hd0"
else
    log "qemu-system-riscv64 not installed"
    log "To install: apt install qemu-system-misc"
fi
log ""

# cgroups info
log "--- Control Groups (cgroups) ---"
log "Cgroup version:"
if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
    log "  cgroup v2 detected"
    log "  Available controllers:"
    cat /sys/fs/cgroup/cgroup.controllers | tee -a "$LOG"
else
    log "  cgroup v1 or hybrid"
    ls /sys/fs/cgroup/ | tee -a "$LOG"
fi

log ""
log "Current process cgroup:"
cat /proc/self/cgroup | tee -a "$LOG"
log ""

# Namespaces
log "--- Namespaces ---"
log "Available namespaces:"
ls /proc/self/ns/ | tee -a "$LOG"
log ""

# Performance comparison: native vs container
log "--- Performance: Native vs Container ---"
log "Native sysbench CPU:"
taskset -c 0 sysbench cpu --cpu-max-prime=50000 --time=10 run 2>&1 | grep "events per second" | tee -a "$LOG"

if command -v docker &>/dev/null; then
    log ""
    log "Container sysbench CPU (if available):"
    docker run --rm --cpus="1.0" alpine:latest sh -c '
        apk add sysbench > /dev/null 2>&1 && \
        sysbench cpu --cpu-max-prime=50000 --time=10 run 2>&1 | grep "events per second"
    ' | tee -a "$LOG" || log "  Could not run container test"
fi

log ""
log "=== Container and Virtualization Testing Complete ==="
log "Results: $LOG"
log ""
log "Next steps for full virtualization testing:"
log "1. Build or download RISC-V VM image"
log "2. Test KVM boot with: qemu-system-riscv64 -machine virt,accel=kvm ..."
log "3. Compare VM performance vs native"
