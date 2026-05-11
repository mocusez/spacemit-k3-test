基于DuckDB v1.4.3完成相关测试

不同规模的TPC-H DB数据（sf1，sf3，sf10）已经放到远程的`/root/duckdb_test`中

远程的`v1.4.3.zip`存放DuckDB v1.4.3源码，根据需要自行解压

所有实验结果，实验使用的脚本均需要记录到本地

## 基础指令

编译使用指令如下，GCC编译时默认使用

```bash
GEN=ninja \
	OVERRIDE_GIT_DESCRIBE=v1.4.3-0-g09ea97d0a9 \
    CC='gcc -march=rv64gcv_zicsr_zifencei_zihintpause_zvl256b' \
    CXX='g++ -march=rv64gcv_zicsr_zifencei_zihintpause_zvl256b' \
    BUILD_EXTENSIONS=tpch \
    make
```

Clang编译默认使用(后续试验如果没有特别说明，默认使用gcc)

```bash
GEN=ninja \
	OVERRIDE_GIT_DESCRIBE=v1.4.3-0-g09ea97d0a9 \
    CC='clang -march=rv64gcv_zicsr_zifencei_zihintpause_zvl256b' \
    CXX='clang++ -march=rv64gcv_zicsr_zifencei_zihintpause_zvl256b' \
    BUILD_EXTENSIONS=tpch \
    make
```



## 实验1：编译实验

记录下clang和gcc在基础指令下所需要的编译时间



## 实验2: TPC-H运行时间

科学记录下在SF1，SF3，SF10规模下DuckDB所需要的运行时间



## 实验3：V Extension

修改`-march`的参数为`-march=rv64gc_zicsr_zifencei_zihintpause_zvl256b`(去除v)，对比运行实验2的结果



## 实验4: 自动向量化对比

修改`-march`的参数为`-march=rv64gc_zicsr_zifencei_zihintpause_zvl256b`(去除v)的情况下，使用clang编译器编译DuckDB，基于实验2比较clang和gcc对于duckdb自动向量化运行TPCH负载的影响



## 实验4: zvl

动态调整`-march`参数中`zvl256b`的参数大小，依据实验2，实验不同参数大小对于TPC-H运行速度的影响



## 实验5: C Extension

修改`-march`的参数为`-march=rv64gv_zicsr_zifencei_zihintpause_zvl256b`(去除c)的情况下，对于DuckDB编译出来的二进制可执行文件大小的影响
