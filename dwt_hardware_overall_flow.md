# DWT 硬件整体实现流程说明

整理日期：2026-06-17

关联文档：

- [dwt_hardware_algorithm_document.md](dwt_hardware_algorithm_document.md)
- [dwt_hardware_implementation_plan.md](dwt_hardware_implementation_plan.md)

本文档用于描述当前工程中已经实现的 DWT 硬件结构、数据通路、控制逻辑、验证入口和综合入口。本文不是新需求计划，而是对当前 RTL 代码状态的架构说明。

当前实现仍限定在前端验证范围内：VCS 功能仿真和 Design Compiler + Nangate45 前端综合。工程没有进入 SRAM 宏替换、后端布局布线、门级后仿、DFT 或 signoff STA。

## 1. 当前硬件实现总览

当前工程以 CDF 5/3 2D DWT 为主线，逐步扩展出 stream 顶层封装、IDWT、多级 DWT、line-based M1 版本、5/3 与 9/7 full line-stream 独立顶层和 CDF 9/7 定点版本。

2026-06-18 归档状态：N5 line-based 主线已覆盖 5/3 和 9/7 两类变换；9/7 路径包含 `dwt97_col_line_buffer`、`dwt97_col_line_array` 和 `dwt_2d_97_line_stream`，并具备对应 VCS/DC 前端验证入口。

整体开发闭环如下：

```text
Python golden model
  -> 生成 sw/vectors golden vector
  -> VCS testbench 读取 vector
  -> RTL 逐点输出 LL/LH/HL/HH
  -> testbench 比较 RTL 与 golden
  -> Design Compiler 前端综合
  -> 记录 timing/area/qor/constraint
```

当前主要 RTL 文件：

| 文件 | 当前职责 |
|---|---|
| `rtl/dwt_pkg.sv` | 定义 `LL/LH/HL/HH` band 编码。 |
| `rtl/dwt_1d_53.sv` | batch 型 1D CDF 5/3 正变换，用于一维算法和 RTL 验证。 |
| `rtl/dwt_2d_frame.sv` | 当前 CDF 5/3 一级 2D DWT 主实现，采用 frame-based 行列分阶段结构。 |
| `rtl/dwt_subband_writer.sv` | 统一按 `LL -> LH -> HL -> HH` 和 row-major 顺序输出四个子带。 |
| `rtl/dwt_top.sv` | stream 协议封装，检查 `sof/eol/eof`，内部实例化 `dwt_2d_frame`。 |
| `rtl/idwt_2d_frame.sv` | CDF 5/3 2D 反变换，实现 `IDWT(DWT(x)) == x` 的前端闭环。 |
| `rtl/dwt_2d_multilevel.sv` | 固定 2-level DWT wrapper，两级均复用 `dwt_2d_frame`。 |
| `rtl/dwt_2d_line.sv` | line-based M1 baseline，只缓存当前输入行，行变换后再进入列方向处理。 |
| `rtl/dwt53_col_line_buffer.sv` | N5 单列纵向 5/3 line-buffer 单元，用少量状态保存 open low/raw high/prev high。 |
| `rtl/dwt53_col_line_array.sv` | N5 多列纵向阵列，把 row-low/row-high 流映射为 `LL/LH` 或 `HL/HH`。 |
| `rtl/dwt_2d_53_line_stream.sv` | N5.2b2 独立 5/3 full line-stream 顶层，当前行变换后直接喂列阵列。 |
| `rtl/dwt97_col_line_buffer.sv` | N5.3 单列纵向 9/7 column processor，复用 Q2.14 serial CSD 常系数乘法。 |
| `rtl/dwt97_col_line_array.sv` | N5.4b 多列纵向 9/7 column array，把 row-low/row-high 流映射为 `LL/LH` 或 `HL/HH`。 |
| `rtl/dwt_2d_97_line_stream.sv` | N5.4c 独立 9/7 full line-stream 顶层，当前行 9/7 lifting 后直接喂两个 9/7 column array。 |
| `rtl/dwt_2d_97_frame.sv` | Q2.14 CDF 9/7 定点正变换，N4 版本已改为 serial CSD 常系数乘法。 |
| `rtl/dwt_frame_mem.sv` | banked 寄存器数组存储模板，作为后续 memory wrapper/SRAM wrapper 的入口参考。 |

当前综合 wrapper 文件位于 `syn/dc/`，每个 wrapper 固定一个小规模参数组合，用于确认 RTL 可综合性和基础 PPA 趋势。

## 2. 公共数据格式和尺寸规则

### 2.1 子带尺寸

输入图像尺寸为 `width x height`。硬件内部统一计算：

```text
low_w  = ceil(width  / 2)
high_w = floor(width / 2)
low_h  = ceil(height / 2)
high_h = floor(height / 2)
```

四个子带逻辑尺寸：

| 子带 | 尺寸 | 含义 |
|---|---|---|
| `LL` | `low_w x low_h` | 行低频、列低频 |
| `LH` | `low_w x high_h` | 行低频、列高频 |
| `HL` | `high_w x low_h` | 行高频、列低频 |
| `HH` | `high_w x high_h` | 行高频、列高频 |

奇数尺寸通过 `ceil/floor` 自然处理。例如 `9x7` 输入对应 `low_w=5/high_w=4`、`low_h=4/high_h=3`。当 `high_w` 或 `high_h` 为 0 时，相关高频子带为空，控制逻辑会跳过对应状态或 writer 输出段。

### 2.2 边界规则

当前 RTL 与软件 golden model 对齐到 split 后序列的端点重复规则：

```text
edge(seq, index < 0)      = seq[0]
edge(seq, index >= len)   = seq[len-1]
edge(seq, valid index)    = seq[index]
```

RTL 中没有单独的 `edge()` 函数，而是在读相邻样本时显式判断：

```text
right = (idx + 1 < len) ? seq[idx + 1] : seq[len - 1]
left  = (idx == 0)     ? seq[0]       : seq[idx - 1]
```

### 2.3 位宽和符号

CDF 5/3 主路径：

- 输入在 `dwt_top` 中从 unsigned image zero-extend 到 signed `WORK_W`。
- `dwt_2d_frame` 和 `dwt_2d_line` 默认使用 `OUT_W` 保存中间和最终子带。
- 5/3 内部计算使用 `CALC_W = OUT_W + 3`，用于 predict/update 的临时加法。
- update 使用 bias `+2` 后算术右移 2 位，与软件 golden 的整数规则对齐。

CDF 9/7 路径：

- `dwt_2d_97_frame` 使用 signed fixed-point 常数，系数格式为 Q2.14。
- 常数位宽 `COEF_W=17`，乘法临时位宽 `PROD_W=CALC_W+COEF_W`。
- 乘法采用 signed round-to-nearest：正数加 `2^(F-1)`，负数加 `2^(F-1)-1` 后算术右移。
- 每次 lifting 或 scale 后写回整数 `OUT_W`，与 `sw/dwt97_model.py` 的 fixed-point golden 对齐。

## 3. 公共握手和配置接口

多数 core 级模块使用下面的简化控制接口：

```text
start + cfg_width/cfg_height
in_valid / in_ready / in_data
out_valid / out_ready / out_data / out_band
done / busy / error
```

通用约定：

- `start` 在 `IDLE` 或 `DONE` 状态有效，用于锁存配置并启动一帧。
- `cfg_width/cfg_height` 必须非 0，且不超过 `MAX_W/MAX_H`。
- `in_ready` 只在加载输入阶段拉高。
- `out_valid` 只在输出阶段由 core 或 `dwt_subband_writer` 拉高。
- `done` 表示当前帧处理完毕；若配置错误，部分模块会直接进入 `DONE` 并置 `error`。
- `busy` 在 `IDLE/DONE` 之外为 1。

`dwt_top` 在 core 接口外增加了 stream 边界标记：

```text
cfg_start
in_sof / in_eol / in_eof
status_busy / status_done / status_error
```

`dwt_top` 会检查输入像素位置是否与 `sof/eol/eof` 一致。出现配置错误、忙时再次启动、输入边界标记错误或内部 frame core error 时，`status_error` 拉高，并屏蔽正常输出。

## 4. CDF 5/3 2D Frame-Based 主数据通路

`rtl/dwt_2d_frame.sv` 是当前最核心的 CDF 5/3 2D 正变换实现。它先完整加载一帧，再按行方向和列方向分阶段处理。

### 4.1 存储结构

主要寄存器数组：

| 数组 | 逻辑用途 |
|---|---|
| `image_mem[y][x]` | 输入图像缓存。 |
| `row_l_mem[y][x]` | 行方向 DWT 后的低频序列。 |
| `row_h_mem[y][x]` | 行方向 DWT 后的高频序列。 |
| `ll_mem[y][x]` | 最终 `LL` 子带。 |
| `lh_mem[y][x]` | 最终 `LH` 子带。 |
| `hl_mem[y][x]` | 最终 `HL` 子带。 |
| `hh_mem[y][x]` | 最终 `HH` 子带。 |

数据流示意：

```text
in_data
  -> image_mem
  -> row split: even samples -> row_l_mem, odd samples -> row_h_mem
  -> row predict/update
  -> column split on row_l_mem -> ll_mem/lh_mem
  -> column predict/update for LL/LH
  -> column split on row_h_mem -> hl_mem/hh_mem
  -> column predict/update for HL/HH
  -> dwt_subband_writer
  -> out_data/out_band
```

### 4.2 行方向 5/3 lifting

每一行先按偶/奇下标拆分：

```text
row_l[x] = image[2*x]
row_h[x] = image[2*x + 1]
```

然后执行 predict：

```text
row_h[x] = row_h[x] - ((row_l[x] + edge(row_l, x+1)) >>> 1)
```

再执行 update：

```text
row_l[x] = row_l[x] + ((edge(row_h, x-1) + edge(row_h, x) + 2) >>> 2)
```

`ST_ROW_SPLIT` 以 `low_w x height` 范围遍历；`ST_ROW_PREDICT` 以 `high_w x height` 范围遍历；`ST_ROW_UPDATE` 以 `low_w x height` 范围遍历。

### 4.3 列方向 5/3 lifting

列方向分两条路径处理：

1. 对 `row_l_mem` 做列方向 DWT，得到 `LL/LH`。
2. 对 `row_h_mem` 做列方向 DWT，得到 `HL/HH`。

`row_l_mem` 的列拆分：

```text
ll[y][x] = row_l[2*y][x]
lh[y][x] = row_l[2*y+1][x]
```

随后执行列方向 predict/update：

```text
lh[y][x] = lh[y][x] - ((ll[y][x] + edge(ll, y+1)[x]) >>> 1)
ll[y][x] = ll[y][x] + ((edge(lh, y-1)[x] + edge(lh, y)[x] + 2) >>> 2)
```

`row_h_mem` 的列拆分和更新方式相同，只是输出数组换成 `HL/HH`：

```text
hl[y][x] = row_h[2*y][x]
hh[y][x] = row_h[2*y+1][x]
```

### 4.4 主状态机

`dwt_2d_frame` 的主要状态：

```text
ST_IDLE
  -> ST_LOAD
  -> ST_ROW_SPLIT
  -> ST_ROW_PREDICT
  -> ST_ROW_UPDATE
  -> ST_COL_L_SPLIT
  -> ST_COL_L_PREDICT
  -> ST_COL_L_UPDATE
  -> ST_COL_H_SPLIT
  -> ST_COL_H_PREDICT
  -> ST_COL_H_UPDATE
  -> ST_OUTPUT
  -> ST_DONE
```

控制逻辑中有两个通用遍历任务：

| 任务 | 遍历顺序 | 典型用途 |
|---|---|---|
| `advance_xy(max_x, max_y, next_state)` | 先 x 后 y | 行方向处理、按 row-major 加载/输出。 |
| `advance_yx(max_y, max_x, next_state)` | 先 y 后 x | 列方向处理。 |

这两个任务负责递增 `x_q/y_q`，并在当前二维范围结束后跳转到 `next_state`。当 `next_state == ST_OUTPUT` 时，还会触发 `writer_start_q`，启动统一输出模块。

### 4.5 空高频子带处理

当 `high_w == 0` 时，行方向没有奇数样本，RTL 会跳过行 predict/update 和高频列路径。

当 `high_h == 0` 时，列方向没有高频行，RTL 会跳过列 predict/update 或只执行 merge/output 所需状态。

该处理保证 `1xN`、`Nx1` 和极小尺寸 case 不访问空数组位置。

## 5. 子带输出模块

`rtl/dwt_subband_writer.sv` 把四个子带统一封装成单一路输出。

输入侧：

```text
low_w/high_w/low_h/high_h
rd_x/rd_y
ll_data/lh_data/hl_data/hh_data
```

输出侧：

```text
out_valid/out_ready
out_data
out_band
done_pulse
```

输出顺序固定为：

```text
LL row-major
LH row-major
HL row-major
HH row-major
```

`out_band` 编码沿用 `dwt_pkg.sv`：

```text
0: LL
1: LH
2: HL
3: HH
```

如果某个高频维度为 0，writer 会跳过对应空子带。例如 `high_h == 0` 时跳过 `LH/HH`；`high_w == 0` 时跳过 `HL/HH`。

## 6. Stream 顶层封装

`rtl/dwt_top.sv` 是当前面向外部 stream 接口的 CDF 5/3 顶层封装，内部实例化 `dwt_2d_frame`。

### 6.1 输入路径

`dwt_top` 在 `cfg_start` 时锁存 `cfg_width/cfg_height`，并产生单周期 `frame_start_q` 给内部 frame core。

输入像素路径：

```text
in_data unsigned
  -> zero-extend/truncate to WORK_W
  -> frame_in_data
  -> dwt_2d_frame.in_data
```

握手关系：

```text
in_ready = frame_in_ready && !cfg_error_q
frame_in_valid = in_valid && !cfg_error_q
```

### 6.2 stream 边界检查

`dwt_top` 使用 `load_x_q/load_y_q` 跟踪当前应接收的像素坐标。

期望标记：

```text
expect_sof = (load_x == 0) && (load_y == 0)
expect_eol = (load_x == width - 1)
expect_eof = expect_eol && (load_y == height - 1)
```

若 `in_sof/in_eol/in_eof` 与期望不一致，则 `stream_error_q` 置位。

### 6.3 错误和输出屏蔽

总错误条件：

```text
error_active = cfg_error_q | stream_error_q | busy_start_error_q | frame_error
```

当 `error_active` 为 1：

- `status_error` 拉高。
- `out_valid` 被屏蔽。
- `frame_out_ready` 被强制拉高，用于排空内部 frame core 输出。

## 7. 1D CDF 5/3 验证模块

`rtl/dwt_1d_53.sv` 是独立的一维 batch 结构，主要用于验证算法规则和一维 RTL 行为。

数据通路：

```text
in_data -> x_mem
  -> low_mem/high_mem split
  -> high_mem predict
  -> low_mem update
  -> output low samples first, then high samples
```

状态机：

```text
ST_IDLE -> ST_LOAD -> ST_SPLIT -> ST_PREDICT -> ST_UPDATE -> ST_OUTPUT -> ST_DONE
```

该模块和 2D frame 主路径使用相同的 CDF 5/3 predict/update 规则，但输出接口是 `out_is_high`，而不是 2D 的 `out_band`。

## 8. IDWT 2D 反变换路径

`rtl/idwt_2d_frame.sv` 用于 CDF 5/3 反变换。输入是按 band 顺序送入的 `LL/LH/HL/HH` 子带，输出是重建图像。

### 8.1 输入加载

IDWT 输入接口带 `in_band`。模块内部根据当前应加载的 band 和坐标，把输入写入：

```text
LL -> ll_mem
LH -> lh_mem
HL -> hl_mem
HH -> hh_mem
```

若输入 `in_band` 与期望 `load_band_q` 不一致，则置 `error`。

### 8.2 反变换顺序

IDWT 按正变换的逆序执行：

```text
加载 LL/LH/HL/HH
  -> 对 LL/LH 做列方向 inverse update / inverse predict
  -> merge 得到 row_l_mem
  -> 对 HL/HH 做列方向 inverse update / inverse predict
  -> merge 得到 row_h_mem
  -> 对 row_l/row_h 做行方向 inverse update / inverse predict
  -> merge 得到 image_mem
  -> 按 row-major 输出重建图像
```

反向 5/3 运算：

```text
low = low - ((edge(high, idx-1) + edge(high, idx) + 2) >>> 2)
high = high + ((low[idx] + edge(low, idx+1)) >>> 1)
```

merge 规则：

```text
image[2*x]   = row_l[x]
image[2*x+1] = row_h[x]
```

列方向 merge 同理：偶数行来自低频，奇数行来自高频。

## 9. 固定 2-Level DWT Wrapper

`rtl/dwt_2d_multilevel.sv` 当前实现固定 2-level DWT，用两个 `dwt_2d_frame` 实例串联完成。

结构：

```text
input image
  -> u_level1: dwt_2d_frame(width, height)
       LL1 -> ll1_mem
       LH1/HL1/HH1 -> output_data_mem
  -> u_level2: dwt_2d_frame(low_w, low_h), input = LL1
       LL2/LH2/HL2/HH2 -> output_data_mem
  -> output_data_mem row stream
```

状态机：

```text
ST_IDLE
  -> ST_L1_RUN
  -> ST_L2_LOAD
  -> ST_L2_DRAIN
  -> ST_OUTPUT
  -> ST_DONE
```

输出 band 使用 3 bit 编码：

| `out_band` | 含义 |
|---:|---|
| 0 | `LL2` |
| 1 | `LH2` |
| 2 | `HL2` |
| 3 | `HH2` |
| 4 | `LH1` |
| 5 | `HL1` |
| 6 | `HH1` |

多级版本当前是 frame-based 验证 wrapper，重点是证明 `LL` 递归分解和 golden vector 一致，不是最终低存储架构。

## 10. Line-Based M1 版本

`rtl/dwt_2d_line.sv` 是当前低缓存方向的第一版。它保持与 `dwt_2d_frame` 类似的外部接口和输出顺序，但输入阶段不再保存完整 `image_mem`。

主要区别：

```text
dwt_2d_frame:
  in_data -> image_mem[height][width] -> 后续行变换

dwt_2d_line:
  in_data -> row_in_mem[width]
  每加载完一行立刻做 row split/predict/update
  结果写入 row_l_mem/row_h_mem
  所有行完成后再做列方向变换
```

M1 当前减少的是输入帧缓存，即 `image_mem` 被替换为单行 `row_in_mem`。不过 `row_l_mem/row_h_mem` 和最终四个子带数组仍然是寄存器数组，因此它还不是完整 line-buffer 架构。

### 10.1 N5 完整 Line-Based 流式方向

N5 的目标是把 5/3 和 9/7 都从 frame-based/row-cache 结构推进到完整 line-based 流式结构。完整 line-based 不再强制硬件按 `LL -> LH -> HL -> HH` 整子带 packed 顺序输出，而是允许数据按可用时序交错输出，并用 `out_band` 标记所属子带。

这个输出协议变化很关键：如果仍要求所有 `LL` 输出完再输出 `LH/HL/HH`，硬件就必须保存完整子带，line-buffer 架构的存储收益会被抵消。因此 N5.1 先更新 line-based testbench，使它按 `out_band` 分带计数比较 golden：

```text
actual stream:
  (band, data), (band, data), ...

checker:
  band_count[band]++
  expected_index = band_offset[band] + band_count[band]
  compare data with packed golden[expected_index]
```

当前 N5.1 已完成：

| 项 | 状态 |
|---|---|
| `tb_dwt_2d_line_vectors` 支持 `out_band` 交错比较 | 已完成 |
| 当前 M1 packed 输出兼容新 checker | VCS PASS |
| 5/3 单列 line-buffer column processor | N5.2a 已完成 |
| 5/3 多列 line-buffer column array | N5.2b1 已完成 |
| 5/3 full line-stream 独立顶层 | N5.2b2 已完成 |
| 默认 line-based VCS/DC 入口切换到新顶层 | N5.2b3 已完成 |
| 9/7 单列 line-buffer column processor | N5.3 已完成 |
| N5 QoR gate | N5.4 已完成 |
| 9/7 多列 column array | N5.4b 已完成 |
| 9/7 2D full line-stream 顶层 | N5.4c 已完成 |

N5.1 验证结果：

```text
make -C sim clean run_2d_line_vectors
[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0

make -C syn/dc clean synth_2d_line check_no_ver318
critical path: 2.79ns
cell area:     11162.157955
seq cells:     1169
```

当前 N5.2a 已新增 `rtl/dwt53_col_line_buffer.sv`，用于把一列 row-low 或 row-high 中间结果直接做纵向 5/3 lifting。它不是最终 2D 顶层，但已经把列方向 line-based 的核心数据相关关系单独固化：

```text
input column stream y=0..H-1
  -> even y: open_low
  -> odd y:  raw_high
  -> next low or frame end: predict_high
  -> update previous low
  -> output low/high stream with out_is_high and out_index
```

该单元内部只保存：

| 寄存器/队列 | 作用 |
|---|---|
| `open_low_q` | 等待相邻 high 完成 update 的当前 low 样本。 |
| `raw_high_q` | 等待下一 low 或列尾复制边界的原始 high 样本。 |
| `prev_high_q` | 已完成 predict 的上一 high，用于 low update 左邻。 |
| 3-entry output queue | 同一输入样本最多触发 `low/high/tail-low` 三个输出，队列负责 ready/valid 解耦。 |

边界行为：

- `H=1`：直接输出一个 low。
- 偶数高度：最后一个 high 的右侧 low 使用最后一个 low 复制。
- 奇数高度：最后一个 tail low 使用最后一个 high 复制完成 update。

N5.2a 验证结果：

```text
make -C sim clean run_dwt53_col_line_buffer
[PASS] tb_dwt53_col_line_buffer cases=6 checked=21 mismatches=0

make -C syn/dc clean synth_dwt53_col_line_buffer check_no_ver318
critical path: 2.19ns
cell area:     1380.806024
seq cells:     105
constraint:    no violated constraints
```

N5.2b1 已在单列处理器之上新增 `rtl/dwt53_col_line_array.sv`，用于把多个列处理器组成一个可被 2D 顶层复用的纵向阵列。它接收已经完成行方向 lifting 的 row-low 或 row-high 数据流：

```text
row-low stream  (x, data) -> column array cfg_base_band=0 -> LL/LH stream
row-high stream (x, data) -> column array cfg_base_band=2 -> HL/HH stream
```

阵列内部每列实例化一个 `dwt53_col_line_buffer`：

```text
in_col selects column processor
  -> selected column consumes in_data when in_ready
  -> each column independently produces low/high column output
  -> array arbiter emits one stream item with out_band/out_x/out_y
```

当前 arbiter 按 `(is_high, out_y, out_x)` 的优先级选择输出，因此在同一 row-low 或 row-high 路径内，低频子带先于高频子带，并保持各子带 row-major 顺序。这一顺序不是 full line-stream 顶层的全局 packed 输出顺序要求；顶层仍允许 `LL/LH/HL/HH` 随数据可用交错出现，checker 依靠 `out_band` 做分带比较。

`out_band` 由 `cfg_base_band` 和列处理器的 `out_is_high` 组合得到：

| `cfg_base_band` | `out_is_high=0` | `out_is_high=1` |
|---|---|---|
| `0` | `LL` | `LH` |
| `2` | `HL` | `HH` |

N5.2b1 验证结果：

```text
make -C sim clean run_dwt53_col_line_array
[PASS] tb_dwt53_col_line_array cases=2 mismatches=0

make -C syn/dc clean synth_dwt53_col_line_array check_no_ver318
critical path: 2.42ns
cell area:     5425.868090
seq cells:     400
constraint:    no violated constraints
```

N5.2b2 已新增 `rtl/dwt_2d_53_line_stream.sv`，把行方向 5/3 lifting 与两个 column array 连接成独立的 2D full line-stream 顶层。该顶层保留与 `dwt_2d_line` 类似的 core 接口，但内部不再保存 `row_l_mem/row_h_mem/ll_mem/lh_mem/hl_mem/hh_mem` 全帧数组。

N5.2b2 数据通路：

```text
in_data
  -> row_in_mem[current row]
  -> row split/predict/update
  -> row_l_cur[x] -> low column array  -> LL/LH stream
  -> row_h_cur[x] -> high column array -> HL/HH stream
  -> output mux with out_band
```

N5.2b2 只缓存当前输入行和当前行的 row-low/row-high 结果：

| 缓存 | 作用 |
|---|---|
| `row_in_mem` | 当前输入行，加载满一行后立即进入行方向 lifting。 |
| `row_l_cur` | 当前行 row-low 临时结果，随后逐列喂入 low column array。 |
| `row_h_cur` | 当前行 row-high 临时结果，随后逐列喂入 high column array；当 `high_w=0` 时跳过。 |
| 两个 column array 内部状态 | 每列仅保存纵向 lifting 所需的少量 low/high 状态和输出队列。 |

N5.2b2 控制状态：

```text
ST_IDLE
  -> ST_START_ARRAYS
  -> ST_LOAD_ROW
  -> ST_ROW_SPLIT
  -> ST_ROW_PREDICT
  -> ST_ROW_UPDATE
  -> ST_FEED_LOW
  -> ST_FEED_HIGH
  -> 下一行 ST_LOAD_ROW
  -> ST_DRAIN
  -> ST_DONE
```

由于 column array 在输入行尚未全部送完时就可能产生输出，`tb_dwt_2d_line_vectors` 已改成输入驱动和输出监控并行执行，并通过 DUT 宏参数复用同一个 golden vector checker。

N5.2b2 验证结果：

```text
make -C sim clean run_2d_53_line_stream_vectors
[PASS] tb_dwt_2d_line_vectors cases=6 checked=764 mismatches=0

make -C syn/dc clean synth_2d_53_line_stream check_no_ver318
python3 syn/dc/check_qor.py syn/reports/dwt_2d_53_line_stream_syn_top.qor.rpt
critical path: 2.94ns
setup slack:   6.82ns
cell area:     9703.946114
seq cells:     761
constraint:    no violated constraints
```

旧 M1 `dwt_2d_line` 状态机仍保留为回归基线：

```text
ST_IDLE
  -> ST_LOAD_ROW
  -> ST_ROW_SPLIT
  -> ST_ROW_PREDICT
  -> ST_ROW_UPDATE
  -> 下一行 ST_LOAD_ROW
  -> 所有行完成后 ST_COL_L_SPLIT
  -> ST_COL_L_PREDICT
  -> ST_COL_L_UPDATE
  -> ST_COL_H_SPLIT
  -> ST_COL_H_PREDICT
  -> ST_COL_H_UPDATE
  -> ST_OUTPUT
  -> ST_DONE
```

M1 版本的意义是验证行缓存化控制边界；N5.2b2 则进一步验证列向 line-buffer 接入和 streaming 输出。N5.2b3 已把默认 line-based VCS/DC 入口切换到新顶层，同时保留 M1 作为回归基线。

N5.2b3 后的入口语义：

| 命令 | 当前含义 |
|---|---|
| `make -C sim run_2d_line_vectors` | 默认 5/3 line-based 回归，编译 `dwt_2d_53_line_stream`。 |
| `make -C sim run_2d_line_m1_vectors` | 旧 M1 row-cache baseline 回归，编译 `dwt_2d_line`。 |
| `make -C sim run_2d_53_line_stream_vectors` | 显式 full line-stream 回归入口。 |
| `make -C syn/dc synth_2d_line` | 默认 5/3 line-based 综合，调用 `synth_2d_53_line_stream`。 |
| `make -C syn/dc synth_2d_line_m1` | 旧 M1 row-cache baseline 综合。 |
| `make -C syn/dc synth_2d_53_line_stream` | 显式 full line-stream 综合入口。 |

N5.2b3 验证结果显示，默认 `synth_2d_line` 指向的 full line-stream top 在当前 5x3 Nangate45 wrapper 上 critical path 为 2.94ns、cell area 为 9703.946114、sequential cells 为 761；M1 baseline `synth_2d_line_m1` 的 critical path 为 2.79ns、cell area 为 11162.157955、sequential cells 为 1169。这个结果说明当前 line-stream 入口在前端综合趋势上已经减少寄存器和面积，但仍只代表小规模 wrapper 的 DC 估算。

N5.3 新增 `rtl/dwt97_col_line_buffer.sv`，用于验证 9/7 line-based 架构中最核心的纵向一维处理块。它接收单列样本，按偶/奇 row 拆成 low/high 序列，然后执行与 frame-based 9/7 完全一致的 fixed-point lifting：

```text
input column y=0..H-1
  -> split low/high
  -> P1: high += alpha * (low[i] + edge(low, i+1))
  -> U1: low  += beta  * (edge(high, i-1) + high[i])
  -> P2: high += gamma * (low[i] + edge(low, i+1))
  -> U2: low  += delta * (edge(high, i-1) + high[i])
  -> scale low by K, high by K_INV
  -> out_data/out_is_high/out_index
```

该模块复用 N4 的 CSD/NAF signed digit 表和 serial accumulator，乘法结果仍在完整 product 宽度下 round-to-nearest 后写回 `OUT_W`，因此与 `sw/dwt97_model.py` 的 Q2.14 golden 规则一致。当前实现只保存单列拆分后的 low/high 序列和乘法流水状态，不保存完整 2D frame 或四个最终子带；N5.4b 已在其上封装多列阵列，N5.4c 已把该阵列接入完整 2D 9/7 line 顶层。

N5.3 验证结果：

```text
make -C sim clean run_dwt97_col_line_buffer
[PASS] tb_dwt97_col_line_buffer cases=7 checked=29 mismatches=0

make -C syn/dc synth_dwt97_col_line_buffer check_dwt97_col_line_qor
python3 syn/dc/check_qor.py syn/reports/dwt97_col_line_buffer_syn_top.qor.rpt
critical path: 4.57ns
setup slack:   5.19ns
cell area:     4618.558106
cells:         2566
seq cells:     374
constraint:    no violated constraints
```

上述 DC wrapper 使用 `MAX_LEN=8`，与 VCS directed test 中最长的 `mixed8` case 对齐。

N5.4b 在单列处理器之上新增 `rtl/dwt97_col_line_array.sv`。该模块的接口和仲裁策略与 5/3 column array 对齐，便于后续 9/7 2D line 顶层复用：

```text
row-low stream  (x, data) -> dwt97_col_line_array cfg_base_band=0 -> LL/LH stream
row-high stream (x, data) -> dwt97_col_line_array cfg_base_band=2 -> HL/HH stream
```

阵列内部每列实例化一个 `dwt97_col_line_buffer`：

```text
in_col selects 9/7 column processor
  -> selected column consumes in_data while loading
  -> each column independently runs P1/U1/P2/U2/scale
  -> arbiter emits out_data/out_band/out_x/out_y
```

输出仲裁按 `(out_is_high, out_y, out_x)` 选择 ready 的列输出，因此在一个 row-low 或 row-high 路径内保持 band-local row-major 顺序。`out_band` 映射与 5/3 array 一致：

| `cfg_base_band` | `out_is_high=0` | `out_is_high=1` |
|---|---|---|
| `0` | `LL` | `LH` |
| `2` | `HL` | `HH` |

N5.4b 验证结果：

```text
make -C sim clean run_dwt97_col_line_array
[PASS] tb_dwt97_col_line_array cases=3 checked=46 mismatches=0

make -C syn/dc synth_dwt97_col_line_array check_no_ver318 check_dwt97_col_line_array_qor
critical path: 4.62ns
setup slack:   5.14ns
cell area:     13997.718319
cells:         7843
seq cells:     1128
constraint:    no violated constraints
```

N5.4c 已新增 `rtl/dwt_2d_97_line_stream.sv`，把 9/7 行方向 streaming 调度与两个 9/7 column array 连接成完整 2D line-stream 顶层。其核心思想与 5/3 full line-stream 顶层一致，但行方向 lifting 使用 Q2.14 P1/U1/P2/U2/scale 和 N4 serial CSD 常系数乘法：

```text
in_data
  -> row_in_mem[current row]
  -> row split
  -> row P1/U1/P2/U2/scale with serial CSD accumulator
  -> row_l_cur[x] -> 9/7 low column array  -> LL/LH stream
  -> row_h_cur[x] -> 9/7 high column array -> HL/HH stream
  -> output mux with out_band
```

N5.4c 只保存当前输入行和当前行的 row-low/row-high 结果；不再保存 `dwt_2d_97_frame` 中的完整 `image_mem/row_l_mem/row_h_mem/ll/lh/hl/hh` 数组。列方向仍由每个 `dwt97_col_line_buffer` 保存单列 low/high 序列并执行纵向 9/7 lifting，这属于列缓存状态，不是整帧或最终子带缓存。

N5.4c 控制状态：

```text
ST_IDLE
  -> ST_START_ARRAYS
  -> ST_LOAD_ROW
  -> ST_ROW_SPLIT
  -> ST_ROW_P1 / ST_ROW_U1 / ST_ROW_P2 / ST_ROW_U2
  -> ST_ROW_SCALE_L / ST_ROW_SCALE_H
  -> ST_MUL / ST_MUL_ACC / ST_MUL_ROUND / ST_WRITE
  -> ST_FEED_LOW
  -> ST_FEED_HIGH
  -> 下一行 ST_LOAD_ROW
  -> ST_DRAIN
  -> ST_DONE
```

`tb_dwt_2d_97_vectors` 已支持 `DWT_2D_97_DUT` 宏和 band-local 输出重排，因此同一份 9/7 golden vector 可以同时验证 frame-based 9/7 与 line-stream 9/7。

N5.4c 验证结果：

```text
make -C sim clean run_2d_97_line_stream_vectors
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0

make -C syn/dc synth_2d_97_line_stream check_no_ver318 check_2d_97_line_qor
critical path: 4.51ns
setup slack:   5.25ns
cell area:     21177.59
constraint:    no violated constraints
```

N5.4 新增 QoR gate：

| gate | 报告 | 门限 |
|---|---|---|
| `make -C syn/dc check_2d_53_line_qor` | `dwt_2d_53_line_stream_syn_top.qor.rpt` | critical path <= 4.00ns，cell area <= 10500 |
| `make -C syn/dc check_dwt97_col_line_qor` | `dwt97_col_line_buffer_syn_top.qor.rpt` | critical path <= 5.50ns，cell area <= 5000 |
| `make -C syn/dc check_dwt97_col_line_array_qor` | `dwt97_col_line_array_syn_top.qor.rpt` | critical path <= 5.80ns，cell area <= 15500 |
| `make -C syn/dc check_2d_97_line_qor` | `dwt_2d_97_line_stream_syn_top.qor.rpt` | critical path <= 5.50ns，cell area <= 23000 |
| `make -C syn/dc check_n5_line_qor` | 聚合 5/3 line、9/7 column、9/7 column array、9/7 line 和既有 9/7 N4 frame gate | 五者均需 PASS |

## 11. CDF 9/7 定点 N3 版本

`rtl/dwt_2d_97_frame.sv` 是 CDF 9/7 fixed-point 正变换版本。整体 frame-based 行列调度与 `dwt_2d_frame` 类似，但每个方向的 lifting 步骤变为：

```text
P1: high += alpha * (low[i] + edge(low, i+1))
U1: low  += beta  * (edge(high, i-1) + high[i])
P2: high += gamma * (low[i] + edge(low, i+1))
U2: low  += delta * (edge(high, i-1) + high[i])
scale low/high
```

当前 Q2.14 系数：

| 系数 | Q2.14 值 | 近似浮点 |
|---|---:|---:|
| `alpha` | `-25987` | `-1.586134342` |
| `beta` | `-868` | `-0.05298011854` |
| `gamma` | `14466` | `0.8829110762` |
| `delta` | `7266` | `0.4435068522` |
| `K` | `18835` | `1.149604398` |
| `K_INV` | `14252` | `1/K` |

### 11.1 N2 pipeline 数据通路

N 阶段曾把操作数选择、相邻样本求和、常数乘、rounding、base 加法和写回放在一个周期内，DC critical path 为 9.19ns。N2 将每个 lifting/scale 操作拆成三段：

```text
prepare state:
  读取当前 base、邻居样本和 coef
  -> op_q / pipe_base_q / pipe_value_q / pipe_coef_q

ST_MUL:
  pipe_product_q <= mul_q14(pipe_value_q, pipe_coef_q)

ST_WRITE:
  scale op:   write_value = pipe_product_q
  lifting op: write_value = pipe_base_q + pipe_product_q
  写回 row_l/row_h/ll/lh/hl/hh
  根据 op_q 回到对应 prepare state 或跳到下一阶段
```

关键寄存器：

| 寄存器 | 作用 |
|---|---|
| `op_q` | 标记当前操作属于哪一个 row/column lifting 或 scale 步骤。 |
| `pipe_base_q` | lifting 原始样本；scale 操作不使用。 |
| `pipe_value_q` | 送入常数乘的相邻样本和或当前 scale 样本。 |
| `pipe_coef_q` | N2/N3 使用的 Q2.14 系数寄存器；N4 中常数由 `op_q` 查 CSD term table，综合时该寄存器会被优化掉。 |
| `pipe_product_q` | Q2.14 rounding 后的跨周期乘法结果。 |

### 11.2 N3 partial-product pipeline

N3 在 N2 的基础上继续拆分 `mul_q14()` 内部路径。N2 的最差路径为 `pipe_coef_q -> pipe_product_q`，主要是完整 22x17 乘法和 rounding。N3 不改变常数乘法算法，而是把 signed coefficient 拆成低/高两段：

```text
coef_lo = {1'b0, coef[7:0]}
coef_hi = signed(coef[16:8])
coef    = coef_lo + (coef_hi << 8)
```

N3 运算调度：

```text
prepare state
  -> ST_MUL:     计算 pipe_product_lo_q / pipe_product_hi_q
  -> ST_MUL_ACC: 合并 lo + (hi << 8)，执行 Q2.14 rounding
  -> ST_WRITE:   scale 或 lifting 写回
```

N3 优化后，`dwt_2d_97_syn_top` 在当前 DC 10ns 约束下的关键指标：

```text
critical path: 5.27ns
setup slack:   4.49ns
cell area:     19030.703961
cells:         10569
seq cells:     1845
constraint:    no violated constraints
```

N3 只改变运算调度，不改变 fixed-point 数值规则。VCS 仍要求 9/7 RTL 与 fixed-point golden vector 逐点完全一致。

### 11.3 N4 串行 CSD 常系数乘法

N4 已把 N3 的部分乘积乘法器替换为 CSD/NAF shift-add/sub 网络。直接并行展开 6 套 CSD helper 虽然功能正确，但 DC 面积为 `19511.10`，高于 N3。因此当前实现采用串行 CSD accumulator：每个周期只累加一个 signed digit 项，复用一条加/减法器和 `pipe_product_full_q`，最后单独 rounding。

候选算法选择：

| 算法 | 说明 |
|---|---|
| CSD/NAF | 当前采用。Python 生成非相邻 signed digit，RTL 用 term table 固化。 |
| MCM | 后续可探索多常数共享中间项，但当前串行复用加法器后，收益优先级低于先做 line/frame memory 优化。 |
| Adder graph/RAG-n | 可进一步压低 adder-depth 或 term count，适合作为后续面积/时序探索。 |

N4 CSD term table：

| 常数 | Q2.14 | signed digit 表达式 |
|---|---:|---|
| `ALPHA` | `-25987` | `x - (x << 2) + (x << 7) + (x << 9) - (x << 11) + (x << 13) - (x << 15)` |
| `BETA` | `-868` | `-(x << 2) + (x << 5) + (x << 7) - (x << 10)` |
| `GAMMA` | `14466` | `(x << 1) + (x << 7) - (x << 11) + (x << 14)` |
| `DELTA` | `7266` | `(x << 1) - (x << 5) + (x << 7) - (x << 10) + (x << 13)` |
| `K` | `18835` | `-x + (x << 2) + (x << 4) - (x << 7) + (x << 9) + (x << 11) + (x << 14)` |
| `K_INV` | `14252` | `-(x << 2) - (x << 4) - (x << 6) - (x << 11) + (x << 14)` |

N4 运算调度：

```text
prepare state:
  读取 base、value，锁存 op_q / pipe_base_q / pipe_value_q

ST_MUL:
  pipe_product_full_q <= 0
  mul_term_idx_q      <= 0

ST_MUL_ACC:
  shift  = csd_term_shift(op_q, mul_term_idx_q)
  sign   = csd_term_negative(op_q, mul_term_idx_q)
  term   = sx_product_value(pipe_value_q) << shift
  acc    = sign ? acc - term : acc + term
  if last term -> ST_MUL_ROUND
  else         -> mul_term_idx_q++

ST_MUL_ROUND:
  pipe_product_q <= round_q14_product(pipe_product_full_q)

ST_WRITE:
  scale op:   write_value = pipe_product_q
  lifting op: write_value = pipe_base_q + pipe_product_q
```

新增/关键寄存器：

| 寄存器 | 作用 |
|---|---|
| `pipe_product_full_q` | 保存 CSD signed digit 串行累加的完整 Q2.14 乘积，宽度为 `PROD_W`。 |
| `mul_term_idx_q` | 当前 CSD term index，最大支持 7 个 signed digit。 |

N4 优化后，`dwt_2d_97_syn_top` 在当前 DC 10ns 约束下的关键指标：

```text
critical path: 4.88ns
setup slack:   4.88ns
cell area:     17857.909943
cells:         10099
seq cells:     1811
constraint:    no violated constraints
```

N4 相比 N3 减少约 `6.16%` cell area，同时 critical path 从 `5.27ns` 降到 `4.88ns`。代价是 9/7 vector regression 仿真时间从约 `121.175us` 增加到约 `263.895us`。

## 12. VCS 功能验证入口

VCS 入口位于 `sim/Makefile`。当前主要目标：

| 目标 | 覆盖内容 |
|---|---|
| `make -C sim run_1d` | 1D CDF 5/3 directed test。 |
| `make -C sim run_2d` | 2D frame directed test。 |
| `make -C sim regression` | 1D + 2D directed 基础回归。 |
| `make -C sim regression_vectors` | CDF 5/3 vector-driven 多 case 回归。 |
| `make -C sim run_top` | `dwt_top` 正常流和错误流检查。 |
| `make -C sim run_idwt_2d` | IDWT 正反链路 vector 回归。 |
| `make -C sim run_2d_multilevel` | 2-level DWT vector 回归。 |
| `make -C sim run_2d_line_vectors` | 默认 5/3 line-stream 与 golden vector 对齐。 |
| `make -C sim run_2d_line_m1_vectors` | line-based M1 baseline 与 golden vector 对齐。 |
| `make -C sim run_2d_53_line_stream_vectors` | N5.2b2 5/3 full line-stream 顶层与 golden vector 对齐。 |
| `make -C sim run_dwt97_col_line_buffer` | N5.3 9/7 单列 column processor directed 回归。 |
| `make -C sim run_dwt97_col_line_array` | N5.4b 9/7 多列 column array directed 回归。 |
| `make -C sim run_2d_97_vectors` | CDF 9/7 Q2.14 fixed-point vector 回归。 |
| `make -C sim run_2d_97_line_stream_vectors` | N5.4c 9/7 full line-stream 顶层与 golden vector 对齐。 |

vector-driven testbench 会读取 `sw/vectors/` 中的 `meta/input/expected` 文件。输出比较原则是严格逐点一致，mismatch 会打印 band、坐标、RTL 值和 expected 值。

## 13. DC 前端综合入口

DC 入口位于 `syn/dc/Makefile` 和 `syn/dc/run_dc.tcl`。

主要目标：

| 目标 | 综合 top |
|---|---|
| `make -C syn/dc synth_5x3` | `dwt_2d_frame_syn_top` |
| `make -C syn/dc synth_17x15` | `dwt_2d_frame_syn_top_17x15` |
| `make -C syn/dc synth_top` | `dwt_top_syn_top` |
| `make -C syn/dc synth_idwt_2d` | `idwt_2d_frame_syn_top` |
| `make -C syn/dc synth_2d_multilevel` | `dwt_2d_multilevel_syn_top` |
| `make -C syn/dc synth_2d_line` | `dwt_2d_53_line_stream_syn_top` |
| `make -C syn/dc synth_2d_line_m1` | `dwt_2d_line_syn_top` |
| `make -C syn/dc synth_2d_53_line_stream` | `dwt_2d_53_line_stream_syn_top` |
| `make -C syn/dc synth_dwt97_col_line_buffer` | `dwt97_col_line_buffer_syn_top` |
| `make -C syn/dc synth_dwt97_col_line_array` | `dwt97_col_line_array_syn_top` |
| `make -C syn/dc synth_2d_97` | `dwt_2d_97_syn_top` |
| `make -C syn/dc synth_2d_97_line_stream` | `dwt_2d_97_line_stream_syn_top` |

通用综合流程：

```text
set target/link library to Nangate45
analyze RTL files
elaborate top
link + uniquify
source constraints.sdc
compile or compile_ultra
check_design
report_timing
report_area
report_power
report_qor
report_constraint
write mapped netlist/ddc/sdc
```

当前额外检查：

```bash
make -C syn/dc check_no_ver318
make -C syn/dc check_2d_97_n2_qor
make -C syn/dc check_2d_97_n3_qor
make -C syn/dc check_2d_97_n4_qor
make -C syn/dc check_dwt97_col_line_qor
make -C syn/dc check_dwt97_col_line_array_qor
make -C syn/dc check_2d_97_line_qor
make -C syn/dc check_n5_line_qor
```

`check_2d_97_n2_qor`、`check_2d_97_n3_qor`、`check_2d_97_n4_qor` 和 `check_2d_97_line_qor` 使用 `syn/dc/check_qor.py` 解析 `report_qor`。当前默认要求 N2 critical path 不超过 `7.50ns`，N3/N4 critical path 不超过 `5.50ns`；N4 额外要求 cell area 不超过 `19030.00`，9/7 line-stream top 额外要求 cell area 不超过 `23000.00`。

## 14. 当前实现边界和后续方向

当前 RTL 已经足够用于软件 golden 对齐、VCS 前端仿真和 DC 前端综合，但还不是真实芯片级完整实现。

当前前端实现快照：

| 阶段 | 当前状态 | 主要验收 |
|---|---|---|
| 软件 golden/vector | 已实现 | `python3 -m unittest discover -s sw` 覆盖 5/3、9/7、vector 生成和 CSD 常系数乘法等价性。 |
| CDF 5/3 line-stream RTL | N5.2b3 已切为默认入口 | `make -C sim run_2d_line_vectors` 对 6 个 golden case、764 个输出点逐点一致。 |
| CDF 9/7 column RTL | N5.4b 已实现单列处理器和多列 array | `make -C sim run_dwt97_col_line_buffer` 对 7 个 directed case、29 个输出点逐点一致；`make -C sim run_dwt97_col_line_array` 对 3 个 array case、46 个输出点逐点一致。 |
| CDF 9/7 frame RTL | 已实现到 N4 | `make -C sim run_2d_97_vectors` 对 4 个 golden case、446 个输出点逐点一致。 |
| CDF 9/7 line-stream RTL | N5.4c 已实现 | `make -C sim run_2d_97_line_stream_vectors` 对 4 个 golden case、446 个输出点逐点一致；DC QoR 为 `critical path=4.51ns`、`cell area=21177.59`。 |
| N4 常系数乘法 | 已实现 | 串行 CSD accumulator 替代乘法器，DC QoR 为 `critical path=4.88ns`、`cell area=17857.909943`。 |
| DC 前端综合 | 已实现 | Nangate45 + `compile_ultra` 可生成 timing/area/power/qor/constraint/netlist/ddc/sdc。 |

已知边界：

- frame-based 版本使用寄存器数组模拟 frame memory，面积只用于前端趋势参考，不代表 SRAM 宏实现面积。
- `dwt_frame_mem.sv` 目前是 memory wrapper 方向的接口模板，不是所有主路径都已端口化到该模块。
- line-based M1 只去掉完整输入帧缓存，`row_l/row_h/subband` 缓存仍待继续优化；N5.2b3 已把默认 Makefile 入口切到 `dwt_2d_53_line_stream`，但 RTL 文件 `dwt_2d_line.sv` 仍保留为 M1 baseline。
- 顶层没有 AXI/DDR/DMA 系统集成。
- DC 使用理想时钟和 Nangate45 标准单元库，只做前端综合，不做 P&R/CTS/STA signoff。
- CDF 9/7 当前已完成 frame-based N4、单列 column processor、多列 column array 和 2D line-stream 顶层；浮点质量指标、PSNR/SSIM 和 9/7 IDWT 尚未实现。

建议后续实现顺序：

1. N5/N6：在现有 5/3 与 9/7 line-stream 顶层上继续定义 memory wrapper/SRAM 边界，减少寄存器数组和列缓存面积。
2. N6：在 N4 串行 CSD 基线上探索 MCM/adder graph，评估是否能在不显著增加周期数的前提下降低 area 或 critical path。
3. 若进入真实芯片方向，再单独建立 SRAM macro、AXI/NoC、时钟复位、DFT 和后端 signoff 文档。
