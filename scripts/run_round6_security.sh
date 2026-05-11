#!/bin/bash
# Round 6: Security Features Testing
# Tests RISC-V security extensions: PMP, smepmp, etc.
#
# Usage: ./run_round6_security.sh

RESULT_DIR="$(dirname "$0")/../results/phase_security"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/security_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Security Features Testing ==="
log "Date: $(date)"
log "Host: $(hostname)"
log "Kernel: $(uname -r)"
log ""

# Check ISA for security extensions
log "--- ISA Security Extensions ---"
CPU_ISA=$(cat /proc/cpuinfo | grep isa | head -1 | cut -d: -f2 | tr -d ' ')
log "ISA string: $CPU_ISA"

# Check for relevant extensions
for ext in smepmp sspm svinval svpbmt svnapot svpbmt svinval; do
    if echo "$CPU_ISA" | grep -q "$ext"; then
        log "  $ext: present"
    else
        log "  $ext: not detected"
    fi
done
log ""

# PMP (Physical Memory Protection) info
log "--- PMP Configuration ---"
log "Checking /proc/cpuinfo for PMP entries..."
grep -i pmp /proc/cpuinfo | head -3 | tee -a "$LOG" || log "  No PMP info in cpuinfo"

# Check if PMP is mentioned in device tree
if [ -f /proc/device-tree/cpus/cpu@0/riscv,pmpregions ]; then
    log "PMP regions from DT: $(xxd /proc/device-tree/cpus/cpu@0/riscv,pmpregions 2>/dev/null)"
fi
log ""

# Userspace security features
log "--- Userspace Security Features ---"

# Check ASLR
get_aslr_status() {
    if [ -f /proc/sys/kernel/randomize_va_space ]; then
        local val=$(cat /proc/sys/kernel/randomize_va_space)
        case $val in
            0) echo "Disabled (0)" ;;
            1) echo "Conservative (1)" ;;
            2) echo "Full (2)" ;;
            *) echo "Unknown ($val)" ;;
        esac
    else
        echo "Unknown"
    fi
}
log "ASLR: $(get_aslr_status)"

# Check NX bit support
log "NX bit (no-execute):"
grep -E "^flags" /proc/cpuinfo | head -1 | grep -q "nx" && log "  Supported" || log "  Check via kernel"

# Check stack protection
log "Stack protection:"
if [ -f /proc/sys/kernel/stack_protector ]; then
    log "  $(cat /proc/sys/kernel/stack_protector)"
else
    log "  Status unknown"
fi

# Check for fortify source
log "Fortify Source: Check compiler flags in build"
log ""

# Kernel security features
log "--- Kernel Security Features ---"
log "SELinux status:"
if command -v getenforce &>/dev/null; then
    getenforce | tee -a "$LOG"
else
    log "  getenforce not available"
fi

log "AppArmor:"
if [ -d /sys/kernel/security/apparmor ]; then
    cat /sys/kernel/security/apparmor/profiles 2>/dev/null | wc -l | xargs -I {} log "  {} profiles loaded"
else
    log "  Not enabled"
fi

log "Seccomp:"
if [ -f /proc/self/status ]; then
    grep Seccomp /proc/self/status | tee -a "$LOG" || log "  Status not available"
else
    log "  Cannot check"
fi
log ""

# Memory protection tests
log "--- Memory Protection Tests ---"

# Create test program
cat > /tmp/test_mprotect.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

int main() {
    size_t pagesize = sysconf(_SC_PAGESIZE);
    char *memory = aligned_alloc(pagesize, pagesize);
    
    if (!memory) {
        perror("aligned_alloc");
        return 1;
    }
    
    // Write to memory
    strcpy(memory, "test");
    printf("Write: OK\n");
    
    // Make memory read-only
    if (mprotect(memory, pagesize, PROT_READ) == 0) {
        printf("mprotect RO: OK\n");
        
        // Try to write (should fail with SIGSEGV)
        // Note: This would crash the program, so we don't actually do it
        printf("Write to RO page: skipped (would crash)\n");
        
        // Make memory no-execute (if supported)
        if (mprotect(memory, pagesize, PROT_READ | PROT_WRITE | PROT_EXEC) == 0) {
            printf("mprotect RWX: OK\n");
        } else {
            printf("mprotect RWX: Not fully supported\n");
        }
    } else {
        perror("mprotect");
    }
    
    free(memory);
    return 0;
}
EOF

gcc -o /tmp/test_mprotect /tmp/test_mprotect.c 2>/dev/null
if [ -x /tmp/test_mprotect ]; then
    log "Testing mprotect:"
    /tmp/test_mprotect | tee -a "$LOG"
fi
rm -f /tmp/test_mprotect /tmp/test_mprotect.c

log ""

# Test for W^X (Write XOR Execute) policy
log "--- W^X (Write XOR Execute) Policy ---"
log "Checking /proc/sys/vm/..."
for f in /proc/sys/vm/mmap_rnd_bits /proc/sys/vm/mmap_rnd_compat_bits; do
    if [ -f "$f" ]; then
        log "  $(basename $f): $(cat $f)"
    fi
done

# Check if /tmp is mounted with noexec
log ""
log "Filesystem mount options:"
findmnt -n -o TARGET,OPTIONS /tmp 2>/dev/null | tee -a "$LOG" || mount | grep " /tmp " | tee -a "$LOG"
log ""

# Container security capabilities
log "--- Container Security (if applicable) ---"
if [ -f /proc/self/cgroup ]; then
    log "Cgroups:"
    cat /proc/self/cgroup | tee -a "$LOG"
fi

log "Capabilities (if capsh available):"
if command -v capsh &>/dev/null; then
    capsh --print 2>&1 | tee -a "$LOG" || log "  Cannot get capabilities"
else
    log "  capsh not installed"
fi

log ""
log "=== Security Testing Complete ==="
log "Results: $LOG"
log ""
log "Notes:"
log "- Full PMP testing requires M-mode access (firmware level)"
log "- Some security features are kernel/configuration dependent"
log "- For detailed PMP config, check OpenSBI/UEFI logs"
