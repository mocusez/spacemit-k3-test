# Makefile for K3 test programs
# Run on the device: cd src && make
# All binaries go to /tmp/k3_test_build/

BUILD_DIR ?= /tmp/k3_test_build
CC        := gcc
CFLAGS    := -O2

# RISC-V march flags
MARCH_GC       := rv64gc
MARCH_GCB      := rv64gcb_zbc
MARCH_GCB_ZICOND := rv64gcb_zicond
MARCH_GCV      := rv64gcv

.PHONY: all clean bitmanip rvv zicond matmul matmul_scalar matmul_vector blas check_openblas

all: bitmanip rvv zicond matmul_scalar matmul_vector lmdb_bench
	@echo "Build complete. Binaries in $(BUILD_DIR)/"

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

bitmanip: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GCB) \
		-o $(BUILD_DIR)/test_bitmanip test_bitmanip.c
	@echo "Built: $(BUILD_DIR)/test_bitmanip"

rvv: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GCV) \
		-o $(BUILD_DIR)/test_rvv test_rvv.c
	@echo "Built: $(BUILD_DIR)/test_rvv"

zicond: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GCB_ZICOND) \
		-o $(BUILD_DIR)/test_zicond test_zicond.c
	@echo "Built: $(BUILD_DIR)/test_zicond"

matmul_scalar: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GC) -fno-tree-vectorize \
		-o $(BUILD_DIR)/matmul_scalar matmul_test.c -lm
	@echo "Built: $(BUILD_DIR)/matmul_scalar (no RVV)"

matmul_vector: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GCV) -ftree-vectorize \
		-o $(BUILD_DIR)/matmul_vector matmul_test.c -lm
	@echo "Built: $(BUILD_DIR)/matmul_vector (RVV)"

blas: check_openblas $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $(BUILD_DIR)/test_blas test_blas.c -lopenblas -lm
	@echo "Built: $(BUILD_DIR)/test_blas"

lmdb_bench: $(BUILD_DIR)
	$(CC) $(CFLAGS) -march=$(MARCH_GCB) \
		-o $(BUILD_DIR)/lmdb_bench lmdb_bench.c -llmdb
	@echo "Built: $(BUILD_DIR)/lmdb_bench"

check_openblas:
	@pkg-config --exists openblas 2>/dev/null || \
	  [ -f /usr/include/cblas.h ] || \
	  (echo "ERROR: OpenBLAS not found. Install: apt install libopenblas-dev" && exit 1)

# Quick self-test: run all tests and report pass/fail
test: all
	@echo "=== Running self-tests ==="
	@$(BUILD_DIR)/test_bitmanip && echo "[OK] bitmanip" || echo "[FAIL] bitmanip"
	@$(BUILD_DIR)/test_rvv      && echo "[OK] rvv"      || echo "[FAIL] rvv"
	@$(BUILD_DIR)/test_zicond   && echo "[OK] zicond"   || echo "[FAIL] zicond"
	@echo "=== Self-tests done ==="

clean:
	rm -f $(BUILD_DIR)/test_bitmanip $(BUILD_DIR)/test_rvv \
	      $(BUILD_DIR)/test_zicond   $(BUILD_DIR)/matmul_scalar \
	      $(BUILD_DIR)/matmul_vector $(BUILD_DIR)/test_blas \
	      $(BUILD_DIR)/lmdb_bench
	@echo "Cleaned $(BUILD_DIR)/"
