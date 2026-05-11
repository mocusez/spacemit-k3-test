#!/bin/bash
# Round 7: Network Throughput & Stability Test (4 hours)
# Tests sustained network performance

RESULT_DIR="$(dirname "$0")/../results/phase7_network"
mkdir -p "$RESULT_DIR"

TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG="$RESULT_DIR/network_deep_${TIMESTAMP}.log"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a "$LOG"; }

log "=== Round 7: Network Throughput & Stability Test ==="
log "Date: $(date)"
log "Duration: 4 hours"
log ""

# Get network interface
IFACE=$(ip route | grep default | head -1 | awk '{print $5}')
IP_ADDR=$(ip addr show $IFACE | grep 'inet ' | head -1 | awk '{print $2}' | cut -d'/' -f1)

log "Network Interface: $IFACE"
log "IP Address: $IP_ADDR"
log ""

# Test 1: Loopback throughput sustained test
log "=== Test 1: Loopback Throughput (4 hours) ==="
log "Starting iperf3 server..."
iperf3 -s -D -p 5201
sleep 2

log "Running sustained loopback test..."
for hour in 1 2 3 4; do
    log "Hour $hour..."
    
    # TCP test
    iperf3 -c 127.0.0.1 -p 5201 -t 900 -i 60 2>&1 | tee -a "$LOG"
    
    # UDP test
    iperf3 -c 127.0.0.1 -p 5201 -u -b 0 -t 900 -i 60 2>&1 | tee -a "$LOG"
    
    log "Hour $hour complete"
done

pkill -f "iperf3 -s" 2>/dev/null

# Test 2: TCP connection stress
log ""
log "=== Test 2: TCP Connection Stress ==="

# Create TCP stress test
cat > /tmp/tcp_stress.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <time.h>

#define PORT 12345
#define BUFFER_SIZE 1024

void server() {
    int server_fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(PORT);
    
    bind(server_fd, (struct sockaddr*)&addr, sizeof(addr));
    listen(server_fd, 1000);
    
    printf("Server listening on port %d\n", PORT);
    
    time_t start = time(NULL);
    int connections = 0;
    
    while (time(NULL) - start < 14400) {
        int client = accept(server_fd, NULL, NULL);
        if (client > 0) {
            connections++;
            char buffer[BUFFER_SIZE];
            recv(client, buffer, BUFFER_SIZE, 0);
            send(client, buffer, BUFFER_SIZE, 0);
            close(client);
            
            if (connections % 1000 == 0) {
                printf("Server: %d connections handled\n", connections);
            }
        }
    }
    
    close(server_fd);
}

void client() {
    sleep(2);
    time_t start = time(NULL);
    int connections = 0;
    
    while (time(NULL) - start < 14400) {
        int sock = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in addr = {0};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(PORT);
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);
        
        if (connect(sock, (struct sockaddr*)&addr, sizeof(addr)) == 0) {
            char buffer[BUFFER_SIZE] = "test data";
            send(sock, buffer, BUFFER_SIZE, 0);
            recv(sock, buffer, BUFFER_SIZE, 0);
            connections++;
        }
        close(sock);
        
        if (connections % 1000 == 0) {
            printf("Client: %d connections made\n", connections);
        }
        
        usleep(1000);  // Small delay
    }
}

int main(int argc, char** argv) {
    if (argc > 1 && strcmp(argv[1], "server") == 0) {
        server();
    } else {
        client();
    }
    return 0;
}
EOF

gcc -o /tmp/tcp_stress /tmp/tcp_stress.c 2>&1 | tee -a "$LOG"

log "Starting TCP stress server..."
/tmp/tcp_stress server 2>&1 | tee -a "$LOG" &
SERVER_PID=$!

log "Starting TCP stress client (4 hours)..."
/tmp/tcp_stress client 2>&1 | tee -a "$LOG" &
CLIENT_PID=$!

wait $CLIENT_PID
kill $SERVER_PID 2>/dev/null

# Test 3: Network latency monitoring
log ""
log "=== Test 3: Network Latency Monitoring ==="
log "Monitoring latency to gateway for 4 hours..."

GATEWAY=$(ip route | grep default | head -1 | awk '{print $3}')
echo "timestamp,latency_ms" > "$RESULT_DIR/latency_${TIMESTAMP}.csv"

START=$(date +%s)
while [ $(date +%s) -lt $((START + 14400)) ]; do
    LATENCY=$(ping -c 1 $GATEWAY 2>/dev/null | grep 'time=' | awk -F'time=' '{print $2}' | awk '{print $1}')
    if [ -n "$LATENCY" ]; then
        echo "$(date +%s),$LATENCY" >> "$RESULT_DIR/latency_${TIMESTAMP}.csv"
    fi
    sleep 10
done &
LATENCY_PID=$!

# Test 4: Download/upload simulation
log ""
log "=== Test 4: Sustained Data Transfer ==="

# Create large test file
dd if=/dev/zero of=/tmp/network_test_file bs=1M count=1024 2>&1 | tee -a "$LOG"

log "Testing sustained read/write..."
START=$(date +%s)
TRANSFERRED=0

while [ $(date +%s) -lt $((START + 14400)) ]; do
    # Simulate network transfer with disk I/O
    cp /tmp/network_test_file /tmp/network_test_file_copy
    sync
    rm /tmp/network_test_file_copy
    
    TRANSFERRED=$((TRANSFERRED + 1024))
    
    if [ $(( $(date +%s) - START )) % 300 -eq 0 ]; then
        log "Transferred: ${TRANSFERRED} MB"
    fi
done

rm /f /tmp/network_test_file 2>/dev/null
wait $LATENCY_PID

log ""
log "=== Network Test Complete ==="
log "Results: $LOG"
log "Latency data: $RESULT_DIR/latency_${TIMESTAMP}.csv"
