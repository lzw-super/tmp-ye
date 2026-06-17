# DWT 硬件设计实现文档

整理日期：2026-06-16  
关联文档：[dwt_hardware_algorithm_document.md](dwt_hardware_algorithm_document.md)  
目标：在正式硬件化设计前，先完成软件算法功能验证，再按可综合 RTL 的方式实现 CDF 5/3 2D DWT，并通过 VCS 前端仿真和 Design Compiler + Nangate45 工艺库完成前端综合检查。

## 1. 实现范围

第一版只实现工程闭环所需的最小硬件版本：

- 小波类型：CDF 5/3 lifting。
- 处理模式：一级 2D DWT。
- 数据流：先采用 frame-based 结构，行变换和列变换分阶段完成。
- 输入数据：默认 8-bit unsigned image，内部扩展为 signed 工作位宽。
- 输出数据：`LL/LH/HL/HH` 四个子带，使用 signed 工作位宽保存。
- 边界策略：与算法文档一致，采用 symmetric extension 在拆分后的 `S/D` 序列上表现为端点重复。
- 验证目标：RTL 输出逐点等于软件 golden model。
- 综合目标：只做 DC 前端综合，不做布局布线、STA signoff、功耗 signoff、DFT、形式验证和后仿。

本版本不包含：

- CDF 9/7 定点乘法版本。
- 多级 DWT。
- line-based 流式低缓存架构。
- AXI/DDR/DMA 系统集成。
- SRAM compiler 宏单元实例化。

这些内容可以在一级 frame-based 5/3 版本通过后再扩展。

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
│   ├── dwt_frame_mem.sv
│   └── dwt_subband_writer.sv
├── tb/
│   ├── tb_dwt_1d_53.sv
│   ├── tb_dwt_2d_frame.sv
│   └── file_io_utils.sv
├── sim/
│   ├── filelist.f
│   └── Makefile
└── syn/
    ├── dc/
    │   ├── run_dc.tcl
    │   └── constraints.sdc
    └── reports/
```

如果项目暂时只需要文档和实验脚本，也可以先不创建完整目录；但文件清单应按这个结构规划，避免后续 RTL、testbench、综合脚本混在同一层。

## 3. 总体开发流程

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

每一阶段必须有明确的输入、输出和验收标准。不要在软件模型未锁定时开始写复杂 RTL，否则后续仿真 mismatch 很难定位。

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

当前 `syn/dc/run_dc.tcl` 使用综合 wrapper `dwt_2d_frame_syn_top` 作为 top。该 wrapper 固定 `dwt_2d_frame` 参数为 `IN_W=12`、`OUT_W=12`、`MAX_W=5`、`MAX_H=3`，用于匹配当前 VCS 已验证的 `5x3` directed case，并避免早期 frame-based 寄存器数组在 DC 中过度膨胀。

脚本主要流程：

```tcl
set TOP dwt_2d_frame_syn_top

set DEFAULT_NANGATE45_DB "/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db"
# 若环境变量 NANGATE45_DB 存在，则优先使用环境变量。

set_app_var search_path [list "$PROJECT_ROOT/rtl" "$SCRIPT_DIR"]
set_app_var target_library [list $NANGATE45_DB]
set_app_var link_library [concat "*" $target_library]

analyze -format sverilog [list \
    "$PROJECT_ROOT/rtl/dwt_pkg.sv" \
    "$PROJECT_ROOT/rtl/dwt_2d_frame.sv" \
    "$SCRIPT_DIR/dwt_2d_frame_syn_top.sv" \
]

elaborate $TOP
current_design $TOP
link
uniquify
check_design > "$REPORT_DIR/${TOP}.pre_compile.check_design.rpt"

source "$SCRIPT_DIR/constraints.sdc"

compile_ultra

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

`pre_compile.check_design.rpt` 用于观察 elaboration 后的结构问题；`check_design.rpt` 是 compile 后最终检查结果。当前 DC 运行中，pre-compile 会报告 45 个 undriven-cell lint，compile 后主 `check_design.rpt` 无问题列表。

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

## 9. 里程碑和验收

| 里程碑 | 产物 | 验收标准 |
|---|---|---|
| M1 | 软件 golden model | 所有软件自测 PASS |
| M2 | 1D RTL + testbench | VCS 1D 回归 PASS |
| M3 | 2D frame-based RTL | VCS 2D 回归 PASS |
| M4 | DC 综合脚本 | `check_design/link/compile` 完成并生成报告 |
| M5 | DC warning 清理 | `check_no_ver318` PASS，VCS/DC 回归保持 PASS |
| M6 | 实现报告 | 汇总仿真、面积、时序、问题和下一步 |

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

## 11. 后续扩展路线

一级 frame-based 5/3 版本通过后，再考虑：

1. 增加 IDWT，用于端到端无损重构验证。
2. 增加多级 DWT，只对上一级 `LL` 继续分解。
3. 将 frame memory 替换为 SRAM wrapper。
4. 设计 line-based 流式架构，降低整帧缓存。
5. 增加 CDF 9/7 定点版本，用于有损压缩质量评估。
6. 补充形式等价、门级仿真和后端实现流程。

## 12. 第一版执行命令草案

软件阶段：

```bash
python3 sw/dwt53_model.py --self-test
python3 sw/gen_vectors.py --out sw/vectors --cases basic,random,odd
```

VCS 阶段：

```bash
make -C sim vcs_1d
make -C sim run_1d
make -C sim vcs_2d
make -C sim regression
```

DC 阶段：

```bash
make -C syn/dc synth
make -C syn/dc check_no_ver318
```

这些命令是当前工程已实现的主要入口；若迁移环境中的 Nangate45 DB 路径不同，可在运行 DC 前先设置 `NANGATE45_DB`。
