# DWT 硬件设计实现文档

整理日期：2026-06-17
关联文档：[dwt_hardware_algorithm_document.md](dwt_hardware_algorithm_document.md)  
目标：在正式硬件化设计前，先完成软件算法功能验证，再按可综合 RTL 的方式实现 CDF 5/3 2D DWT，并通过 VCS 前端仿真和 Design Compiler + Nangate45 工艺库完成前端综合检查。

## 1. 实现范围和版本路线

第一版只实现工程闭环所需的最小硬件版本，目前已基本闭环：

- 小波类型：CDF 5/3 lifting。
- 处理模式：一级 2D DWT。
- 数据流：先采用 frame-based 结构，行变换和列变换分阶段完成。
- 输入数据：默认 8-bit unsigned image，内部扩展为 signed 工作位宽。
- 输出数据：`LL/LH/HL/HH` 四个子带，使用 signed 工作位宽保存。
- 边界策略：与算法文档一致，采用 symmetric extension 在拆分后的 `S/D` 序列上表现为端点重复。
- 验证目标：RTL 输出逐点等于软件 golden model。
- 综合目标：只做 DC 前端综合，不做布局布线、STA signoff、功耗 signoff、DFT、形式验证和后仿。

当前已完成内容：

```text
软件 golden model
  -> 1D RTL + directed VCS
  -> 2D frame-based RTL + directed VCS
  -> VCS regression
  -> DC + Nangate45 小规模综合
  -> DC signed/unsigned warning 清理
  -> golden vector 自动读取回归
  -> 17x15 参数规模 VCS/DC 前端验证
  -> dwt_top 顶层 stream 协议封装 + VCS/DC 前端验证
  -> subband writer 模块化拆分 + DWT 回归
  -> IDWT 软件/RTL 反变换 + VCS/DC 前端验证
  -> 2-level DWT 软件/vector/RTL wrapper + VCS/DC 前端验证
  -> line-based row-cache DWT + VCS/DC 前端验证
  -> CDF 9/7 fixed-point 软件/vector/RTL + VCS/DC 前端验证
  -> CDF 9/7 N2 pipeline 时序优化 + DC QoR 红线检查
  -> CDF 9/7 N3 partial-product pipeline + DC QoR 红线检查
  -> CDF 9/7 N4 serial CSD 常系数乘法优化 + DC QoR 红线检查
  -> CDF 9/7 N5.4c full line-stream 顶层 + VCS/DC 前端验证
```

后续扩展仍然限定在前端验证范围内：

- VCS 功能仿真：RTL 与软件 golden vector 逐点一致。
- DC 前端综合：analyze/elaborate/link/compile、`check_design`、timing/area/qor/constraint 报告。
- 记录资源、时序、warning 和规模变化趋势。
- 不做 P&R、CTS、寄生提取、门级后仿、DFT、形式验证和 signoff STA。

后续版本建议按下面顺序推进：

| 版本 | 目标 | 主要验收 |
|---|---|---|
| V2 | testbench 自动读取 `sw/vectors/` | `make -C sim run_2d_vectors` 覆盖 8x8、9x7、17x15 case |
| V3 | 参数规模扩展和多 wrapper 综合 | 小/中尺寸 VCS PASS，DC 生成分尺寸报告 |
| V4 | 顶层协议封装和 stream 边界检查 | `dwt_top` 支持 `sof/eol/eof`，异常流触发 `status_error` |
| V5 | 模块化拆分 frame memory 和 subband writer | 行为不变，VCS regression PASS，DC 面积趋势不劣化 |
| V6 | IDWT 软件和 RTL 反变换 | `IDWT(DWT(x)) == x`，正反链路 VCS PASS |
| V7 | 多级 DWT | 2-level `LL` 递归分解与 golden model 一致 |
| V8 | line-based 低缓存架构 | 与 frame-based/golden 输出一致，逐步降低 frame buffer 资源 |
| V9 | CDF 9/7 定点版本 | Q2.14 定点模型逐点对齐，VCS/DC 前端通过 |
| V9-N2 | CDF 9/7 时序路径优化 | 常数乘/lift 写回拆成 prepare/mul/write pipeline，DC QoR 红线 PASS |
| V9-N3 | CDF 9/7 乘法内部 pipeline | 常数乘拆成部分乘积和 round/accumulate 两拍，5.50ns QoR 红线 PASS |
| V9-N4 | CDF 9/7 常系数乘法优化 | serial CSD accumulator 替代乘法器，面积/时序 QoR 红线 PASS |
| N5 | 5/3 与 9/7 完整 line-based 流式架构 | 允许 `out_band` 交错输出，testbench 分带重排后与 golden 一致，逐步去掉 `row_l/row_h/subband` 全帧缓存 |

截至 2026-06-18，V2/V3/V4 已实现并完成 VCS + DC 前端验证；V5 已完成 subband writer 的可验证拆分，frame memory 完整端口化留到 line-based/memory wrapper 阶段继续；V6 已完成 IDWT 软件/RTL 前端闭环；V7 已完成固定 2-level DWT 前端验证；V8 已完成 M1 row-cache line-based 第一版；V9 已完成 Q2.14 CDF 9/7 fixed-point 前端闭环；V9-N2 已完成 9/7 常数乘/lift 写回路径 pipeline 化和 DC QoR 红线检查；V9-N3 已完成 9/7 乘法内部部分乘积 pipeline 和 5.50ns QoR 红线检查；V9-N4 已完成 serial CSD 常系数乘法优化和面积/时序 QoR gate；N5.1 已完成 line-based checker 输出顺序解耦；N5.2a 已完成 5/3 单列纵向 line-buffer 单元；N5.2b1 已完成 5/3 多列 column array；N5.2b2 已完成独立 5/3 full line-stream 顶层 `dwt_2d_53_line_stream` 的 VCS/DC 前端验证；N5.2b3 已把默认 line-based VCS/DC 入口切换到 full line-stream，同时保留 M1 baseline 入口；N5.3 已完成 9/7 单列 column processor 的 VCS/DC 前端验证；N5.4 已新增 N5 QoR gate；N5.4b 已完成 9/7 多列 column array 的 VCS/DC 前端验证；N5.4c 已完成 9/7 full line-stream 2D 顶层 `dwt_2d_97_line_stream`，并通过 VCS golden vector 与 DC/Nangate45 前端综合。下一步可继续推进 memory wrapper/SRAM 边界和 line-stream 吞吐、面积折中优化。

2026-06-18 提交归档：本次提交覆盖 N5.3 至 N5.4c 的 9/7 line-based 主线，包括单列 processor、多列 column array、完整 2D line-stream 顶层、VCS 入口、DC wrapper/QoR gate，以及三份设计文档同步更新。

仍不作为本项目前端阶段目标：

- AXI/DDR/DMA 系统集成。
- SRAM compiler 宏单元实例化和真实宏库时序收敛。
- 后端物理实现和 signoff。

如果需要面向真实芯片继续推进，建议在 V8 line-based 或 SRAM wrapper 版本稳定后，再单独建立后端实现文档。

## 2. 推荐工程目录

建议后续按如下目录组织代码和报告：

```text
.
├── docs/
│   ├── dwt_hardware_algorithm_document.md
│   └── dwt_hardware_implementation_plan.md
├── sw/
│   ├── dwt53_model.py
│   ├── gen_vectors.py
│   └── vectors/
├── rtl/
│   ├── dwt_pkg.sv
│   ├── dwt_top.sv
│   ├── dwt_1d_53.sv
│   ├── dwt_2d_frame.sv
│   ├── dwt_2d_line.sv
│   ├── dwt_2d_97_frame.sv
│   ├── dwt_2d_97_line_stream.sv
│   ├── dwt97_col_line_buffer.sv
│   ├── dwt97_col_line_array.sv
│   ├── dwt_frame_mem.sv
│   └── dwt_subband_writer.sv
├── tb/
│   ├── file_io_utils.sv
│   ├── tb_dwt_1d_53.sv
│   ├── tb_dwt_2d_frame.sv
│   ├── tb_dwt_2d_vectors.sv
│   ├── tb_dwt_2d_line_vectors.sv
│   ├── tb_dwt_2d_97_vectors.sv
│   └── tb_dwt_top.sv
├── sim/
│   ├── filelist.f
│   └── Makefile
└── syn/
    ├── dc/
    │   ├── run_dc.tcl
    │   ├── check_qor.py
    │   └── constraints.sdc
    └── reports/
```

如果项目暂时只需要文档和实验脚本，也可以先不创建完整目录；但文件清单应按这个结构规划，避免后续 RTL、testbench、综合脚本混在同一层。

## 3. 总体开发流程

第一版闭环流程：

```text
算法文档确认
  -> Python golden model
  -> 软件随机/定向测试
  -> 生成 RTL 输入/期望输出向量
  -> 1D 5/3 RTL
  -> 1D VCS 自检
  -> 2D frame-based RTL
  -> 2D VCS 自检
  -> DC + Nangate45 前端综合
  -> 汇总面积、时序、资源和问题清单
```

扩展阶段流程：

```text
扩大 golden vector 覆盖
  -> VCS 自动读向量回归
  -> 参数化 MAX_W/MAX_H 和综合 wrapper
  -> 顶层协议封装
  -> 模块边界拆分
  -> IDWT / 多级 / line-based / 9/7 按版本推进
  -> 每个版本都跑 VCS regression + DC synth/check
  -> 更新本实现文档中的结果、问题和下一步
```

每一阶段必须有明确的输入、输出和验收标准。不要在软件模型未锁定时开始写复杂 RTL，否则后续仿真 mismatch 很难定位。扩展阶段也不跳过前端综合，哪怕只是架构重构，也必须确认 `check_design/link/compile` 没有退化。

## 4. 软件算法功能验证

### 4.1 Golden Model 约定

软件模型必须完全固定以下规则：

| 项目 | 第一版约定 |
|---|---|
| 小波 | CDF 5/3 lifting |
| 输入拆分 | `S=x[0::2]`，`D=x[1::2]` |
| `S` 长度 | `ceil(N/2)` |
| `D` 长度 | `floor(N/2)` |
| predict | `D[k] = D[k] - floor((S[k] + edge(S,k+1))/2)` |
| update | `S[k] = S[k] + floor((edge(D,k-1) + edge(D,k) + 2)/4)` |
| 边界 | `edge(seq,k)` 端点重复 |
| 右移 | signed floor right shift |
| 2D 顺序 | 先行后列 |
| 子带定义 | `LH=row low + column high`，`HL=row high + column low` |

Python 中建议显式写函数：

```text
floor_div_pow2(value, shift)
edge(seq, index)
dwt53_forward_1d(x)
dwt53_inverse_1d(S, D)
dwt53_forward_2d(image)
```

不要直接混用 Python `//`、C 整数除法和 Verilog `/` 作为跨语言规格。RTL 和 Python 必须共同对齐到算法文档中的 signed floor right shift。

### 4.2 软件验证用例

软件模型先覆盖：

| 用例 | 尺寸/范围 | 验收 |
|---|---|---|
| 极短一维 | `N=1,2,3,4,5` | 正反变换完全重构 |
| 随机一维 | `N=1..128` | 正反变换完全重构 |
| 全 0 图像 | `8x8`、`9x7` | 高频符合 golden 输出 |
| 常数图像 | 多个常数值 | 高频符合 golden 输出 |
| ramp 图像 | 横向、纵向递增 | 子带方向正确 |
| impulse 图像 | 中心点、边界点 | 边界处理正确 |
| 棋盘格 | 偶数和奇数尺寸 | 高频能量明显 |
| 随机图像 | `8x8`、`16x16`、`17x15`、`64x64` | 生成 RTL 期望向量 |
| 最大/最小值 | 0、255 组合 | 检查位宽增长 |

软件阶段验收：

```text
idwt53(dwt53(x)) == x
forward_2d 输出尺寸符合 ceil/floor 规则
生成的 input/expected 向量可被 testbench 读取
```

### 4.3 向量文件格式

建议使用简单文本格式，便于 VCS testbench 读取：

```text
vectors/
├── case_000_meta.txt
├── case_000_input.hex
├── case_000_ll_exp.hex
├── case_000_lh_exp.hex
├── case_000_hl_exp.hex
└── case_000_hh_exp.hex
```

`meta` 文件记录：

```text
WIDTH=17
HEIGHT=15
IN_W=8
WORK_W=12
BOUNDARY=edge_repeat_on_split_sequences
SUBBAND_ORDER=LL,LH,HL,HH
```

子带文件按 row-major 顺序保存。奇数宽高时，四个子带尺寸分别为：

```text
LL: ceil(W/2) x ceil(H/2)
LH: ceil(W/2) x floor(H/2)
HL: floor(W/2) x ceil(H/2)
HH: floor(W/2) x floor(H/2)
```

## 5. RTL 设计规格

### 5.1 默认参数

| 参数 | 默认值 | 说明 |
|---|---:|---|
| `IN_W` | 8 | 输入像素位宽 |
| `WORK_W` | 12 | 内部 signed 工作位宽 |
| `MAX_W` | 64 或 128 | 第一版最大图像宽度 |
| `MAX_H` | 64 或 128 | 第一版最大图像高度 |
| `LEVELS` | 1 | 第一版只做一级 |
| `HAS_READY` | 1 | 输入输出保留 ready/valid 扩展空间 |

第一版可以固定 `MAX_W/MAX_H`，降低控制复杂度。等 2D 功能通过后，再考虑完全运行时可配置尺寸。

### 5.2 顶层接口建议

```systemverilog
module dwt_top #(
    parameter int IN_W   = 8,
    parameter int WORK_W = 12,
    parameter int MAX_W  = 64,
    parameter int MAX_H  = 64
) (
    input  logic clk,
    input  logic rst_n,

    input  logic cfg_start,
    input  logic [$clog2(MAX_W+1)-1:0] cfg_width,
    input  logic [$clog2(MAX_H+1)-1:0] cfg_height,
    output logic status_busy,
    output logic status_done,
    output logic status_error,

    input  logic                  in_valid,
    output logic                  in_ready,
    input  logic [IN_W-1:0]       in_data,
    input  logic                  in_sof,
    input  logic                  in_eol,
    input  logic                  in_eof,

    output logic                  out_valid,
    input  logic                  out_ready,
    output logic signed [WORK_W-1:0] out_data,
    output logic [1:0]            out_band
);
```

`out_band` 编码：

```text
00: LL
01: LH
10: HL
11: HH
```

如果后续希望四子带独立输出，可以在 `dwt_subband_writer` 内部保留四路 FIFO，再封装成单流输出。

### 5.3 模块划分

| 模块 | 职责 |
|---|---|
| `dwt_pkg` | 参数、band 编码、函数定义 |
| `dwt_top` | 配置、状态机、顶层连接 |
| `dwt_1d_53` | 一维 CDF 5/3 lifting，输入一行或一列数据 |
| `dwt_2d_frame` | frame-based 行列调度 |
| `dwt_frame_mem` | 保存输入、中间 row low/high、输出子带 |
| `dwt_subband_writer` | 按 row-major 顺序输出 `LL/LH/HL/HH` |

第一版可把 `dwt_frame_mem` 写成可综合寄存器数组，便于 VCS 和 DC 前端综合通过。需要注意：真实芯片不应使用大规模寄存器数组替代 SRAM；后续若进入后端实现，应改为 SRAM wrapper 或 memory compiler 宏。

### 5.4 数据位宽和符号

- 输入像素先 zero-extend 到 `WORK_W`，再作为 signed 数据参与计算。
- 高频和低频输出都使用 signed 二补码。
- 所有右移必须使用算术右移，并确保操作数是 signed。
- 软件模型、testbench 和 RTL 都按 `WORK_W` 检查溢出风险。
- 第一版建议中间计算临时扩展 1 到 2 bit，再截回 `WORK_W`；若发生截断，必须在 golden model 中同步模拟。

推荐第一版先让 `WORK_W=12`，并限制输入为 8-bit，这样一级 5/3 在常见图像范围内更容易避免溢出。

### 5.5 控制状态机

建议顶层分成以下状态：

```text
IDLE
  -> LOAD_FRAME
  -> ROW_DWT
  -> COL_DWT_L
  -> COL_DWT_H
  -> WRITE_OUT
  -> DONE
```

异常状态：

```text
ERROR_CFG     // width/height 为 0 或超过 MAX
ERROR_STREAM  // sof/eol/eof 与 cfg_width/cfg_height 不一致
```

第一版可以不支持中途反压下的复杂重放，但必须保证 `in_ready/out_ready` 行为在 testbench 中可检查。

## 6. VCS 前端仿真方案

### 6.1 仿真目标

VCS 只做前端功能仿真：

- 编译 SystemVerilog RTL 和 testbench。
- 从 `sw/vectors` 读取输入和期望输出。
- 自动比较 `LL/LH/HL/HH`。
- mismatch 时打印 band、坐标、RTL 值、expected 值。
- 支持随机种子和多 case 回归。

### 6.2 Makefile 目标

建议提供：

```text
make vcs_1d
make run_1d
make vcs_2d
make run_2d CASE=case_000
make regress
make clean
```

VCS 编译参数建议：

```text
vcs -full64 -sverilog -timescale=1ns/1ps \
    -debug_access+all \
    -f sim/filelist.f \
    -top tb_dwt_2d_frame \
    -l sim/compile.log
```

运行参数建议：

```text
./simv +CASE=sw/vectors/case_000 +DUMP_FSDB=0 -l sim/run_case_000.log
```

如果本机没有 Verdi/FSDB 环境，默认关闭波形，仅在 debug 时打开 VPD/VCD 或 FSDB。

### 6.3 Testbench 检查点

| 检查点 | 说明 |
|---|---|
| 配置检查 | `cfg_width/cfg_height` 与 vector meta 一致 |
| 输入协议 | `sof/eol/eof` 位置正确 |
| 输出数量 | 每个 band 输出数量等于对应尺寸 |
| 输出顺序 | 每个 band row-major |
| 数据比对 | RTL 输出逐点等于 expected |
| 完成条件 | `status_done` 拉高，`status_error` 不拉高 |
| 多 case | 每个 case 复位后重新配置 |

仿真通过标准：

```text
PASS: all output samples match golden model
PASS: status_done observed
PASS: no status_error
```

## 7. DC + Nangate45 前端综合方案

### 7.1 目标和限制

DC 综合只用于前端可综合性、基础面积和基础时序评估：

- 检查 RTL 是否可综合。
- 使用 Nangate45 标准单元库进行 mapping。
- 生成 timing、area、power、cell、constraint report。
- 不做 P&R、CTS、寄生提取、后仿和 signoff STA。

当前本机已找到可用于 DC 的 Nangate45 `.db` 文件：

```text
/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db
```

综合脚本默认使用该路径，同时保留环境变量覆盖能力：

```bash
export NANGATE45_DB=/path/to/nangate.db
```

如果迁移到其他机器，实际路径可以用下面命令查找：

```bash
find /opt /usr/local /tools /eda /home -type f \
  \( -iname '*Nangate*.db' -o -iname '*Nangate*.lib' -o -iname '*45nm*.db' -o -iname '*45nm*.lib' \) 2>/dev/null
```

DC 主要使用 `.db`；`.lib` 可作为人工检查或重新生成 `.db` 的输入。本机同时存在 `NangateOpenCellLibrary_typical.lib`，但当前前端综合流程直接使用 `nangate.db`。

### 7.2 DC 约束建议

第一版使用保守时钟约束：

```tcl
create_clock -name clk -period 10.0 [get_ports clk]
set_clock_uncertainty -setup 0.2 [get_clocks clk]
set_clock_uncertainty -hold 0.0 [get_clocks clk]
set_input_delay  1.0 -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_output_delay 1.0 -clock clk [all_outputs]
set_max_fanout 16 [current_design]
```

说明：前端 DC 阶段使用理想时钟，不做 CTS。若把 `0.2ns` uncertainty 同时施加到 hold，会人为产生大量理想时钟下的 min-delay 违例。因此当前脚本只给 setup 保留 margin，hold 约束留到后端真实时钟树阶段处理。

复位建议：

```tcl
set_false_path -from [get_ports rst_n]
```

如果 RTL 中使用寄存器数组模拟 frame memory，DC 会将其综合为大量触发器或锁存相关结构。综合报告中的面积只用于前端趋势参考，不代表真实 SRAM 宏实现面积。

### 7.3 DC 脚本框架

当前 `syn/dc/run_dc.tcl` 支持通过环境变量选择综合 top、top wrapper 文件、额外 RTL 文件和 compile 模式。默认 top 仍为 `dwt_2d_frame_syn_top`，用于小规模 `5x3` 快速综合；扩展阶段新增 `dwt_2d_frame_syn_top_17x15` 和 `dwt_top_syn_top`，用于中等尺寸 frame core 以及顶层协议封装的前端综合。

脚本主要流程：

```tcl
set TOP dwt_2d_frame_syn_top
if {[info exists ::env(SYN_TOP)] && ($::env(SYN_TOP) ne "")} {
    set TOP $::env(SYN_TOP)
}

set DEFAULT_NANGATE45_DB "/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db"
# 若环境变量 NANGATE45_DB 存在，则优先使用环境变量。

set_app_var search_path [list "$PROJECT_ROOT/rtl" "$SCRIPT_DIR"]
set_app_var target_library [list $NANGATE45_DB]
set_app_var link_library [concat "*" $target_library]

set RTL_FILES [list \
    "$PROJECT_ROOT/rtl/dwt_pkg.sv" \
    "$PROJECT_ROOT/rtl/dwt_2d_frame.sv" \
]
if {[info exists ::env(EXTRA_RTL)] && ($::env(EXTRA_RTL) ne "")} {
    # EXTRA_RTL 支持空格或逗号分隔的工程相对路径。
}
lappend RTL_FILES $SYN_TOP_FILE

analyze -format sverilog $RTL_FILES

elaborate $TOP
current_design $TOP
link
uniquify
check_design > "$REPORT_DIR/${TOP}.pre_compile.check_design.rpt"

source "$SCRIPT_DIR/constraints.sdc"
if {$COMPILE_MODE eq "standard"} {
    compile
} else {
    compile_ultra
}

check_design > "$REPORT_DIR/${TOP}.check_design.rpt"
report_timing -max_paths 20 > "$REPORT_DIR/${TOP}.timing.rpt"
report_area -hierarchy > "$REPORT_DIR/${TOP}.area.rpt"
report_power > "$REPORT_DIR/${TOP}.power.rpt"
report_qor > "$REPORT_DIR/${TOP}.qor.rpt"
report_constraint -all_violators > "$REPORT_DIR/${TOP}.constraints.rpt"

write -format ddc -hierarchy -output "$REPORT_DIR/${TOP}.ddc"
write -format verilog -hierarchy -output "$REPORT_DIR/${TOP}.mapped.v"
write_sdc "$REPORT_DIR/${TOP}.mapped.sdc"
```

`pre_compile.check_design.rpt` 用于观察 elaboration 后的结构问题；`check_design.rpt` 是 compile 后最终检查结果。当前 DC 运行中，pre-compile 会报告若干 undriven-cell lint，compile 后主 `check_design.rpt` 无问题列表。

### 7.4 综合通过标准

```text
check_design 无严重错误
link 无 unresolved reference
compile_ultra 完成
timing report 可生成
area report 可生成
mapped netlist 可生成
```

若 timing violation 存在，第一版记录最大负 slack、违例路径和可能的流水线切分点即可，不要求一次达到最终频率。

## 8. 实现清单

### 阶段 A：软件模型

- [x] 建立 `sw/dwt53_model.py`。
- [x] 实现 `floor_div_pow2`、`edge`、`dwt53_forward_1d`、`dwt53_inverse_1d`。
- [x] 实现 `dwt53_forward_2d`。
- [x] 覆盖极短长度、随机一维、随机二维、奇数尺寸。
- [x] 生成 `.hex` 输入和 expected 子带文件。
- [x] 软件自测输出 PASS/FAIL。

阶段 A 已添加代码：

| 文件 | 内容 |
|---|---|
| `sw/dwt53_model.py` | CDF 5/3 golden model，包含 signed floor right shift、端点重复边界、1D 正反变换、2D 正变换、子带尺寸计算和 hex 向量写出 |
| `sw/gen_vectors.py` | deterministic 向量生成入口，支持 `basic`、`random`、`odd` 三组 case |
| `sw/test_dwt53_model.py` | golden model 单元测试，覆盖手算样例、1D 重构、2D 子带尺寸、空子带自测和向量写出 |
| `sw/test_gen_vectors.py` | 向量生成脚本测试，覆盖 basic case 文件生成和奇数尺寸 meta |
| `sw/vectors/` | 已生成 8 组 RTL 输入/期望输出向量，共 48 个文件 |
| `.gitignore` | 忽略 Python `__pycache__` 和 `.pyc` 运行产物 |

阶段 A 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
运行命令：
  cd sw && python3 -m unittest test_dwt53_model.py test_gen_vectors.py
结果：
  Ran 9 tests in 10.345s
  OK

运行命令：
  cd sw && python3 dwt53_model.py --self-test
结果：
  PASS: dwt53_model self-test

运行命令：
  cd sw && python3 gen_vectors.py --out vectors --cases basic,random,odd --seed 1
结果：
  PASS: generated 8 case(s) under vectors

运行命令：
  cd sw && python3 - <<'PY'
  # 校验每个 hex 文件行数与 meta 中 WIDTH/HEIGHT、子带尺寸一致
  PY
结果：
  ok: vector line counts match metadata for all cases
```

实现说明：

- `dwt53_forward_1d()` 按 `S=x[0::2]`、`D=x[1::2]` 拆分，predict 阶段先更新全部 `D`，update 阶段再更新 `S`。
- `dwt53_inverse_1d()` 先撤销 update，再撤销 predict，用于验证 1D 整数到整数变换可无损重构。
- `dwt53_forward_2d()` 先处理每一行，再分别对 `row_low`、`row_high` 的列做 1D DWT，输出 `LL/LH/HL/HH`。
- 空子带使用空列表保存实际数据；理论尺寸仍写入 meta，例如 `1x1` 输入时 `LH` 逻辑尺寸为 `0 x 1`，hex 文件为空。
- hex 输出采用二补码截取到目标位宽，输入默认 `IN_W=8`，子带默认 `WORK_W=12`。

### 阶段 B：一维 RTL

- [x] 建立 `rtl/dwt_pkg.sv`。
- [x] 实现 `rtl/dwt_1d_53.sv`。
- [x] 明确 signed 扩展和算术右移。
- [x] 支持奇数长度。
- [x] 编写 `tb/tb_dwt_1d_53.sv`。
- [x] VCS 逐点对齐软件 expected。

阶段 B 已添加代码：

| 文件 | 内容 |
|---|---|
| `rtl/dwt_pkg.sv` | 定义 `LL/LH/HL/HH` band 编码，供后续 2D 顶层和 writer 复用 |
| `rtl/dwt_1d_53.sv` | 可综合 batch 型 1D CDF 5/3 RTL，流程为 load -> split -> predict -> update -> packed 输出 |
| `tb/tb_dwt_1d_53.sv` | 自检 testbench，覆盖 single、even4、odd5、signed7、ramp8 五组样例 |
| `sim/filelist_1d.f` | 1D VCS 编译文件列表 |
| `sim/Makefile` | VCS 编译/运行/清理目标，使用 `-full64`、`-LDFLAGS -Wl,--no-as-needed`、`-kdb` |
| `sim/pthread_yield_shim.c` | 兼容本机 VCS 链接环境的 `pthread_yield` shim |

阶段 B 实现说明：

- `dwt_1d_53` 第一版采用整条序列缓存的 batch 结构，便于验证算法和后续 2D frame-based 调度。
- 顶层握手为 `start/cfg_len` 加输入 `valid/ready`，输出按 packed 顺序先 `L[0..]` 后 `H[0..]`，并用 `out_is_high` 标记当前输出属于高频子带。
- RTL 内部使用 signed 工作数组，predict/update 中间和扩展通过显式 signed 扩展和 `>>>` 算术右移表达。
- 支持 `N=1`，此时 `high_len=0`，跳过 predict/update 后直接输出低频样本。
- `ST_DONE` 支持下一次 `start` 重新配置并进入 `LOAD`，testbench 可以连续跑多个 case。

阶段 B 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
运行命令：
  make -C sim clean run_1d
结果：
  VCS compile/elab/link 通过
  Verdi KDB elaboration done: 0 error(s), 0 warning(s)
  [CASE] single len=1
  [CASE] even4 len=4
  [CASE] odd5 len=5
  [CASE] signed7 len=7
  [CASE] ramp8 len=8
  [PASS] tb_dwt_1d_53 checked=25 mismatches=0
```

调试记录：

- 初始红灯为 `../rtl/dwt_1d_53.sv` 缺失，证明 testbench/filelist 对目标 RTL 有效。
- 首次 VCS 链接出现大量 `vfs_*` undefined reference，修复方式是在 Makefile 中加入 `-LDFLAGS -Wl,--no-as-needed`。
- 首次多 case 仿真卡在第二个 case 输入阶段，根因为 `ST_DONE` 只回到 `IDLE` 而没有消费新的 `start` 配置；已修复为 `ST_DONE` 可直接重新启动。

### 阶段 C：二维 frame-based RTL

- [x] 实现 `dwt_frame_mem`。
- [x] 实现行方向 DWT 调度。
- [x] 实现列方向 DWT 调度。
- [x] 实现 `LL/LH/HL/HH` 子带写入。
- [x] 实现 `out_band` 单流输出。
- [x] 编写 `tb/tb_dwt_2d_frame.sv`。
- [x] 覆盖偶数和奇数图像尺寸。

阶段 C 已添加代码：

| 文件 | 内容 |
|---|---|
| `rtl/dwt_2d_frame.sv` | frame-based 2D CDF 5/3 RTL，集成输入 frame memory、行变换、列变换、四子带缓存和 `out_band` 单流输出 |
| `tb/tb_dwt_2d_frame.sv` | 自检 testbench，覆盖 `small2x2`、`ramp5x3`、`checker5x3` |
| `sim/filelist_2d.f` | 2D VCS 编译文件列表 |
| `sim/Makefile` | 新增 `vcs_2d`、`run_2d` 目标，并扩展 `clean` 清理 2D 仿真产物 |

阶段 C 实现说明：

- 第一版为了尽快完成 2D frame-based 闭环，没有单独拆出 `dwt_frame_mem` 和 `dwt_subband_writer` 文件；对应逻辑集成在 `dwt_2d_frame.sv` 内部，后续进入 2D 架构优化或 DC 面积分析后再拆分模块边界。
- `dwt_2d_frame` 接口使用 `start/cfg_width/cfg_height` 配置，输入按 row-major 顺序通过 `valid/ready` 加载完整图像。
- 内部流程为 `LOAD -> ROW_SPLIT -> ROW_PREDICT -> ROW_UPDATE -> COL_L_* -> COL_H_* -> OUTPUT`。
- 行方向中间结果保存为 `row_l_mem/row_h_mem`，列方向输出保存为 `ll_mem/lh_mem/hl_mem/hh_mem`。
- 输出按 `LL -> LH -> HL -> HH` row-major 顺序发送，`out_band` 编码沿用 `dwt_pkg.sv` 中的 `00/01/10/11` 定义。
- 当前验证尺寸覆盖偶数宽高 `2x2` 和奇数宽高 `5x3`，并通过 checker case 覆盖负数 `HH=-510` 的 signed 数据路径。

阶段 C 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
运行命令：
  make -C sim clean run_2d
结果：
  VCS compile/elab/link 通过
  Verdi KDB elaboration done: 0 error(s), 0 warning(s)
  [CASE] small2x2 width=2 height=2
  [CASE] ramp5x3 width=5 height=3
  [CASE] checker5x3 width=5 height=3
  [PASS] tb_dwt_2d_frame checked=34 mismatches=0
```

调试记录：

- 初始红灯为 `../rtl/dwt_2d_frame.sv` 缺失，证明 2D testbench/filelist 对目标 RTL 有效。
- 2D RTL 初版在 VCS 上直接通过三组 directed case；后续阶段 D 会把它纳入统一 regression，并可进一步改为从 `sw/vectors/` 自动读取更多 case。

### 阶段 D：VCS 回归

- [x] 建立 `sim/filelist.f`。
- [x] 建立 `sim/Makefile`。
- [x] 支持单 case 运行。
- [x] 支持多 case regression。
- [x] mismatch 时输出 band/坐标/期望/实际。
- [x] 记录仿真日志。

阶段 D 已添加代码：

| 文件 | 内容 |
|---|---|
| `sim/filelist.f` | 汇总当前 DWT RTL/testbench 源文件，作为统一 source inventory |
| `sim/Makefile` | 新增 `regression` 和 `list` 目标，区分 `compile_1d.log/run_1d.log`、`compile_2d.log/run_2d.log` |

阶段 D 实现说明：

- 单项运行仍使用 `make -C sim run_1d` 和 `make -C sim run_2d`。
- 统一回归入口为 `make -C sim regression`，内部执行 `clean -> run_1d -> clean -> run_2d`。
- VCS 运行不能并行复用同一个 `sim/csrc` 目录。之前并行跑 1D/2D 时出现 `rmapats.so` 和 SDB database 竞争，因此 regression 目标显式顺序执行。
- `sim/filelist.f` 用作源文件总览；当前 quick run 仍使用 `filelist_1d.f`、`filelist_2d.f`，避免不相关 top module 进入单项编译。
- mismatch 输出已经在 testbench 中实现：1D 打印 sample、actual、expected、`out_is_high`；2D 打印 sample、actual band/data、expected band/data。

阶段 D 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
红灯命令：
  make -C sim regression
红灯结果：
  make: *** 没有规则可制作目标“regression”。 停止。

绿灯命令：
  make -C sim regression
绿灯结果：
  [PASS] tb_dwt_1d_53 checked=25 mismatches=0
  [PASS] tb_dwt_2d_frame checked=34 mismatches=0
```

### 阶段 E：DC 综合

- [x] 建立 `syn/dc/run_dc.tcl`。
- [x] 建立 `syn/dc/constraints.sdc`。
- [x] 定位并支持 `NANGATE45_DB`。
- [x] 跑 `check_design` 和 `compile_ultra`。
- [x] 生成 timing/area/power/qor/constraint 报告。
- [x] 记录最大频率估计、面积和主要违例。

阶段 E 已添加代码：

| 文件 | 内容 |
|---|---|
| `syn/dc/Makefile` | 提供 `synth` 和 `clean` 目标，封装 `dc_shell -f run_dc.tcl` 并将日志写入 `syn/reports/dc.log` |
| `syn/dc/run_dc.tcl` | DC 综合主脚本，自动定位 Nangate45 DB、analyze/elaborate/link/compile、输出 report/DDC/mapped netlist/mapped SDC |
| `syn/dc/constraints.sdc` | 10ns 时钟、setup uncertainty、输入输出 delay、复位 false path、max fanout 约束 |
| `syn/dc/dwt_2d_frame_syn_top.sv` | DC-only 综合 wrapper，固定 `dwt_2d_frame` 参数为 `IN_W=12`、`OUT_W=12`、`MAX_W=5`、`MAX_H=3` |
| `.gitignore` | 忽略 `syn/reports/`、DC `alib-52`、SVF、日志和中间分析文件 |

阶段 E 实现说明：

- 综合 top 使用 `dwt_2d_frame_syn_top`，不是最终系统级 `dwt_top`。当前目的是验证 2D frame-based RTL 的可综合性和基础 PPA 趋势。
- 初始尝试按 `dwt_2d_frame` 默认 `MAX_W=8`、`MAX_H=8` 直接综合时，`compile_ultra` 耗时明显偏长；根因是 frame memory、row/column 中间结果和四子带缓存都会被映射成寄存器阵列。为建立稳定前端闭环，当前先固定到已验证的 `5x3` 最大 directed case。
- `NANGATE45_DB` 默认路径为 `/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db`，也可通过环境变量覆盖。
- `set_clock_uncertainty` 只作用于 setup。早期脚本把 0.2ns 同时作用于 hold，导致理想时钟下出现大量 hold violation；修正后 `report_constraint -all_violators` 显示无 violated constraints。
- `check_design` 分为 compile 前和 compile 后两份报告。compile 前存在 45 个 `LINT-1` undriven-cell warning，compile 后主报告无问题列表。
- 当前仍有若干可接受的前端提示：DesignWare synthetic library 自动加入提示、时钟高扇出提示、mapped Verilog 写出 assign/tran 提示。时钟高扇出与未做 CTS 有关，不作为本阶段阻塞项。

阶段 E 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
红灯命令：
  make -C syn/dc synth
红灯结果：
  make: *** syn/dc: 没有那个文件或目录。 停止。

调试记录：
  第一次创建 DC 脚本后，直接综合默认 8x8 frame RTL 可完成 analyze/elaborate/link，
  但 compile_ultra 阶段耗时过长，手动中断。
  之后增加 dwt_2d_frame_syn_top，将综合规模固定为 MAX_W=5、MAX_H=3。
  初版 SDC 产生 hold violation，根因为 setup/hold 共用 0.2ns uncertainty；
  改为 setup-only uncertainty 后约束报告收敛。

绿灯命令：
  make -C syn/dc clean && make -C syn/dc synth
绿灯结果：
  INFO: DC synthesis completed for dwt_2d_frame_syn_top
  report_constraint: This design has no violated constraints.
  report_timing: critical path length 2.76ns, setup slack 7.00ns at 10.00ns clock
  report_qor: setup violating paths 0, hold violating paths 0
  report_area: total cell area 11572.595930, cells 5814, sequential cells 1285
  report_power: total dynamic power 826.4378uW, leakage power 264.8832uW
```

综合输出文件：

```text
syn/reports/dc.log
syn/reports/dwt_2d_frame_syn_top.pre_compile.check_design.rpt
syn/reports/dwt_2d_frame_syn_top.check_design.rpt
syn/reports/dwt_2d_frame_syn_top.timing.rpt
syn/reports/dwt_2d_frame_syn_top.area.rpt
syn/reports/dwt_2d_frame_syn_top.power.rpt
syn/reports/dwt_2d_frame_syn_top.qor.rpt
syn/reports/dwt_2d_frame_syn_top.constraints.rpt
syn/reports/dwt_2d_frame_syn_top.ddc
syn/reports/dwt_2d_frame_syn_top.mapped.v
syn/reports/dwt_2d_frame_syn_top.mapped.sdc
```

这些输出文件是运行产物，默认不提交。后续若需要固定某次综合结果，可以单独建立 `reports/archive/` 或以 release artifact 方式保存。

### 阶段 F：RTL/DC warning 清理

- [x] 建立 DC 日志 warning 检查目标。
- [x] 复现 `VER-318` signed/unsigned warning 红灯。
- [x] 清理 `dwt_2d_frame.sv` 中 signed concat、part-select 和 update bias 的类型转换。
- [x] 重跑 2D VCS 功能验证。
- [x] 重跑 DC 综合并确认 `VER-318` 消失。
- [x] 记录剩余 DC warning 和处理结论。

阶段 F 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `rtl/dwt_2d_frame.sv` | 增加 signed `UPDATE_BIAS` 和 `sx_in()`，并用 `$signed(...)` 明确 `sx()`、`resize_to_out()` 的返回类型 |
| `syn/dc/Makefile` | 新增 `check_no_ver318` 目标，用于在综合后检查 `syn/reports/dc.log` 中是否仍存在 `VER-318` |
| `dwt_hardware_implementation_plan.md` | 新增阶段 F 清单和验证记录 |

阶段 F 实现说明：

- 红灯检查命令为 `make -C syn/dc check_no_ver318`，在旧 DC 日志上会列出 6 条 `VER-318` 并返回失败。
- `sx()` 的符号扩展结果显式转为 signed，避免 concat 表达式被 DC 视为 unsigned 后赋给 signed 返回值。
- `resize_to_out()` 对 signed 计算结果截位后显式 `$signed(...)`，避免 part-select 默认 unsigned。
- 输入加载路径改为 `sx_in(in_data)`，使 `image_mem` 写入路径的符号扩展规则与输出工作位宽函数化。
- update 阶段的 `+2` rounding bias 改为 signed localparam `UPDATE_BIAS`，避免 unsigned concat 参与 signed 加法。
- 剩余 DC warning 为 `UISN-40`、`TIM-134`、`VO-4`、`UI-74`：分别对应 DesignWare library 自动加入、未做 CTS 下的 clk 高扇出估计、mapped Verilog 中 assign/tran 写出提示、非交互终端提示；本阶段记录但不阻塞。

阶段 F 验证记录：

```text
日期：2026-06-16
分支：dwt-golden-model
红灯命令：
  make -C syn/dc check_no_ver318
红灯结果：
  dwt_2d_frame.sv:71  unsigned to signed assignment occurs. (VER-318)
  dwt_2d_frame.sv:75  signed to unsigned part selection occurs. (VER-318)
  dwt_2d_frame.sv:205 unsigned to signed assignment occurs. (VER-318)
  dwt_2d_frame.sv:247 signed to unsigned conversion occurs. (VER-318)
  dwt_2d_frame.sv:288 signed to unsigned conversion occurs. (VER-318)
  dwt_2d_frame.sv:335 signed to unsigned conversion occurs. (VER-318)

局部功能验证：
  make -C sim clean run_2d
结果：
  [PASS] tb_dwt_2d_frame checked=34 mismatches=0

绿灯命令：
  make -C syn/dc clean && make -C syn/dc synth && make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_2d_frame_syn_top
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

### 阶段 G：自动读取 golden vector 的 VCS 回归

- [x] 新增可复用 testbench 文件读取工具。
- [x] 新增 2D vector-driven testbench。
- [x] 支持从 `sw/vectors/*_meta.txt` 读取 `WIDTH/HEIGHT/IN_W/WORK_W` 和四子带尺寸。
- [x] 支持读取 `input.hex`、`ll/lh/hl/hh_exp.hex` 并打包为 `LL -> LH -> HL -> HH` 输出顺序。
- [x] 支持通过 plusarg 指定单 case 或 case list。
- [x] 在 `sim/Makefile` 中新增 `vcs_2d_vectors`、`run_2d_vectors`、`regression_vectors`。
- [x] 覆盖 `8x8`、`9x7`、`17x15` case。
- [x] mismatch 打印 case 名、band、坐标、线性 sample index、expected、actual，并限制前 32 个详细 mismatch，避免日志爆炸。

阶段 G 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `tb/file_io_utils.sv` | 新增 `dwt_file_io_utils` package，提供 meta 初始化和 `WIDTH/HEIGHT/LL_WIDTH/...` key-value 读取 |
| `tb/tb_dwt_2d_vectors.sv` | 新增 vector-driven 2D 自检 testbench，支持 `+CASE=` 单 case 和 `+CASE_LIST=` 多 case |
| `sim/filelist_2d_vectors.f` | 新增 vector-driven 2D 仿真源文件列表 |
| `sim/vector_cases.txt` | 新增默认回归 case list，启用 6 个已验证向量 |
| `sim/Makefile` | 新增 `vcs_2d_vectors`、`run_2d_vectors`、`regression_vectors` 目标 |
| `rtl/dwt_2d_frame.sv` | 修复奇数高度 `cfg_height=15` 时 `(cfg_height + 1'b1)` 位宽溢出导致 `low_h_q=0` 的问题 |
| `dwt_hardware_implementation_plan.md` | 更新阶段 G 实现说明和验证记录 |

阶段 G 实现说明：

- `tb_dwt_2d_vectors` 固定 `MAX_W=17`、`MAX_H=15`，当前覆盖 17x15 以内的功能回归；`64x64` 暂不启用，留给 line-based 或 SRAM wrapper 架构后再做前端规模验证。
- `+CASE=` 读取单个 case 前缀，例如 `../sw/vectors/case_002_random_8x8`；`+CASE_LIST=` 逐行读取 case 前缀，空行会跳过。
- 输出比较顺序为 `LL -> LH -> HL -> HH`，每个 band 内按 row-major 顺序比较。
- 17x15 首次回归出现大量 X，根因是 `cfg_height` 宽度为 4 bit，`15 + 1'b1` 在赋给 `low_h_q` 前已经按 4 bit 回绕为 0。已改为 `(cfg_height >> 1) + cfg_height[0]`，`cfg_width` 同步使用同样写法。

阶段 G 验收命令：

```bash
make -C sim clean run_2d_vectors VECTOR_CASE=../sw/vectors/case_002_random_8x8
make -C sim clean regression_vectors
```

阶段 G 验证记录：

```text
日期：2026-06-16
红灯命令：
  make -C sim run_2d_vectors CASE=../sw/vectors/case_002_random_8x8
红灯结果：
  make: *** 没有规则可制作目标“run_2d_vectors”。 停止。

单 case 绿灯命令：
  make -C sim clean run_2d_vectors VECTOR_CASE=../sw/vectors/case_002_random_8x8
结果：
  [PASS] tb_dwt_2d_vectors cases=1 checked=64 mismatches=0

多 case 绿灯命令：
  make -C sim clean regression_vectors
结果：
  [CASE] ../sw/vectors/case_000_zero_8x8 width=8 height=8
  [CASE] ../sw/vectors/case_001_checker_9x7 width=9 height=7
  [CASE] ../sw/vectors/case_002_random_8x8 width=8 height=8
  [CASE] ../sw/vectors/case_005_ramp_17x15 width=17 height=15
  [CASE] ../sw/vectors/case_006_impulse_corner_9x7 width=9 height=7
  [CASE] ../sw/vectors/case_007_constant_17x15 width=17 height=15
  [PASS] tb_dwt_2d_vectors cases=6 checked=764 mismatches=0
```

### 阶段 H：参数规模扩展和 DC wrapper 矩阵

- [x] 将 2D vector testbench 参数扩展到 `MAX_W=17`、`MAX_H=15`。
- [x] 启用 `case_005_ramp_17x15`、`case_007_constant_17x15`。
- [x] 明确 `case_004_random_64x64` 暂不纳入当前 frame-based DC/VCS 回归，保留给后续 line-based 或 SRAM wrapper 版本。
- [x] 新增 DC wrapper：`5x3`、`17x15` 两档，保留 `64x64` 为架构优化后的目标。
- [x] 将 DC 脚本改为可通过 `SYN_TOP`、`SYN_TOP_FILE`、`EXTRA_RTL` 和 `COMPILE_MODE` 选择 wrapper/source/compile 模式。
- [x] 将 `syn/reports/` 输出按 top 名区分，避免覆盖不同规模报告。
- [x] 汇总不同尺寸的 cell area、sequential cell count、critical path、warning。

阶段 H 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `syn/dc/dwt_2d_frame_syn_top_17x15.sv` | 新增中规模 DC-only wrapper，固定 `dwt_2d_frame` 为 `IN_W=12`、`OUT_W=12`、`MAX_W=17`、`MAX_H=15` |
| `syn/dc/run_dc.tcl` | 支持 `SYN_TOP`、`SYN_TOP_FILE`、`EXTRA_RTL`、`COMPILE_MODE`；报告文件统一使用 `${TOP}` 前缀 |
| `syn/dc/Makefile` | 新增 `synth_5x3`、`synth_17x15`、`synth_top`、`synth_matrix`，并让 `check_no_ver318` 检查所有 `*.dc.log` |
| `rtl/dwt_2d_frame.sv` | 修复 `low_w_q/low_h_q` 奇数尺寸计算的窄位宽加法溢出 |
| `dwt_hardware_implementation_plan.md` | 增加阶段 H 面积/时序对比和验证记录 |

阶段 H 验收命令：

```bash
make -C sim clean regression_vectors
make -C syn/dc clean synth_5x3 check_no_ver318
make -C syn/dc synth_17x15 check_no_ver318
```

阶段 H 验证记录：

```text
日期：2026-06-16
VCS 命令：
  make -C sim clean regression_vectors
结果：
  [PASS] tb_dwt_2d_vectors cases=6 checked=764 mismatches=0

DC 5x3 命令：
  make -C syn/dc clean synth_5x3
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_2d_frame_syn_top
  check_no_ver318 未匹配到 VER-318

DC 17x15 命令：
  make -C syn/dc synth_17x15
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_2d_frame_syn_top_17x15
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

阶段 H DC 结果对比：

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `dwt_2d_frame_syn_top` | `MAX_W=5, MAX_H=3` | `compile_ultra` | 2.67ns | 7.08ns | 11585.629931 | 5800 | 1286 | 无 violated constraints |
| `dwt_2d_frame_syn_top_17x15` | `MAX_W=17, MAX_H=15` | `compile` | 2.92ns | 6.84ns | 213542.936055 | 127968 | 21482 | 无 violated constraints |

说明：当前 frame-based RTL 使用寄存器数组模拟整帧缓存，`64x64` 直接 DC compile 可能耗时和面积都不具备参考价值。`64x64` 应先作为 VCS 功能规模目标，DC 目标建议等 V8 line-based 或 memory wrapper 后再启用。

### 阶段 I：`dwt_top` 顶层协议封装

- [x] 新建 `rtl/dwt_top.sv`，封装 `dwt_2d_frame`。
- [x] 输入接口增加 `cfg_start`、`in_sof`、`in_eol`、`in_eof`。
- [x] 输出接口统一为 `status_busy/status_done/status_error`。
- [x] 检查输入流位置：首样本要求 `in_sof=1`，每行最后一个样本要求 `in_eol=1`，最后一个样本要求 `in_eof=1`。
- [x] 正常流透传到 `dwt_2d_frame` 并保持输出顺序不变。
- [x] 异常流锁存 `status_error=1`，VCS 检查不对外输出错误数据。
- [x] 新增 DC top wrapper 对 `dwt_top` 综合。

阶段 I 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `rtl/dwt_top.sv` | 新增顶层封装，负责配置锁存、输入 `sof/eol/eof` 位置检查、错误锁存、输入零扩展、输出 ready/valid 透传 |
| `tb/tb_dwt_top.sv` | 新增顶层 directed testbench，覆盖正常 `2x2`、错误 `sof/eol/eof`、非法 `width=0` |
| `sim/filelist_top.f` | 新增顶层 VCS 源文件列表 |
| `syn/dc/dwt_top_syn_top.sv` | 新增 DC-only 顶层 wrapper，固定 `IN_W=8`、`WORK_W=12`、`MAX_W=17`、`MAX_H=15` |
| `sim/Makefile` | 新增 `vcs_top`、`run_top` 目标，`clean` 增加顶层仿真产物 |
| `syn/dc/Makefile` | 新增 `synth_top` 目标，通过 `EXTRA_RTL=rtl/dwt_top.sv` 传入顶层 RTL |
| `dwt_hardware_implementation_plan.md` | 增加阶段 I 顶层协议和 DC 综合验证记录 |

阶段 I 实现说明：

- `dwt_top` 使用 `cfg_start/cfg_width/cfg_height` 启动一帧，合法配置下打一拍 `frame_start_q` 给底层 `dwt_2d_frame`。
- 输入像素按 unsigned image 语义零扩展到 signed `WORK_W`，实现为 generate 分支的整体 `$signed(...)` 赋值，避免 DC 对 signed part-select 报 `VER-318`。
- `sof/eol/eof` 检查基于内部 `load_x_q/load_y_q`：首样本要求 `sof=1`，每行末尾要求 `eol=1`，最后一个样本要求 `eof=1`。
- 流错误后 `status_error` 锁存，并通过 `frame_out_ready = out_ready || error_active` 自动 drain 底层输出；对外 `out_valid` 被门控为 0，避免输出错误帧数据。
- `cfg_start` 在底层 busy 时会锁存为 `busy_start_error_q`，用于阻止运行中重配置。

阶段 I 验收命令：

```bash
make -C sim clean run_top
make -C syn/dc synth_top
make -C syn/dc check_no_ver318
```

阶段 I 验证记录：

```text
日期：2026-06-16
红灯命令：
  make -C sim run_top
红灯结果：
  make: *** 没有规则可制作目标“run_top”。 停止。

VCS 绿灯命令：
  make -C sim run_top
结果：
  [CASE] top_good_2x2
  [CASE] top_bad_sof
  [CASE] top_bad_eol
  [CASE] top_bad_eof
  [CASE] top_bad_cfg_zero_width
  [PASS] tb_dwt_top checked=5 mismatches=0

DC 红灯记录：
  dwt_top.sv:60 signed to unsigned part selection occurs. (VER-318)
修复：
  将输入零扩展改为 generate 分支整体 `$signed(...)` 赋值。

DC 绿灯命令：
  make -C syn/dc synth_top
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_top_syn_top
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

阶段 I DC 结果：

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `dwt_top_syn_top` | `IN_W=8, WORK_W=12, MAX_W=17, MAX_H=15` | `compile` | 2.92ns | 6.84ns | 213779.144060 | 128100 | 21506 | 无 violated constraints |

### 阶段 J：模块化拆分 frame memory 和 subband writer

- [x] 新建 `rtl/dwt_subband_writer.sv`，负责 `LL -> LH -> HL -> HH` row-major 输出、输出地址计数和空子带跳过。
- [x] 将 `dwt_subband_writer` 接入 `dwt_2d_frame.sv`，从主 DWT 状态机中移出输出 band/counter 逻辑。
- [x] 新建 `rtl/dwt_frame_mem.sv`，保留 banked 寄存器数组形式，作为后续 memory wrapper/line-based 重构的可综合模型入口。
- [x] 保持 `dwt_2d_frame` 外部接口不变，原有 directed 和 vector testbench 不修改期望数据。
- [x] DC 报告与拆分前比较：compile 完成、无 `VER-318`、无 violated constraints。
- [ ] 将 `image/row/subband` 全部内部数组替换为 `dwt_frame_mem` 端口化存储。该项涉及多读口和时序边界，保留到阶段 M 的 memory wrapper/line-based 架构中继续推进。

阶段 J 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `rtl/dwt_subband_writer.sv` | 新增输出 writer，内部维护 `band/x/y`，对外产生 memory 读地址、`out_valid/out_band/out_data` 和 `done_pulse` |
| `rtl/dwt_2d_frame.sv` | 移除内联输出 band 计数逻辑，改为在进入 `ST_OUTPUT` 时启动 `dwt_subband_writer` |
| `rtl/dwt_frame_mem.sv` | 新增 banked 可综合寄存器数组模型，作为后续完整 storage 抽离的统一接口模板 |
| `sim/filelist*.f` | 把 `dwt_subband_writer.sv` 加入 2D/vector/top 仿真源列表 |
| `syn/dc/run_dc.tcl` | 把 `dwt_subband_writer.sv` 加入 DC 默认 analyze 源列表 |

阶段 J 验收命令：

```bash
make -C sim clean regression
make -C sim clean regression_vectors
make -C syn/dc synth_5x3
make -C syn/dc check_no_ver318
```

阶段 J 验证记录：

```text
日期：2026-06-16
VCS directed 命令：
  make -C sim clean run_2d
结果：
  [PASS] tb_dwt_2d_frame checked=34 mismatches=0

VCS vector 命令：
  make -C sim clean regression_vectors
结果：
  [PASS] tb_dwt_2d_vectors cases=6 checked=764 mismatches=0

DC 命令：
  make -C syn/dc synth_5x3
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_2d_frame_syn_top
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

阶段 J DC 结果：

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `dwt_2d_frame_syn_top` | `MAX_W=5, MAX_H=3` | `compile_ultra` | 3.33ns | 6.43ns | 12115.501944 | 6285 | 1289 | 无 violated constraints |

说明：writer 模块化后，DWT 5x3 面积从阶段 H 的 11585.629931 增至 12115.501944，主要来自独立 writer 的控制寄存器和跳空子带逻辑；setup slack 仍有 6.43ns，前端约束未违例。

### 阶段 K：IDWT 软件和 RTL 反变换

- [x] 在 `sw/dwt53_model.py` 中补齐 `dwt53_inverse_2d`。
- [x] 增加软件测试：`dwt53_inverse_2d(dwt53_forward_2d(image)) == image`。
- [x] 在 `rtl/idwt_2d_frame.sv` 内以内联 1D inverse lifting 调度实现列逆变换和行逆变换。
- [x] 新增 `rtl/idwt_2d_frame.sv`，按列逆变换再行逆变换恢复图像。
- [x] 新增 VCS testbench，读取 DWT 四子带并比较恢复图像。
- [x] 新增 DC wrapper，确认 IDWT RTL 可综合。

阶段 K 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `sw/dwt53_model.py` | 新增 `dwt53_inverse_2d()`，并把 2D 正反重构加入 `--self-test` |
| `sw/test_dwt53_model.py` | 新增 1x1、2x2、5x3、9x7、17x15 的 2D 正反重构单元测试 |
| `rtl/idwt_2d_frame.sv` | 新增 frame-based IDWT RTL，加载 packed `LL/LH/HL/HH`，列逆恢复 `row_l/row_h`，行逆恢复 `image_mem` |
| `tb/tb_idwt_2d_vectors.sv` | 新增 vector-driven IDWT 自检 testbench，读取已有 DWT expected 子带并比较原始 `input.hex` |
| `sim/filelist_idwt_2d.f` | 新增 IDWT VCS 源文件列表 |
| `sim/Makefile` | 新增 `vcs_idwt_2d`、`run_idwt_2d` 目标 |
| `syn/dc/idwt_2d_frame_syn_top.sv` | 新增 DC-only IDWT wrapper，固定 `MAX_W=5`、`MAX_H=3` 做小规模综合 |
| `syn/dc/Makefile` | 新增 `synth_idwt_2d` 目标 |

阶段 K 实现说明：

- 软件 `dwt53_inverse_2d()` 先用 `LL/LH` 逆列变换恢复 `row_low`，再用 `HL/HH` 逆列变换恢复 `row_high`，最后逐行调用 `dwt53_inverse_1d()` 恢复原图。
- RTL `idwt_2d_frame` 采用与当前 DWT 一致的 frame-based 结构，便于直接复用现有向量和 DC 前端流程。
- IDWT 输入顺序与 DWT 输出顺序一致：`LL -> LH -> HL -> HH`，testbench 同时驱动 `in_band`，RTL 若发现 band 顺序不匹配会置 `error`。
- IDWT VCS 对输出按 row-major 与原始 `input.hex` 比较。输入图像为 8-bit unsigned，testbench 比较时零扩展到 12-bit signed 工作位宽。
- DC wrapper 先固定 `5x3`，用于验证 RTL 可综合性；17x15 IDWT 综合可在后续需要中等尺寸 PPA 对比时再启用。

阶段 K 验收命令：

```bash
python3 -m unittest discover -s sw
make -C sim clean run_idwt_2d
make -C syn/dc synth_idwt_2d
make -C syn/dc check_no_ver318
```

阶段 K 验证记录：

```text
日期：2026-06-16
软件红灯命令：
  python3 -m unittest discover -s sw
红灯结果：
  ImportError: cannot import name 'dwt53_inverse_2d'

软件绿灯命令：
  python3 -m unittest discover -s sw
结果：
  Ran 10 tests
  OK

VCS 红灯命令：
  make -C sim clean run_idwt_2d
红灯结果：
  Source file "../rtl/idwt_2d_frame.sv" cannot be opened

VCS 绿灯命令：
  make -C sim clean run_idwt_2d
结果：
  [CASE] ../sw/vectors/case_000_zero_8x8 width=8 height=8
  [CASE] ../sw/vectors/case_001_checker_9x7 width=9 height=7
  [CASE] ../sw/vectors/case_002_random_8x8 width=8 height=8
  [CASE] ../sw/vectors/case_005_ramp_17x15 width=17 height=15
  [CASE] ../sw/vectors/case_006_impulse_corner_9x7 width=9 height=7
  [CASE] ../sw/vectors/case_007_constant_17x15 width=17 height=15
  [PASS] tb_idwt_2d_vectors cases=6 checked=764 mismatches=0

DC 红灯记录：
  idwt_2d_frame.sv:83/90 出现 2 条 VER-318
修复：
  将截位函数改为 signed 窄位宽直接赋值，输出改为 always_comb 默认清零后赋 signed memory 值。

DC 绿灯命令：
  make -C syn/dc synth_idwt_2d
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for idwt_2d_frame_syn_top
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

阶段 K DC 结果：

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `idwt_2d_frame_syn_top` | `MAX_W=5, MAX_H=3` | `compile_ultra` | 2.88ns | 6.87ns | 11233.179908 | 5586 | 1286 | 无 violated constraints |

### 阶段 L：多级 2D DWT

- [x] 软件模型支持 `levels=2`，只对上一级 `LL` 继续分解。
- [x] 向量生成脚本输出多级子带 meta，明确每一级 `LL/LH/HL/HH` 尺寸和 packed 顺序。
- [x] RTL 新增固定 2-level wrapper `dwt_2d_multilevel`。本阶段暂不修改一级 `dwt_2d_frame` 接口，也不增加 runtime `cfg_levels`，避免扰动既有一级回归。
- [x] frame-based RTL 复用两套现有 2D DWT datapath：level1 处理原图，level2 只处理 `LL1`。
- [x] testbench 检查每一级输出数量、顺序和数据。
- [x] DC wrapper 固定 2-level、`MAX_W=5`、`MAX_H=5`，记录面积和时序变化。

阶段 L 已添加/修改代码：

| 文件 | 内容 |
|---|---|
| `sw/dwt53_model.py` | 新增 `dwt53_forward_multilevel_2d()`、`multilevel_subband_shapes()`、`write_multilevel_case_vectors()` |
| `sw/test_dwt53_model.py` | 新增 2-level packing、shape、vector 写文件单元测试 |
| `sw/gen_vectors.py` | 新增 `--cases multilevel`，生成 8x8、9x7、16x14、17x15 四个 2-level case |
| `sw/vectors/case_*_multilevel_*` | 新增 2-level golden vector，输出顺序为 `LL2/LH2/HL2/HH2/LH1/HL1/HH1` |
| `rtl/dwt_2d_multilevel.sv` | 新增固定 2-level frame-based wrapper，缓存 `LL1` 和一级细节，再将 `LL1` 喂入第二套 `dwt_2d_frame` |
| `tb/tb_dwt_2d_multilevel_vectors.sv` | 新增 multilevel vector-driven 自检 testbench，使用 3-bit band 编码检查七段 packed 输出 |
| `sim/filelist_2d_multilevel.f` | 新增 multilevel VCS 源文件列表 |
| `sim/multilevel_vector_cases.txt` | 新增 multilevel case list |
| `sim/Makefile` | 新增 `vcs_2d_multilevel`、`run_2d_multilevel` 目标 |
| `syn/dc/dwt_2d_multilevel_syn_top.sv` | 新增 DC-only 5x5 multilevel wrapper |
| `syn/dc/Makefile` | 新增 `synth_2d_multilevel` 目标，使用标准 `compile` |

阶段 L 实现说明：

- 软件多级 packed 顺序采用常见递归 LL 优先格式：最深层完整四子带 `LL2/LH2/HL2/HH2`，再输出父级细节 `LH1/HL1/HH1`。packed 总样本数仍等于原图 `width * height`。
- RTL wrapper 保持一级 `dwt_2d_frame` 不变。level1 输出时缓存 `LL1` 到 `ll1_mem`，将 `LH1/HL1/HH1` 写入最终输出缓存；level1 完成后启动 level2，输入 `LL1` 并把 level2 四子带写到最终输出缓存前段。
- `out_band` 在 multilevel wrapper 中扩展为 3-bit：`0=LL2`、`1=LH2`、`2=HL2`、`3=HH2`、`4=LH1`、`5=HL1`、`6=HH1`。
- VCS 调试中发现 multilevel wrapper 比一级模块多一拍内部 start 延迟，原 testbench 驱动方式会让第 0 个样本多保持一拍。已将 multilevel testbench 输入 driver 改为先稳定 `in_valid/in_data`，再在 `in_ready` 握手后推进下一个样本。
- DC 曾尝试 8x8 `compile_ultra`，但双 frame-based 寄存器阵列综合耗时偏长；本阶段把 DC wrapper 收敛为 5x5 标准 `compile` smoke test。17x15 多级功能覆盖仍由 VCS 完成。

阶段 L 验收命令：

```bash
python3 sw/gen_vectors.py --out sw/vectors --cases multilevel --seed 1
make -C sim clean run_2d_multilevel
make -C syn/dc clean synth_2d_multilevel
make -C syn/dc check_no_ver318
```

阶段 L 验证记录：

```text
日期：2026-06-17
软件红灯命令：
  python3 -m unittest discover -s sw
红灯结果：
  ImportError: cannot import name 'dwt53_forward_multilevel_2d'

软件绿灯命令：
  python3 -m unittest discover -s sw
  python3 sw/dwt53_model.py --self-test
结果：
  Ran 13 tests
  OK
  PASS: dwt53_model self-test

VCS 红灯命令：
  make -C sim clean run_2d_multilevel
红灯结果：
  Source file "../rtl/dwt_2d_multilevel.sv" cannot be opened

VCS 调试记录：
  初版 wrapper/testbench 在 checker_9x7 出现 mismatch，软件模拟确认实际等效输入流为前插一个旧 0。
  根因是 testbench 输入 driver 未覆盖 wrapper 额外 start 延迟；修复 driver 后保持输入数据到真实 ready/valid 握手完成。

VCS 绿灯命令：
  make -C sim clean run_2d_multilevel
结果：
  [CASE] ../sw/vectors/case_000_multilevel_zero_8x8 width=8 height=8 levels=2
  [CASE] ../sw/vectors/case_001_multilevel_checker_9x7 width=9 height=7 levels=2
  [CASE] ../sw/vectors/case_002_multilevel_random_16x14 width=16 height=14 levels=2
  [CASE] ../sw/vectors/case_003_multilevel_ramp_17x15 width=17 height=15 levels=2
  [PASS] tb_dwt_2d_multilevel_vectors cases=4 checked=606 mismatches=0

DC 命令：
  make -C syn/dc clean synth_2d_multilevel
  make -C syn/dc check_no_ver318
结果：
  INFO: DC synthesis completed for dwt_2d_multilevel_syn_top
  check_no_ver318 未匹配到 VER-318
  report_constraint: This design has no violated constraints.
  report_qor: setup violating paths 0, hold violating paths 0
```

阶段 L DC 结果：

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `dwt_2d_multilevel_syn_top` | `MAX_W=5, MAX_H=5, fixed 2-level` | `compile` | 2.55ns | 7.21ns | 47503.343500 | 23243 | 5029 | 无 violated constraints |

说明：多级版本当前为功能验证导向的 frame-based wrapper，包含两套一级 DWT datapath 以及 `LL1/final output` 缓存。5x5 DC 面积明显高于单级小尺寸 wrapper，属于预期结果；后续若面向真实资源优化，应优先推进阶段 M 的 line-based/memory wrapper 架构。

### 阶段 M：line-based 低缓存架构探索

阶段 M 拆成两步推进：

- M1：先去掉 `dwt_2d_frame` 中的完整输入帧缓存，改为每次只缓存当前输入行；列向变换和子带输出缓存仍保留 frame-based 结构，作为可综合、可回归的低风险中间版本。
- M2：继续把列向低频/高频数据改成 line-buffer 或端口化 memory wrapper，减少 `row_l/row_h/subband` 大数组，并明确奇数高度 flush 规则。

阶段 M1 已完成：

- [x] 新建 `rtl/dwt_2d_line.sv`，保留与 `dwt_2d_frame` 相同的配置、握手和输出语义。
- [x] 行方向使用当前行缓存 `row_in_mem[0:MAX_W-1]`，不再保存完整 `image_mem` 输入帧。
- [x] 输出仍按 `LL -> LH -> HL -> HH`，复用 `dwt_subband_writer` 保持外部顺序不变。
- [x] 新增 line-based VCS vector testbench，与软件 golden 输出逐点对齐。
- [x] 新增 DC 5x3 wrapper，对比同尺寸 frame-based 与 line-based 的寄存器数量、面积和时序。
- [ ] M2：列方向改为低频/高频 line-buffer 或端口化 memory wrapper，进一步降低 `row_l/row_h/LL/LH/HL/HH` 缓存。

阶段 M1 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt_2d_line.sv` | row-cache line-based 2D DWT；每行输入后立即执行行方向 split/predict/update，然后进入列方向变换和子带输出。 |
| `tb/tb_dwt_2d_line_vectors.sv` | 自动读取 `sw/vectors` golden case，对 `out_data/out_band` 做逐点自检；输入 driver 支持 `in_ready` 在行处理期间拉低。 |
| `sim/filelist_2d_line.f` | line-based VCS 文件清单。 |
| `sim/Makefile` | 新增 `vcs_2d_line`、`run_2d_line_vectors` 目标。 |
| `syn/dc/dwt_2d_line_syn_top.sv` | `MAX_W=5, MAX_H=3` 的 DC 小规模综合 wrapper。 |
| `syn/dc/Makefile` | 新增 `synth_2d_line` 综合目标。 |

实现说明：

- `dwt_2d_line` 的外部接口与 `dwt_2d_frame` 一致，便于后续替换和横向比较。
- `in_ready` 只在 `ST_LOAD_ROW` 拉高；一行输入完成后，模块会先处理该行的水平 lifting，再请求下一行。testbench 必须在 `in_ready=0` 时保持当前输入样本不丢失。
- 当前 M1 只删除完整输入帧 `image_mem`，仍保留 `row_l_mem/row_h_mem` 和四个子带缓存，因此它是 line-based 低缓存探索的第一步，不是最终流式架构。
- 奇数宽高的 symmetric extension 规则继续沿用软件 golden model：predict/update 的边界访问使用端点重复。

阶段 M1 VCS 验证记录：

```text
make -C sim clean run_2d_line_vectors

[CASE] ../sw/vectors/case_000_zero_8x8 width=8 height=8
[CASE] ../sw/vectors/case_001_checker_9x7 width=9 height=7
[CASE] ../sw/vectors/case_002_random_8x8 width=8 height=8
[CASE] ../sw/vectors/case_005_ramp_17x15 width=17 height=15
[CASE] ../sw/vectors/case_006_impulse_corner_9x7 width=9 height=7
[CASE] ../sw/vectors/case_007_constant_17x15 width=17 height=15
[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0
```

调试记录：初版 line testbench 沿用连续输入假设，在 `dwt_2d_line` 行处理期间没有正确保持 `in_data`，导致 checker case 的后续行输入整体错位。已将 driver 改为先预驱动当前样本，并且只有在 `in_ready` 握手成功后才推进 `in_idx`。

阶段 M1 DC 对比：

```bash
make -C syn/dc clean synth_5x3
make -C syn/dc synth_2d_line
make -C syn/dc check_no_ver318
```

| top | 参数 | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---:|---:|---:|---:|---:|---|
| `dwt_2d_frame_syn_top` | `MAX_W=5, MAX_H=3` | 3.33ns | 6.43ns | 12115.501944 | 6285 | 1289 | 无 violated constraints |
| `dwt_2d_line_syn_top` | `MAX_W=5, MAX_H=3` | 2.79ns | 6.97ns | 11162.157955 | 5722 | 1169 | 无 violated constraints |

资源变化：

- `Cell Area`：减少 953.343989，约 7.87%。
- `Number of cells`：减少 563，约 8.96%。
- `Sequential Cell Count`：减少 120，约 9.31%。
- DC 推断存储显示 frame 版本有 `image_mem_reg` 180 bit；line M1 版本改为 `row_in_mem_reg` 60 bit，因此在 5x3 wrapper 上先减少 120 bit 输入缓存。后续 M2 的主要空间来自继续处理 `row_l/row_h/subband` 缓存。

建议验收命令：

```bash
make -C sim clean run_2d_line_vectors
make -C syn/dc clean synth_2d_line check_no_ver318
```

阶段 M 通过标准：

```text
line-based VCS vector regression PASS
DC sequential cell count 相比同尺寸 frame-based 下降
记录新增控制复杂度和残留风险
```

### 阶段 N：CDF 9/7 定点前端版本

阶段 N 已完成一个前端可验证的 Q2.14 fixed-point CDF 9/7 版本。当前版本的目标是软硬件确定性一致和可综合性验证，暂不做浮点参考 PSNR/SSIM 质量评估。

- [x] 在软件模型中新增 fixed-point CDF 9/7，固定 Q 格式、舍入和截断规则。
- [x] 生成 9/7 专用 golden vector，并在 meta 中记录 `WAVELET/COEF_FRAC/ROUNDING/WORK_W`。
- [x] RTL 实现常数乘法 frame-based 版本，复用现有 `dwt_subband_writer` 输出顺序。
- [x] VCS testbench 对 fixed-point golden 做逐点严格一致比较；当前固定点 golden 与 RTL 的允许误差为 0。
- [x] DC wrapper 记录常数乘逻辑面积和 critical path。

阶段 N 定点规格：

| 项目 | 当前 N 阶段约定 |
|---|---|
| 小波 | CDF 9/7 lifting |
| 系数格式 | Q2.14，`COEF_FRAC=14` |
| `alpha` | `-25987`，约等于 `-1.586134342` |
| `beta` | `-868`，约等于 `-0.05298011854` |
| `gamma` | `14466`，约等于 `0.8829110762` |
| `delta` | `7266`，约等于 `0.4435068522` |
| `K` | `18835`，约等于 `1.149604398` |
| `K_INV` | `14252`，约等于 `1 / K` |
| 乘法舍入 | `signed_round_to_nearest`：正数加 `2^(F-1)`，负数加 `2^(F-1)-1` 后算术右移 |
| 中间/输出策略 | 每次 lifting 常数乘后回到整数工作位宽；当前 RTL `OUT_W=16`，最终按低 `OUT_W` bit 截断 |
| 边界 | split 后 `S/D` 序列端点重复 |
| 输出顺序 | `LL -> LH -> HL -> HH`，带 `out_band` |

阶段 N 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `sw/dwt97_model.py` | Q2.14 CDF 9/7 软件 golden model、self-test 和 vector writer。 |
| `sw/test_dwt97_model.py` | 覆盖 Q 常数、signed rounding、小尺寸 1D/2D golden 例子和 vector meta/hex 输出。 |
| `sw/gen_vectors.py`、`sw/test_gen_vectors.py` | 新增 `--cases cdf97`，生成 9/7 专用 vector case。 |
| `sw/vectors/case_000..003_dwt97_*` | 9/7 golden vectors，覆盖 zero 8x8、checker 9x7、random 8x8、ramp 17x15。 |
| `rtl/dwt_2d_97_frame.sv` | frame-based 9/7 正变换 RTL，行/列均执行 P1/U1/P2/U2/scale。 |
| `tb/tb_dwt_2d_97_vectors.sv` | 读取 9/7 vector list，按 `out_data/out_band` 逐点严格比较。 |
| `sim/filelist_2d_97.f`、`sim/vector_cases_97.txt`、`sim/Makefile` | 新增 `run_2d_97_vectors` VCS 目标。 |
| `syn/dc/dwt_2d_97_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_2d_97` DC 目标。 |

阶段 N 软件/VCS 验证记录：

```text
python3 -m unittest discover -s sw
Ran 19 tests ... OK

python3 sw/dwt97_model.py --self-test
PASS: dwt97_model self-test

make -C sim clean run_2d_97_vectors
[CASE] ../sw/vectors/case_000_dwt97_zero_8x8 width=8 height=8
[CASE] ../sw/vectors/case_001_dwt97_checker_9x7 width=9 height=7
[CASE] ../sw/vectors/case_002_dwt97_random_8x8 width=8 height=8
[CASE] ../sw/vectors/case_003_dwt97_ramp_17x15 width=17 height=15
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0
```

阶段 N DC 结果：

```bash
make -C syn/dc clean synth_2d_97 check_no_ver318
```

| top | 参数 | compile | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---|---:|---:|---:|---:|---:|---|
| `dwt_2d_97_syn_top` | `MAX_W=5, MAX_H=3, IN/OUT_W=16` | `compile_ultra` | 9.19ns | 0.57ns | 24873.926003 | 12010 | 1710 | 无 violated constraints |

说明：

- 9/7 版本使用多个常数乘法，5x3 小 wrapper 的面积约为同尺寸 5/3 frame baseline 的 2 倍量级，属于预期。
- N 阶段 critical path 已接近 10ns 约束，因此 N2 已优先对常数乘和 lift_add 写回路径插入 pipeline；后续若继续提高频率，可再考虑常数乘分级 shift-add 或更细粒度流水。
- 当前 N 阶段只验证正变换 fixed-point RTL 与 fixed-point golden 一致；浮点 9/7 的压缩质量、PSNR/SSIM 和 IDWT 97 不在本阶段范围内。

### 阶段 N2：CDF 9/7 pipeline 时序路径优化

阶段 N2 针对 `dwt_2d_97_syn_top` 的 DC critical path 做前端时序优化。N 阶段最差路径从 `y_q_reg` 出发，经过状态/地址选择、加法、Q2.14 常数乘、rounding 和 lift/writeback，最终写入 `hh_mem`，单周期逻辑深度为 9.19ns，距离 10ns 约束余量较小。

- [x] 建立 DC QoR 红线检查脚本，先用 N 阶段报告确认 `critical path > 7.50ns` 会失败。
- [x] 将 9/7 lifting/scale 的操作拆成 `prepare -> ST_MUL -> ST_WRITE` 三段。
- [x] 通过 `op_q` 记录当前行/列、P/U/scale 操作，通过 `pipe_base_q/pipe_value_q/pipe_coef_q/pipe_product_q` 保存跨周期操作数。
- [x] 保持 fixed-point 数值规则不变：乘法仍使用 Q2.14 signed round-to-nearest，scale 操作直接写乘积，lifting 操作写 `base + product`。
- [x] 重新跑 9/7 VCS vector regression 和 DC synthesis，记录 N/N2 QoR 对比。

阶段 N2 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt_2d_97_frame.sv` | 新增 `ST_MUL/ST_WRITE` 公共 pipeline 状态、`op_q` 操作枚举和 `pipe_*` 操作数寄存器；所有 P1/U1/P2/U2/scale 状态改为先准备操作数，再统一乘法和写回。 |
| `syn/dc/check_qor.py` | 解析 DC `report_qor` 中的 `Critical Path Length` 和 `Critical Path Slack`，按命令行阈值返回 PASS/FAIL。 |
| `syn/dc/Makefile` | 新增 `QOR_97_MAX_CRIT_NS ?= 7.50` 和 `check_2d_97_n2_qor` 目标，用于把 N2 时序优化固化成可复跑门禁。 |
| `dwt_hardware_implementation_plan.md` | 记录 N2 的设计动机、实现拆分、调试记录、QoR 对比和验收命令。 |

阶段 N2 TDD/调试记录：

```text
RED:
  make -C syn/dc check_2d_97_n2_qor
  FAIL: critical path 9.19ns > limit 7.50ns

调试:
  首版 pipeline VCS 出现 checker/random mismatch。根因是 ST_WRITE 复用
  advance_xy/advance_yx 时，非最后一个 sample 会保持当前 state；
  对 pipeline 后的状态机而言这会停留在 ST_WRITE，并重复使用旧乘积写回。
  修复方式是在每个 OP 写回分支调用 advance 前，先把 state_q 设回对应
  prepare 状态，最后一个 sample 的跨阶段跳转仍由 advance 或显式分支覆盖。

GREEN:
  make -C sim clean run_2d_97_vectors
  [PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0

  make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n2_qor
  PASS: critical path=6.09ns slack=3.68ns
```

阶段 N2 DC 对比：

| 版本 | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---:|---:|---:|---:|---:|---|
| N baseline | 9.19ns | 0.57ns | 24873.926003 | 12010 | 1710 | 无 violated constraints |
| N2 pipeline | 6.09ns | 3.68ns | 18612.285937 | 10378 | 1783 | 无 violated constraints |

说明：

- critical path 降低约 33.7%，setup slack 从 0.57ns 提升到 3.68ns，达到当前 N2 红线 `critical path <= 7.50ns`。
- cell area 降低约 25.2%，主要来自常数乘法/lift 写回逻辑被分周期复用；pipeline 控制寄存器使 sequential cell count 从 1710 增加到 1783。
- 同一组 9/7 vector 的仿真时间从 N 阶段约 40.895us 增至 N2 约 94.415us，属于以吞吐/延迟换时序余量的前端验证版本。
- N2 只改变运算调度，不改变 fixed-point golden 对齐规则；当前 VCS 仍要求 RTL 与 golden 完全逐点一致。

### 阶段 N3：CDF 9/7 乘法内部 partial-product pipeline

阶段 N3 继续针对 N2 后的 9/7 critical path 做更细粒度 pipeline。N2 的最差路径已经集中到 `pipe_coef_q -> pipe_product_q`，即 `mul_q14()` 内部的 22x17 乘法、rounding 和写入 `pipe_product_q`。N3 暂不改变常数乘法算法，而是把有符号乘法拆成低/高部分乘积和乘积合并两拍，作为进入 N4 shift-add 常系数乘法优化前的时序基线。

- [x] 新增 N3 QoR 红线：`critical path <= 5.50ns`。
- [x] 用 N2 报告确认 N3 QoR 目标会失败，形成红灯。
- [x] 将 Q2.14 17-bit signed coefficient 拆成 `coef_lo = {1'b0, coef[7:0]}` 和 `coef_hi = signed(coef[16:8])`。
- [x] `ST_MUL` 只计算两个较小部分乘积：`pipe_value_q * coef_lo`、`pipe_value_q * coef_hi`。
- [x] 新增 `ST_MUL_ACC`，把 `lo + (hi << 8)` 合并为完整乘积，再执行 Q2.14 rounding，写入 `pipe_product_q`。
- [x] 保持 `ST_WRITE` 规则不变：scale 直接写乘积，lifting 写 `base + product`。

阶段 N3 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt_2d_97_frame.sv` | 新增 `COEF_SPLIT/COEF_LO_W/COEF_HI_W/PART_W` 参数、`ST_MUL_ACC` 状态、`pipe_product_lo_q/pipe_product_hi_q` 部分乘积寄存器、`sx_part()` 和 `round_q14_product()`；原 `ST_MUL` 从完整乘法改为部分乘积阶段。 |
| `syn/dc/Makefile` | 新增 `QOR_97_N3_MAX_CRIT_NS ?= 5.50` 和 `check_2d_97_n3_qor` 目标。 |
| `dwt_hardware_implementation_plan.md`、`dwt_hardware_overall_flow.md` | 补充 N3 实现记录和 N4 常系数乘法优化任务说明。 |

阶段 N3 TDD/调试记录：

```text
RED:
  make -C syn/dc check_2d_97_n3_qor
  FAIL: critical path 6.09ns > limit 5.50ns

GREEN:
  make -C sim clean run_2d_97_vectors
  [PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0

  make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n3_qor
  PASS: critical path=5.27ns slack=4.49ns
```

阶段 N/N2/N3 DC 对比：

| 版本 | 主要调度 | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---:|---:|---:|---:|---:|---|
| N baseline | 单周期 lift/scale 写回 | 9.19ns | 0.57ns | 24873.926003 | 12010 | 1710 | 无 violated constraints |
| N2 pipeline | prepare/mul/write 三段 | 6.09ns | 3.68ns | 18612.285937 | 10378 | 1783 | 无 violated constraints |
| N3 partial-product pipeline | prepare/partial-mul/acc-round/write 四段 | 5.27ns | 4.49ns | 19030.703961 | 10569 | 1845 | 无 violated constraints |

说明：

- N3 相比 N2 critical path 继续降低约 13.5%，但 cell area 增加约 2.25%，sequential cell count 增加 62。
- N3 最差路径从 `pipe_product_lo_q_reg` 到 `pipe_product_q_reg`，主要是部分乘积合并、rounding 和截断逻辑，说明原始完整乘法长链已经被拆开。
- 9/7 vector regression 仿真时间从 N2 的约 94.415us 增至 N3 的约 121.175us，属于用额外 pipeline 周期换时序余量。
- N3 不改变 fixed-point 数值规则，也不改变当前仍使用乘法器的实现方式；它只是把乘法内部调度拆细。

### 阶段 N4：CDF 9/7 常系数乘法 CSD/shift-add 优化

阶段 N4 已把 N3 中仍然存在的常数乘法器替换为加减和移位网络。第一版采用并行 CSD helper，每个 op 直接选择一套组合 shift-add 表达式；该版本 VCS 功能正确，但 DC cell area 为 `19511.10`，高于 N3 的 `19030.70`，因此不作为最终实现。最终版本改为串行 CSD 累加引擎：每个周期处理一个 signed digit，复用一个累加加法器，在最后单独进入 rounding 状态，用吞吐/延迟换面积。

候选经典算法：

| 算法 | 思路 | 适用性 |
|---|---|---|
| CSD | Canonical Signed Digit，把常数表示成 `{-1,0,+1}` 稀疏位，减少非零项数量。 | 适合单个常数乘法，能直接生成 shift-add/sub 表达式。 |
| NAF | Non-Adjacent Form，相邻非零位不相邻，通常比普通二进制更少加法。 | 适合 signed 常数，生成逻辑简单，便于 Python 自动验证。 |
| MCM | Multiple Constant Multiplication，为多个常数共享部分移位和中间和。 | 适合 9/7 的 `alpha/beta/gamma/delta/K/K_INV` 多常数组合，可减少重复加法。 |
| Adder graph / RAG-n | 用图搜索寻找低 adder-depth 或低 adder-count 的常数乘网络。 | 适合在 N4 中探索面积/时序折中，但实现复杂度高于 CSD/NAF。 |
| Booth/modified Booth | 对乘数编码减少部分积。 | 更偏通用乘法器优化；如果常数固定，优先级低于 CSD/MCM。 |

N4 采用策略：

- [x] 用 Python 生成 CSD/NAF signed digit，并验证 `const_mult_shift_add(value, coef) == value * coef`。
- [x] 增加 N4 QoR gate：`critical path <= 5.50ns` 且 `cell area <= 19030.00`。
- [x] 尝试并行 CSD helper，确认功能正确但面积失败，记录为被淘汰方案。
- [x] 改为串行 CSD 累加：`ST_MUL` 清零 accumulator，`ST_MUL_ACC` 按 `mul_term_idx_q` 累加一项，`ST_MUL_ROUND` 做 Q2.14 rounding，`ST_WRITE` 复用原写回逻辑。
- [x] 保持 fixed-point rounding 和 subband 输出顺序不变。

六个 Q2.14 常数的 CSD/NAF 表达式：

| 常数 | Q2.14 | signed digit 表达式 |
|---|---:|---|
| `ALPHA` | `-25987` | `x - (x << 2) + (x << 7) + (x << 9) - (x << 11) + (x << 13) - (x << 15)` |
| `BETA` | `-868` | `-(x << 2) + (x << 5) + (x << 7) - (x << 10)` |
| `GAMMA` | `14466` | `(x << 1) + (x << 7) - (x << 11) + (x << 14)` |
| `DELTA` | `7266` | `(x << 1) - (x << 5) + (x << 7) - (x << 10) + (x << 13)` |
| `K` | `18835` | `-x + (x << 2) + (x << 4) - (x << 7) + (x << 9) + (x << 11) + (x << 14)` |
| `K_INV` | `14252` | `-(x << 2) - (x << 4) - (x << 6) - (x << 11) + (x << 14)` |

阶段 N4 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `sw/csd_const_mult.py` | 新增 CSD/NAF term 生成、shift-add 常系数乘法和表达式格式化工具。 |
| `sw/test_csd_const_mult.py` | 新增 6 个 9/7 Q2.14 常数的 term 重构、非相邻非零项和随机/边界值 bit-exact 测试。 |
| `rtl/dwt_2d_97_frame.sv` | 移除 N3 的 `pipe_product_lo_q/pipe_product_hi_q` 部分乘积路径；新增 `pipe_product_full_q`、`mul_term_idx_q`、`ST_MUL_ROUND`、CSD term table 和串行 accumulator。 |
| `syn/dc/check_qor.py` | 新增 `--max-cell-area` 参数，支持用 QoR report 做面积门禁。 |
| `syn/dc/Makefile` | 新增 `QOR_97_N4_MAX_CRIT_NS`、`QOR_97_N4_MAX_CELL_AREA` 和 `check_2d_97_n4_qor`。 |
| `dwt_hardware_implementation_plan.md`、`dwt_hardware_overall_flow.md` | 补充 N4 实现过程、数据通路、控制逻辑和 QoR 对比。 |

阶段 N4 TDD/调试记录：

```text
RED:
  python3 -m unittest sw/test_csd_const_mult.py
  ModuleNotFoundError: No module named 'csd_const_mult'

  make -C syn/dc check_2d_97_n4_qor
  FAIL: cell area 19030.70 > limit 19030.00

并行 CSD 尝试:
  make -C sim clean run_2d_97_vectors
  [PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0

  make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n4_qor
  FAIL: cell area 19511.10 > limit 19030.00

GREEN:
  python3 -m unittest discover -s sw
  Ran 22 tests in 6.403s
  OK

  make -C sim clean run_2d_97_vectors
  [PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0
  $finish at simulation time 263895000 ps

  make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n4_qor
  PASS: critical path=4.88ns slack=4.88ns cell_area=17857.91
```

阶段 N/N2/N3/N4 DC 对比：

| 版本 | 主要调度 | critical path | setup slack | cell area | cells | sequential cells | constraint |
|---|---|---:|---:|---:|---:|---:|---|
| N baseline | 单周期 lift/scale 写回 | 9.19ns | 0.57ns | 24873.926003 | 12010 | 1710 | 无 violated constraints |
| N2 pipeline | prepare/mul/write 三段 | 6.09ns | 3.68ns | 18612.285937 | 10378 | 1783 | 无 violated constraints |
| N3 partial-product pipeline | prepare/partial-mul/acc-round/write 四段 | 5.27ns | 4.49ns | 19030.703961 | 10569 | 1845 | 无 violated constraints |
| N4 serial CSD accumulator | prepare/init/term-acc/round/write 多周期 | 4.88ns | 4.88ns | 17857.909943 | 10099 | 1811 | 无 violated constraints |

说明：

- N4 串行 CSD 相比 N3 cell area 减少 `1172.794018`，约 `6.16%`；leaf cell count 减少 `470`，sequential cell count 减少 `34`。
- N4 critical path 从 N3 的 `5.27ns` 降到 `4.88ns`，最差路径为 `op_q_reg[0] -> pipe_product_full_q_reg[38]` 的 CSD term 选择与累加路径。
- 9/7 vector regression 仿真时间从 N3 的约 `121.175us` 增至 N4 的约 `263.895us`，这是串行常系数乘法引入的预期延迟代价。
- N4 仍不改变 fixed-point 数值规则，VCS 输出与 golden vector 逐点一致。

建议验收命令：

```bash
python3 -m unittest discover -s sw
make -C sim clean run_2d_97_vectors
make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n4_qor
```

阶段 N 通过标准：

```text
软件 fixed-point 9/7 输出稳定可复现
RTL 输出误差不超过 meta 中记录的阈值
DC compile 完成并记录面积/时序
N2 QoR 红线检查 PASS
N3 QoR 红线检查 PASS
N4 QoR 红线检查 PASS
```

### 阶段 N5：5/3 与 9/7 完整 line-based 流式架构

阶段 N5 的目标是把当前 5/3 M1 row-cache 版本和 9/7 frame-based N4 版本继续推进为真正的 line-based 流式架构。N5 不再要求输出严格保持 `LL -> LH -> HL -> HH` 的整子带 packed 顺序，而是允许硬件按数据可用时序交错输出，并用 `out_band` 标记所属子带。testbench 负责按 band 和 band-local index 重排后与 golden vector 比较。

为什么先改变验证方式：

- 如果继续强制 `LL -> LH -> HL -> HH` 输出，硬件仍必须缓存完整四个子带，line-based 的存储优势会被抵消。
- 真实流式列向 DWT 会在低频/高频列结果可用时输出，天然可能交错 `LL/LH/HL/HH`。
- 当前 `tb_dwt_2d_line_vectors` 直接用全局 `out_idx` 比较 packed golden 顺序，无法验证未来交错输出，因此 N5.1 先解耦 testbench 输出顺序假设。

N5 分阶段任务：

- [x] N5.1：line-based testbench 支持 `out_band` 交错输出，按 band-local counter 重排比较 golden。
- [x] N5.2a：实现并验证 5/3 单列纵向 line-buffer processor，锁定 `N=1..6` 边界 flush 与低/高频交错输出。
- [x] N5.2b1：实现并验证 5/3 column processor 阵列化 wrapper，支持 row-low/row-high 两类路径映射到 `LL/LH` 或 `HL/HH`。
- [x] N5.2b2：新增独立 `dwt_2d_53_line_stream` 顶层，把 5/3 row lifting 接入 column array，并去掉 `row_l_mem/row_h_mem/LL/LH/HL/HH` 全帧数组。
- [x] N5.2b3：把默认 `run_2d_line_vectors`/`synth_2d_line` 入口切换到 `dwt_2d_53_line_stream`，保留 M1 版本为回归基线。
- [x] N5.3：实现并验证 9/7 单列 line-buffer column processor，复用 N4 serial CSD 乘法核心。
- [x] N5.4：新增/更新 VCS + DC gate，分别记录 5/3 line、9/7 column 与 frame/N4 基线的面积、寄存器和 critical path 对比。
- [x] N5.4b：将 9/7 单列 processor 扩展为多列 column array。
- [x] N5.4c：接入 9/7 2D line-based 顶层，完成行方向 9/7 streaming 调度与两个 column array 的连接。
- [x] N5.5：更新 `dwt_hardware_algorithm_document.md` 和 `dwt_hardware_overall_flow.md`，记录完整 line-based 数据通路、边界 flush 和输出协议。

N5.1 设计细节：

| 项 | 设计 |
|---|---|
| 输出协议 | `out_valid/out_ready/out_data/out_band` 保持不变；未来允许 `out_band` 任意合法交错。 |
| golden 存储 | 仍读取 `*_ll_exp.hex`、`*_lh_exp.hex`、`*_hl_exp.hex`、`*_hh_exp.hex` 并按 packed buffer 保存。 |
| 比较方式 | testbench 为每个 band 维护独立计数器，`actual(out_band, band_count[out_band])` 对比对应 band 的 golden offset。 |
| 完成条件 | 总输出数等于 `width * height`，且每个 band 的输出数等于 meta 中的子带尺寸。 |
| 兼容性 | 当前 M1 packed 输出也应继续 PASS，因为 packed 顺序只是交错比较规则的一种合法输出顺序。 |

N5.2/N5.3 后续实现约束：

- 不再用 full-frame `row_l_mem/row_h_mem/ll_mem/lh_mem/hl_mem/hh_mem` 作为主数据缓存。
- 允许保留少量行缓冲、列状态寄存器和小 FIFO，用于 5/3/9/7 边界 flush 和 ready/valid 解耦。
- 奇数高度必须明确定义最后一个 low row/high row 的 flush 时机。
- 5/3 与 9/7 都必须继续与 fixed-point golden vector 逐点一致；9/7 不改变 Q2.14 和 signed rounding 规则。

N5 初始验收命令：

```bash
make -C sim clean run_2d_line_vectors
make -C syn/dc clean synth_2d_line check_no_ver318
```

N5.2a 5/3 单列 line-buffer 设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt53_col_line_buffer.sv` |
| 输入 | 单列按 y 方向顺序输入，`cfg_length` 指定列高度，`in_valid/in_ready` 握手。 |
| 输出 | 单流 `out_valid/out_ready/out_data/out_is_high/out_index`；`out_is_high=0` 表示列低频，`out_is_high=1` 表示列高频。 |
| 缓存 | 只保留 `open_low`、`raw_high`、`prev_high` 和 3-entry 输出队列，不保存整列或整帧数组。 |
| 边界 flush | `N=1` 直接输出 low；偶数长度最后一个 high 使用最后一个 low 复制；奇数长度最后一个 low 使用上一 high 复制完成 update。 |
| 顶层集成方向 | 对 row-low 列阵列输出 `LL/LH`，对 row-high 列阵列输出 `HL/HH`；按 x 顺序轮询即可保持每个 band 的 row-major 顺序。 |

N5.2a 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt53_col_line_buffer.sv` | 新增 5/3 单列纵向 line-buffer processor，实现 predict/update、奇偶长度 flush 和小输出队列。 |
| `tb/tb_dwt53_col_line_buffer.sv` | 新增自检 testbench，覆盖长度 1 到 6、负数样本、偶/奇长度边界，并在输入输出重叠期间逐拍检查。 |
| `sim/filelist_dwt53_col_line_buffer.f`、`sim/Makefile` | 新增 `run_dwt53_col_line_buffer` VCS 目标。 |
| `syn/dc/dwt53_col_line_buffer_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_dwt53_col_line_buffer` DC/Nangate45 综合目标。 |

N5.2a VCS 验证记录：

```text
make -C sim clean run_dwt53_col_line_buffer

[PASS] tb_dwt53_col_line_buffer cases=6 checked=21 mismatches=0
$finish at simulation time 955000 ps
```

N5.2a DC 验证记录：

```text
make -C syn/dc clean synth_dwt53_col_line_buffer check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt53_col_line_buffer_syn_top.qor.rpt

dwt53_col_line_buffer_syn_top:
  critical path: 2.19ns
  setup slack:   6.57ns
  cell area:     1380.806024
  cells:         702
  seq cells:     105
  constraint:    no violated constraints
  VER-318:       none
```

N5.2b1 5/3 多列 column array 设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt53_col_line_array.sv` |
| 组成 | 内部实例化 `MAX_COLS` 个 `dwt53_col_line_buffer`，每个处理一列。 |
| 输入路由 | `in_col` 指定当前输入属于哪一列；顶层按 row-major 输入时，array 将样本送入对应列处理器。 |
| 输出仲裁 | 在 ready 的列输出中按 `(out_is_high, out_y, out_x)` 选择，保证每个 band 内部保持 row-major 顺序。 |
| band 映射 | `cfg_base_band=0` 时 `low/high -> LL/LH`；`cfg_base_band=2` 时 `low/high -> HL/HH`。 |
| 集成方向 | 后续 2D 顶层对行方向产生的 row-low 和 row-high 分别使用该 array，或复用同一 array 分两遍处理。 |

N5.2b1 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt53_col_line_array.sv` | 新增多列 column array，封装输入列路由、列输出仲裁、band/x/y 元数据生成。 |
| `tb/tb_dwt53_col_line_array.sv` | 新增自检 testbench，覆盖 `base_band=0` 的 `LL/LH` 路径和 `base_band=2` 的 `HL/HH` 路径。 |
| `sim/filelist_dwt53_col_line_array.f`、`sim/Makefile` | 新增 `run_dwt53_col_line_array` VCS 目标。 |
| `syn/dc/dwt53_col_line_array_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_dwt53_col_line_array` DC/Nangate45 综合目标。 |

N5.2b1 VCS 验证记录：

```text
make -C sim clean run_dwt53_col_line_array

[PASS] tb_dwt53_col_line_array cases=2 mismatches=0
$finish at simulation time 565000 ps
```

N5.2b1 DC 验证记录：

```text
make -C syn/dc clean synth_dwt53_col_line_array check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt53_col_line_array_syn_top.qor.rpt

dwt53_col_line_array_syn_top:
  critical path: 2.42ns
  setup slack:   6.34ns
  cell area:     5425.868090
  cells:         2889
  seq cells:     400
  constraint:    no violated constraints
  VER-318:       none
```

N5.2b2 5/3 full line-stream 顶层设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt_2d_53_line_stream.sv` |
| 输入缓存 | 只缓存当前输入行 `row_in_mem`，不保存完整输入帧。 |
| 行方向缓存 | 只保存当前行的 `row_l_cur/row_h_cur`，行方向 split/predict/update 完成后立即喂给列阵列。 |
| 列方向 | 两个 `dwt53_col_line_array` 分别处理 row-low (`LL/LH`) 和 row-high (`HL/HH`)。 |
| 输出 | `out_data/out_band` 接口保持不变；内部输出可能在输入期间产生，因此 testbench 已改为输入/输出并行监控。 |
| 存储变化 | 新顶层不再包含 `row_l_mem/row_h_mem/ll_mem/lh_mem/hl_mem/hh_mem` 全帧数组。 |
| 兼容策略 | 旧 `dwt_2d_line` 作为 M1 row-cache 基线保留；N5.2b3 后默认 line-based VCS/DC 入口指向新顶层。 |

N5.2b2 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt_2d_53_line_stream.sv` | 新增 full line-stream 5/3 2D 顶层，行方向当前行处理，列方向接入两个 column array。 |
| `sim/filelist_2d_53_line_stream.f`、`sim/Makefile` | 新增 `run_2d_53_line_stream_vectors` VCS 目标，复用 line vector checker。 |
| `tb/tb_dwt_2d_line_vectors.sv` | DUT 名称支持宏定义；checker 改为输入/输出并行监控，兼容真正 streaming 输出。 |
| `syn/dc/dwt_2d_53_line_stream_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_2d_53_line_stream` DC/Nangate45 综合目标。 |

N5.2b2 VCS 验证记录：

```text
make -C sim clean run_2d_53_line_stream_vectors

[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0
$finish at simulation time 29055000 ps
```

N5.2b2 DC 验证记录：

```text
make -C syn/dc clean synth_2d_53_line_stream check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt_2d_53_line_stream_syn_top.qor.rpt

dwt_2d_53_line_stream_syn_top:
  critical path: 2.94ns
  setup slack:   6.82ns
  cell area:     9703.946114
  cells:         5155
  seq cells:     761
  constraint:    no violated constraints
  VER-318:       none
```

N5.2b3 默认入口切换：

| 入口 | N5.2b3 后含义 |
|---|---|
| `make -C sim run_2d_line_vectors` | 默认 5/3 line-based 回归，编译 `dwt_2d_53_line_stream`。 |
| `make -C sim run_2d_line_m1_vectors` | 旧 M1 row-cache baseline 回归，仍编译 `dwt_2d_line`。 |
| `make -C sim run_2d_53_line_stream_vectors` | 显式 full line-stream 回归入口，保留用于和 N5.2b2 记录对齐。 |
| `make -C syn/dc synth_2d_line` | 默认 5/3 line-based 综合，转到 `dwt_2d_53_line_stream_syn_top`。 |
| `make -C syn/dc synth_2d_line_m1` | 旧 M1 row-cache baseline 综合，仍使用 `dwt_2d_line_syn_top`。 |
| `make -C syn/dc synth_2d_53_line_stream` | 显式 full line-stream 综合入口。 |

N5.2b3 修改代码：

| 文件 | 说明 |
|---|---|
| `sim/Makefile` | 默认 `vcs_2d_line/run_2d_line_vectors` 使用 `+define+DWT_2D_LINE_DUT=dwt_2d_53_line_stream` 和 line-stream filelist；新增 `vcs_2d_line_m1/run_2d_line_m1_vectors`。 |
| `syn/dc/Makefile` | 默认 `synth_2d_line` 调用 `synth_2d_53_line_stream`；新增 `synth_2d_line_m1` 保留旧 M1 综合入口。 |

N5.2b3 验收命令：

```text
make -C sim clean run_2d_line_vectors
make -C sim run_2d_line_m1_vectors
make -C syn/dc clean synth_2d_line check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt_2d_53_line_stream_syn_top.qor.rpt
make -C syn/dc synth_2d_line_m1 check_no_ver318
```

N5.2b3 验证记录：

```text
make -C sim clean run_2d_line_vectors
[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0
$finish at simulation time 29055000 ps

make -C sim run_2d_line_m1_vectors
[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0
$finish at simulation time 39455000 ps

make -C syn/dc clean synth_2d_line check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt_2d_53_line_stream_syn_top.qor.rpt
PASS: critical path=2.94ns slack=6.82ns

make -C syn/dc synth_2d_line_m1 check_no_ver318
```

N5.2b3 QoR 对比：

| 入口 | 综合 top | critical path | setup slack | cell area | cells | seq cells | constraint |
|---|---|---:|---:|---:|---:|---:|---|
| 默认 `synth_2d_line` | `dwt_2d_53_line_stream_syn_top` | 2.94ns | 6.82ns | 9703.946114 | 5155 | 761 | no violated constraints |
| M1 baseline `synth_2d_line_m1` | `dwt_2d_line_syn_top` | 2.79ns | 6.97ns | 11162.157955 | 5722 | 1169 | no violated constraints |

默认入口切换后，在当前 5x3 DC wrapper 上，full line-stream 顶层相对 M1 baseline 的 cell area 约下降 `13.06%`，sequential cells 约下降 `34.90%`。该对比只代表本机 Nangate45 前端综合趋势，尚不代表真实 SRAM 宏或后端 signoff 结果。

N5.3 9/7 单列 column processor 设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt97_col_line_buffer.sv` |
| 输入 | 单列按 y 方向顺序输入，`cfg_length` 指定列高度，`in_valid/in_ready` 握手。 |
| 输出 | 单流 `out_valid/out_ready/out_data/out_is_high/out_index`；当前先按 low 序列再 high 序列输出，后续 array 可继续用 `out_is_high/out_index` 仲裁。 |
| 算法 | 与 `sw/dwt97_model.py` 和 `dwt_2d_97_frame.sv` 一致：split 后执行 P1/U1/P2/U2/scale，边界为 split 序列端点重复。 |
| 乘法 | 复用 N4 serial CSD/NAF term table 和 Q2.14 signed round-to-nearest，不引入通用乘法器。 |
| 缓存边界 | 只保存单列拆分后的 low/high 序列和乘法流水寄存器；不保存完整 2D frame 或四个最终子带。 |
| 后续集成 | N5.4b 可在该单列 processor 上封装 9/7 多列 column array，再接入 9/7 2D line-based 顶层。 |

N5.3 新增代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt97_col_line_buffer.sv` | 新增 9/7 单列 column processor，包含 P1/U1/P2/U2/scale 调度、CSD serial accumulator 和 low/high 输出阶段。 |
| `tb/tb_dwt97_col_line_buffer.sv` | 新增自检 testbench，覆盖长度 1 到 6 以及 `mixed8`，期望值由 `sw/dwt97_model.py` 生成。 |
| `sim/filelist_dwt97_col_line_buffer.f`、`sim/Makefile` | 新增 `run_dwt97_col_line_buffer` VCS 目标。 |
| `syn/dc/dwt97_col_line_buffer_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_dwt97_col_line_buffer` DC/Nangate45 综合目标。 |

N5.3 TDD/验证记录：

```text
RED:
make -C sim clean run_dwt97_col_line_buffer
Error-[SFCOR] Source file "../rtl/dwt97_col_line_buffer.sv" cannot be opened

GREEN:
make -C sim clean run_dwt97_col_line_buffer
[PASS] tb_dwt97_col_line_buffer cases=7 checked=29 mismatches=0
$finish at simulation time 9155000 ps

make -C syn/dc synth_dwt97_col_line_buffer check_dwt97_col_line_qor
python3 syn/dc/check_qor.py syn/reports/dwt97_col_line_buffer_syn_top.qor.rpt
PASS: critical path=4.57ns slack=5.19ns cell_area=4618.56
```

N5.3 DC QoR：

| 综合 top | critical path | setup slack | cell area | cells | seq cells | constraint |
|---|---:|---:|---:|---:|---:|---|
| `dwt97_col_line_buffer_syn_top` | 4.57ns | 5.19ns | 4618.558106 | 2566 | 374 | no violated constraints |

说明：DC wrapper 使用 `MAX_LEN=8`，与 VCS directed test 中的最长 `mixed8` case 对齐。

N5.4 QoR gate：

| gate | 检查内容 | 默认门限 |
|---|---|---|
| `check_2d_53_line_qor` | `dwt_2d_53_line_stream_syn_top.qor.rpt` | critical path <= 4.00ns，cell area <= 10500 |
| `check_dwt97_col_line_qor` | `dwt97_col_line_buffer_syn_top.qor.rpt` | critical path <= 5.50ns，cell area <= 5000 |
| `check_dwt97_col_line_array_qor` | `dwt97_col_line_array_syn_top.qor.rpt` | critical path <= 5.80ns，cell area <= 15500 |
| `check_2d_97_line_qor` | `dwt_2d_97_line_stream_syn_top.qor.rpt` | critical path <= 5.50ns，cell area <= 23000 |
| `check_2d_97_n4_qor` | `dwt_2d_97_syn_top.qor.rpt` | critical path <= 5.50ns，cell area <= 19030 |
| `check_n5_line_qor` | 聚合上述五个 QoR gate | 五者均需 PASS |

N5.4 推荐复跑命令：

```text
make -C sim clean run_2d_line_vectors
make -C sim run_dwt97_col_line_buffer
make -C sim run_dwt97_col_line_array
make -C sim run_2d_97_line_stream_vectors
make -C syn/dc clean synth_2d_line synth_dwt97_col_line_buffer synth_dwt97_col_line_array synth_2d_97 synth_2d_97_line_stream check_no_ver318 check_n5_line_qor
```

N5.4b 9/7 多列 column array 设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt97_col_line_array.sv` |
| 组成 | 内部实例化 `MAX_COLS` 个 `dwt97_col_line_buffer`，每列独立执行 Q2.14 CDF 9/7 lifting。 |
| 输入路由 | `in_col` 指定输入样本所属列，顶层按 row-major 输入时将样本送入对应列处理器。 |
| 输出仲裁 | 与 5/3 array 保持一致，按 `(out_is_high, out_y, out_x)` 选择 ready 的列输出，保证每个 band 内 row-major 顺序。 |
| band 映射 | `cfg_base_band=0` 时 `low/high -> LL/LH`；`cfg_base_band=2` 时 `low/high -> HL/HH`。 |
| 当前范围 | 已完成纵向多列 array；N5.4c 已将其接入完整 2D 9/7 line 顶层。 |

N5.4b 新增代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt97_col_line_array.sv` | 新增 9/7 多列 column array，封装输入列路由、列输出仲裁、band/x/y 元数据生成。 |
| `tb/tb_dwt97_col_line_array.sv` | 新增自检 testbench，覆盖 `LL/LH`、`HL/HH` 两类 base band，以及长度 8 的混合符号 case。 |
| `sim/filelist_dwt97_col_line_array.f`、`sim/Makefile` | 新增 `run_dwt97_col_line_array` VCS 目标。 |
| `syn/dc/dwt97_col_line_array_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_dwt97_col_line_array` 和 `check_dwt97_col_line_array_qor`。 |

N5.4b TDD/验证记录：

```text
RED:
make -C sim clean run_dwt97_col_line_array
Error-[SFCOR] Source file "../rtl/dwt97_col_line_array.sv" cannot be opened

GREEN:
make -C sim clean run_dwt97_col_line_array
[PASS] tb_dwt97_col_line_array cases=3 checked=46 mismatches=0
$finish at simulation time 5925000 ps

DC:
make -C syn/dc synth_dwt97_col_line_array check_no_ver318 check_dwt97_col_line_array_qor
PASS: critical path=4.62ns slack=5.14ns cell_area=13997.72
```

N5.4b DC QoR：

| 综合 top | 参数 | critical path | setup slack | cell area | cells | seq cells | constraint |
|---|---|---:|---:|---:|---:|---:|---|
| `dwt97_col_line_array_syn_top` | `MAX_COLS=3, MAX_LEN=8` | 4.62ns | 5.14ns | 13997.718319 | 7843 | 1128 | no violated constraints |

N5.4c 9/7 full line-stream 2D 顶层设计：

| 项 | 设计 |
|---|---|
| 模块 | `rtl/dwt_2d_97_line_stream.sv` |
| 输入缓存 | 只缓存当前输入行 `row_in_mem`，不保存完整输入 frame。 |
| 行方向 | 当前行拆成 `row_l_cur/row_h_cur` 后执行 9/7 P1/U1/P2/U2/scale，常数乘法复用 N4 serial CSD accumulator。 |
| 列方向 | 两个 `dwt97_col_line_array` 分别处理 row-low (`LL/LH`) 与 row-high (`HL/HH`)。 |
| 输出 | 顶层对两路 column array 做 ready/valid mux；checker 按 `out_band` 分带重排，因此允许 `LL/LH/HL/HH` 随数据可用交错输出。 |
| 存储变化 | 不再使用 9/7 frame 顶层中的 `image_mem/row_l_mem/row_h_mem/ll/lh/hl/hh` 全帧数组；列阵列内部仍按列保存 low/high 序列和 CSD 状态，用于完成纵向 lifting。 |

N5.4c 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `rtl/dwt_2d_97_line_stream.sv` | 新增 9/7 full line-stream 2D 顶层，行方向当前行处理，列方向接入两个 9/7 column array。 |
| `tb/tb_dwt_2d_97_vectors.sv` | 支持 `DWT_2D_97_DUT` 宏；checker 改为输入/输出并行监控并按 band-local counter 比较 golden。 |
| `sim/filelist_2d_97_line_stream.f`、`sim/Makefile` | 新增 `run_2d_97_line_stream_vectors` VCS 目标。 |
| `syn/dc/dwt_2d_97_line_stream_syn_top.sv`、`syn/dc/Makefile` | 新增 `synth_2d_97_line_stream` 和 `check_2d_97_line_qor`；`check_n5_line_qor` 聚合新 gate。 |

N5.4c TDD/验证记录：

```text
兼容性验证：
make -C sim clean run_2d_97_vectors
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0

RED:
make -C sim clean run_2d_97_line_stream_vectors
Error-[SFCOR] Source file "../rtl/dwt_2d_97_line_stream.sv" cannot be opened

GREEN:
make -C sim clean run_2d_97_line_stream_vectors
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0
$finish at simulation time 151415000 ps

DC:
make -C syn/dc synth_2d_97_line_stream check_no_ver318 check_2d_97_line_qor
PASS: critical path=4.51ns slack=5.25ns cell_area=21177.59
```

N5.4c DC QoR：

| 综合 top | 参数 | critical path | setup slack | cell area | constraint |
|---|---|---:|---:|---:|---|
| `dwt_2d_97_line_stream_syn_top` | `MAX_W=5, MAX_H=3, IN/OUT_W=16` | 4.51ns | 5.25ns | 21177.59 | no violated constraints |

N5.1 新增/修改代码：

| 文件 | 说明 |
|---|---|
| `tb/tb_dwt_2d_line_vectors.sv` | 新增 `band_expected_offset()`、`band_expected_size()` 和每 band 独立输出计数；checker 不再假设全局 packed 输出顺序。 |
| `dwt_hardware_implementation_plan.md`、`dwt_hardware_overall_flow.md`、`dwt_hardware_algorithm_document.md` | 新增 N5 完整 line-based 目标、交错输出协议和当前 N5.1 进展记录。 |

N5.1 VCS 验证记录：

```text
make -C sim clean run_2d_line_vectors

[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0
$finish at simulation time 39455000 ps
```

N5.1 DC 基线验证记录：

```text
make -C syn/dc clean synth_2d_line check_no_ver318

dwt_2d_line_syn_top:
  critical path: 2.79ns
  setup slack:   6.97ns
  cell area:     11162.157955
  cells:         5722
  seq cells:     1169
  constraint:    no violated constraints
```

## 9. 里程碑和验收

| 里程碑 | 产物 | 验收标准 |
|---|---|---|
| M1 | 软件 golden model | 所有软件自测 PASS |
| M2 | 1D RTL + testbench | VCS 1D 回归 PASS |
| M3 | 2D frame-based RTL | VCS 2D 回归 PASS |
| M4 | DC 综合脚本 | `check_design/link/compile` 完成并生成报告 |
| M5 | DC warning 清理 | `check_no_ver318` PASS，VCS/DC 回归保持 PASS |
| M6 | Vector-driven VCS | 自动读取 `sw/vectors` 并完成多 case 回归 |
| M7 | 参数化 DC 矩阵 | 小/中尺寸 wrapper 均完成前端综合并生成对比报告 |
| M8 | 顶层协议封装 | `dwt_top` 正常/异常流 VCS PASS，DC top compile PASS |
| M9 | 模块化 frame RTL | 拆分后 directed/vector regression PASS，DC 无新增严重问题 |
| M10 | IDWT | 正反变换链路 VCS PASS，IDWT DC compile PASS |
| M11 | 多级 DWT | 2-level golden vector VCS PASS，DC compile PASS |
| M12 | Line-based | 支持 `out_band` 交错流式输出，分带重排后与 golden 一致，DC 资源趋势改善 |
| M13 | CDF 9/7 | fixed-point 逐点一致，VCS/DC 前端通过，N2/N3/N4 QoR 红线 PASS |
| M14 | 实现报告 | 汇总仿真、面积、时序、问题和下一步 |

每个里程碑完成后建议记录：

```text
日期
commit id
运行命令
测试 case 数量
PASS/FAIL 摘要
遗留问题
下一步动作
```

## 10. 风险和处理策略

| 风险 | 表现 | 处理 |
|---|---|---|
| 边界规则不一致 | RTL 与 golden mismatch | 先用 `N=1..5` 一维 case 定位 |
| signed 右移错误 | 负数高频不一致 | RTL 显式 `$signed(...) >>> shift` |
| 奇数尺寸地址错误 | 子带数量或 packed 偏移错误 | 单独覆盖 `17x15`、`9x7` |
| 寄存器数组面积过大 | DC area 极高 | 标记为前端验证限制，后续换 SRAM wrapper |
| Nangate45 路径差异 | DC 无法 link | 脚本提供本机默认路径，并支持 `NANGATE45_DB` 环境变量覆盖 |
| timing violation | DC timing failed | 记录路径，后续增加 pipeline 或拆分状态 |
| VCS/Verdi 环境差异 | 波形 dump 失败 | dump 默认关闭，只保留日志比对 |

## 11. 扩展优先级和边界

后续扩展建议按风险从低到高推进：

| 优先级 | 阶段 | 原因 |
|---:|---|---|
| 1 | N5/N6：memory wrapper 与 line-stream 优化 | 5/3 与 9/7 full line-stream 顶层已完成，下一步重点是 SRAM wrapper、列缓存边界、吞吐/面积折中 |
| 2 | J/M：frame memory 完整端口化 | 需要与 line-based 或 SRAM wrapper 一起定义多读口/时序边界 |
| 3 | N6：CDF 9/7 MCM/质量评估 | N4 已完成 serial CSD；后续重点是 MCM/adder graph 资源优化和浮点质量对比 |

已完成的 G/H/I/J/K/L/M1/N/N2/N3/N4 阶段后续作为回归基线维护，不再列为下一步开发优先级。

本项目继续保持前端边界：

- VCS 是功能正确性验收入口。
- DC + Nangate45 是可综合性和基础 PPA 趋势入口。
- 不引入后端时钟树、版图、寄生、门级后仿和 signoff。
- `64x64` 及更大尺寸的 DC compile 只有在 line-based 或 memory wrapper 后才作为硬指标。
- frame-based 寄存器数组版本的大尺寸 area 只作为趋势参考，不作为芯片面积估计。

## 12. 执行命令索引

软件阶段：

```bash
python3 sw/dwt53_model.py --self-test
python3 sw/dwt97_model.py --self-test
python3 sw/gen_vectors.py --out sw/vectors --cases basic,random,odd
python3 sw/gen_vectors.py --out sw/vectors --cases multilevel --seed 1
python3 sw/gen_vectors.py --out sw/vectors --cases cdf97 --seed 1
```

VCS 阶段：

```bash
make -C sim vcs_1d
make -C sim run_1d
make -C sim vcs_2d
make -C sim regression
make -C sim run_2d_vectors VECTOR_CASE=../sw/vectors/case_002_random_8x8
make -C sim regression_vectors
make -C sim run_top
make -C sim run_idwt_2d
make -C sim run_2d_multilevel
make -C sim run_2d_line_vectors
make -C sim run_2d_97_vectors
make -C sim run_2d_97_line_stream_vectors
```

DC 阶段：

```bash
make -C syn/dc synth
make -C syn/dc synth_5x3
make -C syn/dc synth_17x15
make -C syn/dc synth_top
make -C syn/dc synth_idwt_2d
make -C syn/dc synth_2d_multilevel
make -C syn/dc synth_2d_line
make -C syn/dc synth_2d_97
make -C syn/dc synth_2d_97_line_stream
make -C syn/dc synth_matrix
make -C syn/dc check_no_ver318
make -C syn/dc check_2d_97_n2_qor
make -C syn/dc check_2d_97_n3_qor
make -C syn/dc check_2d_97_n4_qor
make -C syn/dc check_2d_97_line_qor
make -C syn/dc check_n5_line_qor
```

后续阶段目标命令：

```bash
# 阶段 N5 line-stream 回归
make -C sim run_2d_line_vectors
make -C sim run_2d_97_line_stream_vectors
make -C syn/dc synth_2d_line
make -C syn/dc synth_2d_97_line_stream check_2d_97_line_qor

# 阶段 N4（常系数乘法 CSD/shift-add 资源优化）
make -C sim run_2d_97_vectors
make -C syn/dc synth_2d_97 check_2d_97_n4_qor
```

这些后续命令在对应阶段实现前作为目标接口记录。已实现命令必须保持可运行；若迁移环境中的 Nangate45 DB 路径不同，可在运行 DC 前先设置 `NANGATE45_DB`。
