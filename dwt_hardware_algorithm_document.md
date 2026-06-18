# DWT 小波变换硬件实现算法文档

整理日期：2026-05-29  
修订日期：2026-06-18
目标：给出一个适合 FPGA/ASIC/RTL/HLS 落地的离散小波变换（Discrete Wavelet Transform，DWT）算法说明，重点覆盖算法原理、硬件友好结构、定点设计、流水线、缓存、接口和验证方法。

本次修订重点：

- 明确 5/3 lifting 的整数舍入、算术右移、无损重构前提。
- 补充奇数宽高时的子带尺寸和 packed 地址偏移规则。
- 澄清 `LH/HL` 的方向含义，避免行列定义与图像边缘方向混淆。
- 补充 split 后 `S/D` 序列的边界处理、输出接口握手和定点 9/7 符号舍入注意事项。
- 同步当前工程实现状态：软件 golden/vector、2D frame-based 5/3、5/3 line-stream N5.2b2、2D frame-based 9/7 Q2.14 fixed-point、9/7 full line-stream N5.4c、N4 串行 CSD 常系数乘法、VCS/DC 前端验证均已形成可复跑入口。
- 补充 9/7 Q2.14 系数量化表、CSD/NAF signed digit 表、N4/N5.4c QoR 数据和后续 N5/N6 优化方向。
- 2026-06-18 归档补充：记录 N5.3/N5.4b/N5.4c 的 9/7 line-based RTL 分解方式、验证结果和当前仍未进入后端 signoff 的边界。

## 1. 快速结论

如果目标是尽快做出可综合、可仿真、可扩展到图像处理或信号处理链路的 DWT 硬件模块，建议按下面路线实现：

1. **优先实现 CDF 5/3 lifting DWT**
   - 全整数运算，只有加法、减法、移位和截断/舍入。
   - 适合无损压缩、边缘特征提取、图像金字塔、多分辨率分析。
   - 硬件实现简单，适合作为第一版 RTL。

2. **2D DWT 采用“行变换 + 列变换”的 separable 架构**
   - 先对每一行做 1D DWT，得到行方向低频/高频。
   - 再对列方向做 1D DWT，得到四个子带：`LL`、`LH`、`HL`、`HH`。
   - `LL` 可以继续做下一级分解。

3. **大图像优先采用 line-based 流式架构**
   - 不建议整帧图像全部缓存后再处理。
   - 通过行缓冲、列缓冲和小窗口寄存器实现连续输入连续输出。
   - 适合视频流、相机流、片上 SRAM 有限的 FPGA/ASIC。

4. **高压缩质量版本再实现 CDF 9/7 lifting DWT**
   - 9/7 是有损图像压缩常用小波，频率特性更好。
   - 系数为小数，需要定点乘法或常数乘法优化。
   - 硬件复杂度明显高于 5/3。
   - 当前工程已经实现 Q2.14 fixed-point 9/7 frame-based RTL，并在 N4 中把常数乘法优化为串行 CSD/NAF shift-add/sub accumulator。

5. **边界处理必须在算法规格阶段固定**
   - 推荐使用 symmetric extension（对称延拓）。
   - 边界策略会影响输出结果与软件模型是否逐点一致。
   - RTL、C/Python golden model、测试向量必须使用同一套边界规则。
   - 对 5/3 lifting，还要明确边界是在原始 `x` 序列上处理，还是在拆分后的 `S/D` 序列上处理；RTL 和 golden model 必须一致。

当前工程基线：

| 项目 | 当前状态 |
|---|---|
| 软件 golden model | Python 5/3、9/7 fixed-point、vector 生成和 CSD 常数乘法等价性测试已建立。 |
| 2D frame-based 5/3 | RTL/VCS/DC 前端流程已建立。 |
| 2D line-stream 5/3 | N5.2b2 已新增独立 `dwt_2d_53_line_stream`，当前行处理后直接接入 column array。 |
| 9/7 column processor/array | N5.3 已新增单列 `dwt97_col_line_buffer`，N5.4b 已新增多列 `dwt97_col_line_array`，复用 N4 serial CSD Q2.14 常系数乘法。 |
| 2D line-stream 9/7 | N5.4c 已新增独立 `dwt_2d_97_line_stream`，当前行 9/7 lifting 后接入两个 9/7 column array。 |
| 2D frame-based 9/7 | Q2.14 fixed-point RTL 已实现，输出与 golden vector 逐点一致。 |
| 9/7 常系数乘法 | N4 使用串行 CSD accumulator，避免通用乘法器。 |
| 前端验证 | VCS 功能仿真 + Design Compiler/Nangate45 前端综合 + QoR gate。 |

## 2. DWT 基本概念

DWT 是一种多分辨率分析方法。它把输入信号分解成低频近似分量和高频细节分量：

- **低频分量 `L`**：保留信号的整体趋势、平滑区域、主体能量。
- **高频分量 `H`**：保留边缘、纹理、突变、噪声等细节信息。

对一维信号，一次 DWT 会把长度为 `N` 的输入分解成两个子序列。按本文采用的偶/奇拆分约定，低频长度为 `ceil(N/2)`，高频长度为 `floor(N/2)`：

```text
x[0..N-1] -> L[0..ceil(N/2)-1], H[0..floor(N/2)-1]
```

对二维图像，DWT 利用可分离性质，先做行方向变换，再做列方向变换，得到四个子带：

```text
输入图像 X
  |
  | 行方向 1D DWT
  v
行低频 Lr + 行高频 Hr
  |
  | 列方向 1D DWT
  v
LL, LH, HL, HH
```

四个子带含义如下：

| 子带 | 行方向 | 列方向 | 含义 |
|---|---|---|---|
| `LL` | 低频 | 低频 | 图像近似信息，可继续做下一级分解 |
| `LH` | 低频 | 高频 | 垂直频率高、常表现为水平边缘细节 |
| `HL` | 高频 | 低频 | 水平频率高、常表现为垂直边缘细节 |
| `HH` | 高频 | 高频 | 对角线细节、纹理和噪声 |

注意：不同软件库对 `LH/HL` 的命名可能不同。有的库按“先列后行”命名，有的按“行变换结果 + 列变换结果”命名。本文固定采用 `LH = row low + column high`，`HL = row high + column low`，后续 RTL、内存布局和 golden model 都按这个定义执行。

多级 DWT 通常只对 `LL` 子带继续分解：

```text
Level 1: X   -> LL1, LH1, HL1, HH1
Level 2: LL1 -> LL2, LH2, HL2, HH2
Level 3: LL2 -> LL3, LH3, HL3, HH3
```

## 3. 直接滤波器组形式

传统 DWT 可以看成低通滤波器、高通滤波器和 2 倍抽取的组合。

一维分析变换公式为：

```text
L[k] = sum_n h[n - 2k] * x[n]
H[k] = sum_n g[n - 2k] * x[n]
```

其中：

- `x[n]` 是输入信号。
- `h[n]` 是分析低通滤波器。
- `g[n]` 是分析高通滤波器。
- `L[k]` 是低频输出。
- `H[k]` 是高频输出。
- `2k` 表示输出只保留一半采样点，即 2 倍抽取。

这种结构直观，但硬件上存在几个问题：

- 滤波器需要乘法器，尤其是 9/7、Daubechies 类小波。
- 低通和高通分支各有一套滤波器，资源重复。
- 边界处理和抽取控制容易让数据流变复杂。
- 多级 2D DWT 需要大量中间缓存。

因此工程上更常用 **lifting scheme** 来实现 DWT。

## 4. Lifting Scheme 原理

Lifting scheme 将 DWT 拆成若干个局部预测和更新步骤。它的核心思想是：

1. 把输入样本按偶数位置和奇数位置拆开。
2. 用偶数样本预测奇数样本，预测误差作为高频分量。
3. 用高频误差更新偶数样本，得到低频分量。

一维输入拆分为：

```text
even[k] = x[2k]
odd[k]  = x[2k + 1]
```

predict 阶段：

```text
high[k] = odd[k] - P(even neighbors)
```

update 阶段：

```text
low[k] = even[k] + U(high neighbors)
```

硬件优点：

- 运算局部，只需要相邻样本。
- 可天然流水线。
- 5/3 小波只用加减移位。
- 原位计算能力强，中间缓存少。
- 正变换和逆变换结构高度相似。

## 5. 推荐第一版：CDF 5/3 Lifting DWT

CDF 5/3 小波常用于无损图像压缩，也非常适合硬件入门实现。它是整数到整数变换，可以避免浮点运算。

### 5.1 正变换公式

设：

```text
s[k] = x[2k]      // even sample
d[k] = x[2k + 1]  // odd sample
```

预测高频：

```text
d[k] = d[k] - floor((s[k] + s[k + 1]) / 2)
```

更新低频：

```text
s[k] = s[k] + floor((d[k - 1] + d[k] + 2) / 4)
```

输出：

```text
L[k] = s[k]
H[k] = d[k]
```

硬件表达为：

```text
predict_avg = (s[k] + s[k+1]) >>> 1
H[k]        = d[k] - predict_avg

update_avg  = (H[k-1] + H[k] + 2) >>> 2
L[k]        = s[k] + update_avg
```

其中 `>>>` 表示算术右移。`+2` 用于实现整数舍入。

实现约定：

- `len(s) = ceil(N/2)`，`len(d) = floor(N/2)`。
- `>>> 1` 和 `>>> 2` 必须等价于对有符号整数做 floor division by 2/4。SystemVerilog 中只有左操作数为 signed 时 `>>>` 才按算术右移工作，建议显式使用 `$signed(...) >>> shift`。
- 这里的 `+2` 是 CDF 5/3 标准整数更新步骤中的偏置项，不应替换成通用的四舍五入宏，除非正反变换和 golden model 同步修改。

### 5.2 逆变换公式

逆变换按相反顺序执行：

```text
s[k] = s[k] - floor((d[k - 1] + d[k] + 2) / 4)
d[k] = d[k] + floor((s[k] + s[k + 1]) / 2)
```

再交织恢复：

```text
x[2k]     = s[k]
x[2k + 1] = d[k]
```

只要正变换、逆变换使用完全一致的舍入和边界规则，并且中间结果没有被截断、饱和或错误符号扩展，就可以做到无损重构。若在 DWT 输出后为了系统接口截位或 saturate，再进入 IDWT 时通常不能保证逐点无损。

### 5.3 5/3 的硬件资源特征

| 运算 | 资源 |
|---|---|
| `s[k] + s[k+1]` | 加法器 |
| `/2` | 算术右移 1 位 |
| `d[k] - avg` | 减法器 |
| `d[k-1] + d[k] + 2` | 加法器 |
| `/4` | 算术右移 2 位 |
| `s[k] + avg` | 加法器 |

不需要通用乘法器，不占用 FPGA DSP slice，适合高并行、低功耗实现。

## 6. 高质量版本：CDF 9/7 Lifting DWT

CDF 9/7 小波常用于有损图像压缩，频域特性优于 5/3，但需要小数系数。

### 6.1 正变换结构

9/7 lifting 一般包含两组 predict、两组 update 和一个 scale 步骤：

```text
d[k] = d[k] + alpha * (s[k] + s[k + 1])
s[k] = s[k] + beta  * (d[k - 1] + d[k])
d[k] = d[k] + gamma * (s[k] + s[k + 1])
s[k] = s[k] + delta * (d[k - 1] + d[k])

L[k] = K  * s[k]
H[k] = K' * d[k]
```

常用系数近似为：

```text
alpha = -1.586134342
beta  = -0.05298011854
gamma =  0.8829110762
delta =  0.4435068522
K     =  1.149604398
K'    =  1 / K
```

### 6.2 定点实现建议

9/7 不建议使用浮点 RTL。推荐将系数量化为定点常数：

```text
coef_fixed = round(coef_float * 2^COEF_FRAC)
```

乘法结果再右移：

```text
y = (x * coef_fixed + rounding) >>> COEF_FRAC
```

上式只适合作为概念表达。若乘法结果可能为负，必须定义有符号舍入规则。例如使用 floor 型算术右移时，round-to-nearest 可以采用符号相关偏置：

```text
prod = x * coef_fixed
if prod >= 0:
    y = (prod + 2^(COEF_FRAC-1)) >>> COEF_FRAC
else:
    y = (prod + 2^(COEF_FRAC-1) - 1) >>> COEF_FRAC
```

也可以选择 toward-zero 或 convergent rounding，但 RTL、软件模型和误差评估必须使用同一规则。

常见配置：

| 配置 | 建议值 |
|---|---:|
| 输入像素位宽 | 8, 10, 12, 16 bit |
| 内部数据位宽 | 输入位宽 + 4 到 8 bit |
| 系数小数位 | 12 到 16 bit |
| 舍入方式 | round-to-nearest 或 toward-zero，需固定 |
| 溢出策略 | 中间级优先扩大位宽，最终输出按系统要求 saturate 或截断 |

当前工程的 9/7 fixed-point 基线采用 Q2.14 系数，即 `COEF_FRAC = 14`：

| 常数 | 浮点近似 | Q2.14 |
|---|---:|---:|
| `ALPHA` | `-1.586134342` | `-25987` |
| `BETA` | `-0.05298011854` | `-868` |
| `GAMMA` | `0.8829110762` | `14466` |
| `DELTA` | `0.4435068522` | `7266` |
| `K` | `1.149604398` | `18835` |
| `K_INV` | `1 / K` | `14252` |

当前 RTL 和 Python golden model 固定采用符号相关 round-to-nearest：

```text
prod = x * coef_q14
if prod >= 0:
    rounded = prod + 8192
else:
    rounded = prod + 8191
y = rounded >>> 14
```

该规则的要点是负数不能简单加正向半 LSB 后右移，否则会在半量化间隔附近产生偏差。RTL 中对应 `round_q14_product()`，软件中对应 `signed_round_shift()`。

### 6.3 9/7 硬件代价

与 5/3 相比，9/7 需要：

- 多个常数乘法器。
- 更深流水线。
- 更多中间寄存器。
- 更严格的定点误差分析。
- 正反变换之间更小心的缩放匹配。

如果项目目标是“先把硬件跑通”，建议先完成 5/3，再扩展 9/7。

当前工程的 9/7 RTL 已完成到 N4：仍采用 frame-based 行列分离流程，但常数乘法已经从通用乘法/部分乘积 pipeline 进一步优化为串行 CSD/NAF shift-add/sub accumulator。该实现优先服务 VCS + DC 前端可综合验证，不代表最终 SRAM/AXI/后端 signoff 形态。

### 6.4 9/7 常系数乘法优化

9/7 中 `alpha/beta/gamma/delta/K/K_INV` 都是编译期常数，不需要真正使用通用乘法器。常见优化包括：

| 方法 | 说明 | 当前工程取舍 |
|---|---|---|
| CSD | 用 `{-1,0,+1}` 稀疏数字表示常数，减少非零项。 | 当前采用。 |
| NAF | non-adjacent form，避免相邻非零项，通常可减少加减法数量。 | 当前 Python 工具按 NAF/CSD 生成 term。 |
| MCM | multiple constant multiplication，在多个常数之间共享中间项。 | 后续 N6 可探索。 |
| Adder graph/RAG-n | 搜索低 adder-count 或低 adder-depth 的常数乘网络。 | 后续可用于面积/时序折中。 |
| Booth/modified Booth | 更偏通用乘法器部分积压缩。 | 对固定常数优先级低于 CSD/MCM。 |

当前 Q2.14 常数的 signed digit 表达式如下，`x` 表示待乘输入：

| 常数 | Q2.14 | CSD/NAF 表达式 |
|---|---:|---|
| `ALPHA` | `-25987` | `x - (x << 2) + (x << 7) + (x << 9) - (x << 11) + (x << 13) - (x << 15)` |
| `BETA` | `-868` | `-(x << 2) + (x << 5) + (x << 7) - (x << 10)` |
| `GAMMA` | `14466` | `(x << 1) + (x << 7) - (x << 11) + (x << 14)` |
| `DELTA` | `7266` | `(x << 1) - (x << 5) + (x << 7) - (x << 10) + (x << 13)` |
| `K` | `18835` | `-x + (x << 2) + (x << 4) - (x << 7) + (x << 9) + (x << 11) + (x << 14)` |
| `K_INV` | `14252` | `-(x << 2) - (x << 4) - (x << 6) - (x << 11) + (x << 14)` |

N4 最终没有采用“每个常数一套并行 CSD 组合网络”，因为该版本虽然 VCS 功能正确，但 DC 面积为 `19511.10`，高于 N3 基线。最终采用串行 CSD accumulator：

```text
prepare:
  锁存 op_q / pipe_base_q / pipe_value_q

ST_MUL:
  pipe_product_full_q <= 0
  mul_term_idx_q      <= 0

ST_MUL_ACC:
  term = sx(pipe_value_q) << csd_term_shift(op_q, mul_term_idx_q)
  if csd_term_negative(op_q, mul_term_idx_q):
      pipe_product_full_q <= pipe_product_full_q - term
  else:
      pipe_product_full_q <= pipe_product_full_q + term
  if last term:
      goto ST_MUL_ROUND
  else:
      mul_term_idx_q++

ST_MUL_ROUND:
  pipe_product_q <= round_q14_product(pipe_product_full_q)
```

这种结构用更多周期换更少面积，并保持 fixed-point 输出与 golden vector 逐点一致。

## 7. 一维 DWT 硬件架构

### 7.1 模块划分

一维 5/3 DWT 可以拆成以下模块：

```text
input stream
  |
  v
sample splitter
  |-------- even path --------|
  |                           |
  |-------- odd path ---------|
              |
              v
predict stage
              |
              v
update stage
              |
              v
output packer
  |
  v
L stream + H stream
```

建议 RTL 模块：

| 模块 | 功能 |
|---|---|
| `dwt_input_ctrl` | 接收输入流，统计样本位置、行列坐标、valid/ready |
| `even_odd_split` | 将偶数样本和奇数样本分流 |
| `boundary_ext` | 边界样本延拓 |
| `predict_53` | 根据相邻偶数样本生成高频 `H` |
| `update_53` | 根据相邻高频样本更新低频 `L` |
| `dwt_output_ctrl` | 输出 `L/H`，维护子带地址或流式顺序 |

### 7.2 5/3 一维流水线

一维 5/3 的数据依赖为：

```text
H[k] depends on s[k], s[k+1], d[k]
L[k] depends on s[k], H[k-1], H[k]
```

这意味着硬件至少需要：

- 当前偶数样本 `s[k]`
- 下一偶数样本 `s[k+1]`
- 当前奇数样本 `d[k]`
- 上一个高频样本 `H[k-1]`

典型流水线：

```text
Stage 0: input register
Stage 1: even/odd split and delay alignment
Stage 2: predict sum = s[k] + s[k+1]
Stage 3: H[k] = d[k] - (predict sum >>> 1)
Stage 4: update sum = H[k-1] + H[k] + 2
Stage 5: L[k] = s[k] + (update sum >>> 2)
Stage 6: output register
```

流水线实现要点：

- `H[k]` 需要看到 `s[k+1]`，所以行方向流式实现至少需要一个偶样本 look-ahead；行尾要通过边界样本 flush 出最后一个 `H`。
- `L[k]` 依赖 `H[k-1]` 和 `H[k]`，不能在 `H[k]` 生成前输出；`s[k]` 必须延迟到 update 阶段与对应的 `H` 对齐。
- `valid`、`last/eol`、坐标计数和边界状态都要随数据路径打拍，不能只延迟 `data`。

### 7.3 输出顺序

常见输出有两种方式。

方式 A：分离输出端口：

```text
L_valid, L_data
H_valid, H_data
```

优点是后级可以分别处理低频和高频，适合流式系统。

方式 B：单端口 packed 输出：

```text
L[0], L[1], ..., L[ceil(N/2)-1], H[0], H[1], ..., H[floor(N/2)-1]
```

优点是接近软件和图像压缩中常见的子带内存布局，适合写 SRAM/DDR。

硬件实现初期建议使用分离输出端口，验证简单；系统集成时再增加 packed writer。

## 8. 二维 DWT 硬件架构

### 8.1 行列分离方案

2D DWT 的标准流程：

```text
原始图像
  |
  | 每一行做 1D DWT
  v
行变换中间结果: Lr, Hr
  |
  | 对 Lr 和 Hr 的每一列分别做 1D DWT
  v
LL, LH, HL, HH
```

对应关系：

```text
LL = row low  -> column low
LH = row low  -> column high
HL = row high -> column low
HH = row high -> column high
```

这里的 row/column 指变换方向，不直接等同于图像中“水平线/垂直线”的视觉方向。若要和 OpenCV、MATLAB、PyWavelets 等库对齐，需要先确认该库的子带命名顺序，再决定是否在软件适配层交换 `LH/HL`。

### 8.2 Frame-based 架构

Frame-based 架构把整帧或中间结果存入 SRAM/DDR，再分阶段处理。

```text
input frame -> row DWT -> intermediate memory -> column DWT -> output memory
```

优点：

- 控制简单。
- 容易支持多级分解。
- 便于与软件模型对齐。

缺点：

- 需要较大存储。
- DDR 读写带宽压力大。
- 延迟高，不适合严格实时低延迟链路。

适合：

- 低帧率图像处理。
- FPGA 原型验证。
- 先快速完成可工作的系统。

### 8.3 Line-based 流式架构

Line-based 架构边输入边处理，不等待整帧缓存。

```text
pixel stream
  |
  v
row 1D DWT
  |
  v
line buffers for column DWT
  |
  v
column 1D DWT
  |
  v
subband streams
```

优点：

- 存储需求远低于整帧缓存。
- 可以连续处理视频流。
- 延迟以行数为单位，而不是整帧。

缺点：

- 控制复杂。
- 边界延拓更难。
- 多级分解需要更复杂的调度。

适合：

- 相机实时处理。
- 视频压缩前端。
- FPGA 片上缓存有限的场景。

## 9. 2D DWT 存储与地址规划

假设输入图像尺寸为 `W x H`，一级 DWT 后子带尺寸为：

```text
LL: ceil(W/2) x ceil(H/2)
LH: ceil(W/2) x floor(H/2)
HL: floor(W/2) x ceil(H/2)
HH: floor(W/2) x floor(H/2)
```

如果 `W` 和 `H` 都是偶数，四个子带尺寸相同：

```text
LL, LH, HL, HH: W/2 x H/2
```

常见 packed 内存布局：

```text
+----------------+----------------+
| LL             | HL             |
|                |                |
+----------------+----------------+
| LH             | HH             |
|                |                |
+----------------+----------------+
```

坐标映射：

```text
W_L = ceil(W/2)
W_H = floor(W/2)
H_L = ceil(H/2)
H_H = floor(H/2)

LL(x, y) -> out[x,       y]        // 0 <= x < W_L, 0 <= y < H_L
HL(x, y) -> out[x+W_L,   y]        // 0 <= x < W_H, 0 <= y < H_L
LH(x, y) -> out[x,     y+H_L]      // 0 <= x < W_L, 0 <= y < H_H
HH(x, y) -> out[x+W_L, y+H_L]      // 0 <= x < W_H, 0 <= y < H_H
```

当 `W` 和 `H` 都为偶数时，上式退化为常见的 `W/2`、`H/2` 偏移；当宽高为奇数时，右侧和下侧子带必须从 `ceil` 尺寸后开始，否则会发生一列或一行地址重叠。

如果采用流式多端口输出，可以不立即 packed，而是输出：

```text
ll_valid, ll_data
lh_valid, lh_data
hl_valid, hl_data
hh_valid, hh_data
```

后续由 DMA 或 memory writer 负责写入目标布局。

## 10. 边界处理

DWT 需要访问相邻样本。例如 5/3 的 `H[k]` 需要 `s[k]` 和 `s[k+1]`，当 `k` 到达末尾时会越界。

常见边界策略：

| 策略 | 说明 | 硬件复杂度 | 推荐程度 |
|---|---|---:|---:|
| zero padding | 越界补 0 | 低 | 低 |
| repeat edge | 重复边界样本 | 低 | 中 |
| symmetric extension | 对称延拓 | 中 | 高 |
| periodic extension | 周期延拓 | 中 | 中 |

推荐 symmetric extension：

```text
x[-1]   = x[0]
x[-2]   = x[1]
x[N]    = x[N-1]
x[N+1]  = x[N-2]
```

对 5/3 lifting，硬件数据通路通常已经拆成偶序列 `S` 和奇序列 `D`。此时要把边界规则落到 `S/D` 上，而不是只在原始 `x` 上口头说明。本文推荐对本级 lifting 需要访问的越界点使用边界样本重复：

```text
S[-1]      = S[0]
S[len(S)]  = S[len(S)-1]
D[-1]      = D[0]
D[len(D)]  = D[len(D)-1]
```

这与 5/3 相邻访问在 symmetric extension 下的端点行为一致，也最容易在 RTL 中实现。若项目希望严格复现某个软件库的 extension 模式，需要用该库生成短序列测试向量，例如 `N=1,2,3,4,5`，逐点锁定边界输出。

边界实现建议：

- 在 `boundary_ext` 模块中集中处理，不要散落在 predict/update 逻辑里。
- 行方向和列方向使用相同策略。
- 软件 golden model 必须与 RTL 完全一致。
- 对奇数长度输入单独写测试用例。

## 11. 定点位宽设计

### 11.1 5/3 位宽

设输入为有符号或无符号 `B` bit。硬件内部建议扩展位宽：

```text
IN_W      = B
WORK_W    = B + 2 或 B + 3
OUTPUT_W  = WORK_W 或按系统要求截断
```

原因：

- 高频 `H` 是奇数样本减预测值，可能比原输入多 1 bit。
- 低频 `L` 是偶数样本加高频更新值，也可能增长。
- 多级 DWT 会继续放大动态范围。

经验建议：

| 输入类型 | 输入位宽 | 单级内部位宽 | 三级内部位宽 |
|---|---:|---:|---:|
| 8-bit unsigned image | 8 | 11 或 12 | 14 到 16 |
| 10-bit sensor | 10 | 13 或 14 | 16 到 18 |
| 12-bit sensor | 12 | 15 或 16 | 18 到 20 |
| 16-bit signal | 16 | 19 或 20 | 22 到 24 |

### 11.2 有符号处理

即使输入图像是无符号像素，DWT 高频子带也可能为负数。因此内部和输出建议使用有符号二补码。

输入预处理：

```text
signed_x = zero_extend(unsigned_x)
```

也可以先做中心化：

```text
signed_x = unsigned_x - 2^(B-1)
```

但中心化会改变数值范围和重构流程。第一版建议不中心化，只把无符号像素零扩展到更宽的 signed 工作位宽。不要把 8-bit/10-bit 像素按原位宽 sign-extend，否则大于半幅值的像素会被错误解释为负数。

### 11.3 舍入与截断

5/3 推荐使用公式中固定的整数舍入：

```text
predict: (s[k] + s[k+1]) >>> 1
update : (H[k-1] + H[k] + 2) >>> 2
```

在 Verilog/SystemVerilog 里，`/ 2`、`/ 4` 对负数的舍入方向可能与 `>>>` 表达的 floor right shift 不一致；golden model 里也不要混用 C 语言的整数除法和 Python 的 `//` 而不加说明。建议在软件模型中写独立函数，例如 `floor_div_pow2(value, shift)`，并用短向量覆盖负数输入。

9/7 推荐在每个常数乘法后进行明确舍入：

```text
prod = x * coef_fixed
y = signed_round_shift(prod, COEF_FRAC)
```

所有舍入规则都应写入参数说明，避免软件模型、RTL 和后处理结果不一致。

当前工程固定：

```text
COEF_FRAC = 14
ROUND_POS = 8192
ROUND_NEG = 8191
```

RTL 的 `round_q14_product()` 与 Python golden model 的 `signed_round_shift()` 必须保持一致。CSD/NAF 优化只改变常数乘法的硬件实现方式，不改变乘积值和 rounding 位置；也就是说，`const_mult_shift_add(x, coef_q14)` 必须与 `x * coef_q14` bit-exact。

## 12. 控制接口建议

### 12.1 流式输入接口

推荐使用 ready/valid 风格：

```text
input  clk
input  rst_n

input  in_valid
output in_ready
input  [IN_W-1:0] in_data
input  in_sof        // start of frame
input  in_eol        // end of line
input  in_eof        // end of frame
```

其中：

- `in_sof` 标记一帧开始。
- `in_eol` 标记一行结束。
- `in_eof` 标记一帧结束。
- `in_ready` 用于反压。

如果系统吞吐固定，也可以省略 `ready`，但验证和集成会不够灵活。

### 12.2 输出接口

四子带分离输出建议使用独立 valid/ready，避免假设四个子带一定同拍成组输出：

```text
output ll_valid
input  ll_ready
output signed [OUT_W-1:0] ll_data

output lh_valid
input  lh_ready
output signed [OUT_W-1:0] lh_data

output hl_valid
input  hl_ready
output signed [OUT_W-1:0] hl_data

output hh_valid
input  hh_ready
output signed [OUT_W-1:0] hh_data
```

或者使用单数据流加子带标记：

```text
output out_valid
input  out_ready
output signed [OUT_W-1:0] out_data
output [1:0] out_band
```

`out_band` 编码建议：

```text
00: LL
01: LH
10: HL
11: HH
```

如果系统希望四个子带以同一个 `out_valid` 同拍输出，需要在规格中额外约定输出调度：只有当 `LL/LH/HL/HH` 坐标都有效且可配对时才允许 group valid。奇数宽高、多级 DWT 或 line-based 架构下，这个假设通常会增加控制复杂度。

### 12.3 配置寄存器

建议提供以下配置：

| 寄存器 | 说明 |
|---|---|
| `cfg_width` | 图像宽度或一维信号长度 |
| `cfg_height` | 图像高度，1D 模式可设为 1 |
| `cfg_levels` | 分解级数 |
| `cfg_mode` | 1D / 2D |
| `cfg_wavelet` | 5/3 / 9/7 |
| `cfg_boundary` | 边界处理方式 |
| `cfg_start` | 启动 |
| `status_busy` | 忙状态 |
| `status_done` | 完成状态 |
| `status_error` | 配置非法或流错误 |

## 13. 多级 DWT 调度

多级 2D DWT 只对上一级 `LL` 继续分解。因此第 `level` 级处理的尺寸为：

```text
W_level = ceil(W / 2^(level - 1))
H_level = ceil(H / 2^(level - 1))
```

三级分解示意：

```text
Level 1 processes W x H
Level 2 processes ceil(W/2) x ceil(H/2)
Level 3 processes ceil(W/4) x ceil(H/4)
```

每一级的高频子带尺寸仍按本级输入尺寸分别取 `ceil/floor`。例如某一级输入为 `Wl x Hl`，则 `LL` 尺寸为 `ceil(Wl/2) x ceil(Hl/2)`，`HH` 尺寸为 `floor(Wl/2) x floor(Hl/2)`。

Frame-based 多级调度：

```text
for level in 0..LEVELS-1:
    read current LL region
    row DWT
    column DWT
    write four subbands back to memory
    next input region = new LL
```

Line-based 多级调度更复杂。推荐先完成一级 line-based，或者先使用 frame-based 做多级版本，再逐步优化缓存。

## 14. 参考 RTL 数据通路

### 14.1 1D 5/3 正变换伪代码

```text
function floor_div_pow2(value, shift):
    return floor(value / 2^shift)

function edge(seq, k):
    if k < 0:
        return seq[0]
    if k >= len(seq):
        return seq[len(seq)-1]
    return seq[k]

function dwt53_forward_1d(x):
    N = length(x)
    S = even samples x[0], x[2], x[4], ...
    D = odd  samples x[1], x[3], x[5], ...

    if len(D) == 0:
        return S, D

    for k in 0..len(D)-1:
        s0 = S[k]
        s1 = edge(S, k+1)
        D[k] = D[k] - floor_div_pow2(s0 + s1, 1)

    for k in 0..len(S)-1:
        d0 = edge(D, k-1)
        d1 = edge(D, k)
        S[k] = S[k] + floor_div_pow2(d0 + d1 + 2, 2)

    return S, D
```

### 14.2 1D 5/3 逆变换伪代码

```text
function dwt53_inverse_1d(S, D):
    if len(D) == 0:
        return interleave S and D

    for k in 0..len(S)-1:
        d0 = edge(D, k-1)
        d1 = edge(D, k)
        S[k] = S[k] - floor_div_pow2(d0 + d1 + 2, 2)

    for k in 0..len(D)-1:
        s0 = S[k]
        s1 = edge(S, k+1)
        D[k] = D[k] + floor_div_pow2(s0 + s1, 1)

    return interleave S and D
```

逆变换必须先撤销 update，再撤销 predict；顺序反过来会破坏无损重构。

### 14.3 2D 5/3 正变换伪代码

```text
function dwt53_forward_2d(image):
    H = image height
    W = image width

    for y in 0..H-1:
        row_L[y], row_H[y] = dwt53_forward_1d(image[y])

    for x in 0..ceil(W/2)-1:
        LL[:, x], LH[:, x] = dwt53_forward_1d(row_L[:, x])

    for x in 0..floor(W/2)-1:
        HL[:, x], HH[:, x] = dwt53_forward_1d(row_H[:, x])

    return LL, LH, HL, HH
```

### 14.4 RTL 模块层次建议

```text
dwt_top
  |
  +-- cfg_regs
  +-- stream_ctrl
  +-- dwt_1d_row
  |     +-- boundary_ext_row
  |     +-- even_odd_split
  |     +-- predict_53
  |     +-- update_53
  |
  +-- transpose_or_line_buffer
  |
  +-- dwt_1d_col
  |     +-- boundary_ext_col
  |     +-- predict_53
  |     +-- update_53
  |
  +-- subband_writer
  +-- status_ctrl
```

## 15. 性能估算

### 15.1 吞吐

如果 1D pipeline 达到一拍一个输入样本：

```text
throughput = 1 sample / cycle
```

对于 `W x H` 图像，一级 2D DWT 至少需要处理：

```text
row pass    : W * H samples
column pass : W * H samples
```

理论周期数约为：

```text
cycles ≈ 2 * W * H + pipeline_flush + boundary_overhead
```

如果行列变换可以通过 line-based 架构重叠，实际延迟可以低于完整两遍处理，但控制复杂度更高。

### 15.2 存储

Frame-based 一级 2D DWT 需要：

```text
input frame memory        : W * H * IN_W
intermediate row memory   : W * H * WORK_W
output frame memory       : W * H * OUT_W
```

若使用 in-place 或 ping-pong buffer，可以减少物理存储，但地址读写冲突、列访问 stride 和多级 `LL` 区域覆盖会更复杂。第一版为了验证清晰，建议先使用独立 intermediate/output 区域。

Line-based 主要需要若干行缓冲：

```text
line_buffer ≈ number_of_required_lines * ceil(W/2) * WORK_W
```

对 5/3 lifting，列方向更新需要相邻高频行，因此行缓冲数量通常与 predict/update pipeline 和边界策略有关。工程上可以先按 4 到 6 行工作缓存估算。

### 15.3 资源

5/3 一级 1D pipeline 大致资源：

| 资源 | 数量级 |
|---|---|
| 加法器/减法器 | 4 到 8 个 |
| 移位器 | 固定右移，通常为连线 |
| 乘法器/DSP | 0 |
| 寄存器 | 与流水级、位宽、窗口缓存相关 |
| SRAM/BRAM | 2D 列处理需要行缓冲 |

9/7 一级 1D pipeline 大致资源：

| 资源 | 数量级 |
|---|---|
| 常数乘法器 | 4 到 6 个，或用 CSD/NAF shift-add/sub 替代 |
| 加法器/减法器 | 8 到 16 个 |
| DSP | 取决于乘法器是否用 DSP 或移位加法 |
| 寄存器 | 高于 5/3 |
| SRAM/BRAM | 与 5/3 类似，但位宽更大 |

当前 N4 frame-based 9/7 综合结果仅作为前端趋势参考，综合 top 为 `dwt_2d_97_syn_top`，工艺库为本机 Nangate45：

| 版本 | 乘法实现 | critical path | setup slack | cell area | cells | seq cells |
|---|---|---:|---:|---:|---:|---:|
| N3 | partial-product pipeline | 5.27ns | 4.49ns | 19030.703961 | 10569 | 1845 |
| N4 | serial CSD accumulator | 4.88ns | 4.88ns | 17857.909943 | 10099 | 1811 |

N4 相比 N3 面积降低约 `6.16%`，但每个常系数乘需要按 signed digit term 串行累加，因此仿真/处理周期数增加。这一结果说明 CSD 优化需要结合调度方式评估：并行 CSD 不一定省面积，串行复用加法器才是当前 RTL 下更合适的面积优化点。

## 16. 验证方案

### 16.1 Golden Model

建议先写 Python 或 MATLAB golden model，固定：

- 输入位宽。
- 内部位宽。
- 边界策略。
- 舍入规则。
- 输出子带顺序。
- 多级分解顺序。
- 奇数宽高时的 `ceil/floor` 尺寸和 packed offset。
- 是否允许中间结果 wrap、saturate 或继续扩位。

RTL 输出必须逐点对比 golden model。

当前工程软件验证入口：

```bash
python3 -m unittest discover -s sw
```

该命令覆盖：

- CDF 5/3 软件模型和 vector 生成。
- CDF 9/7 Q2.14 fixed-point 软件模型。
- CSD/NAF 常系数乘法 `const_mult_shift_add(value, coef) == value * coef` 的随机和边界值 bit-exact 检查。

### 16.2 测试向量

建议覆盖：

| 用例 | 目的 |
|---|---|
| 全 0 输入 | 检查复位、边界、无假输出 |
| 常数输入 | 高频子带应接近 0 或符合整数边界结果 |
| 递增 ramp | 检查 predict/update 方向 |
| 单点 impulse | 检查滤波响应和边界 |
| 棋盘格 | 高频能量明显，检查 `HH` |
| 随机输入 | 压力测试逐点一致性 |
| 奇数宽度/高度 | 检查边界和子带尺寸 |
| 极短长度 `N=1/2/3` | 检查空 `D`、端点重复和 flush |
| 最大/最小值 | 检查溢出和饱和 |
| 多帧连续输入 | 检查帧间状态清零 |

### 16.3 5/3 无损重构验证

如果实现了逆变换，必须做：

```text
reconstructed = idwt53(dwt53(input))
assert reconstructed == input
```

需要逐点完全一致。若不一致，优先检查：

- predict/update 顺序。
- `+2` 舍入项是否一致。
- 算术右移是否正确处理负数。
- 边界延拓是否正反变换一致。
- 输出子带拼接顺序是否错误。

### 16.4 9/7 误差验证

9/7 是定点近似，若与浮点模型或图像质量目标比较，通常不能逐点无损。建议统计：

```text
max_abs_error
mean_abs_error
PSNR
SSIM
子带能量分布
```

并比较不同 `COEF_FRAC`、`WORK_W` 和舍入策略下的结果。

当前工程的 RTL 验证并不是与浮点 9/7 逐点比较，而是与 Q2.14 fixed-point golden vector 严格逐点一致：

```bash
make -C sim clean run_2d_97_vectors
make -C sim clean run_2d_97_line_stream_vectors
```

当前 N4 已覆盖 4 个 9/7 case：

| case | 尺寸 | 目的 |
|---|---:|---|
| zero | `8x8` | 复位、零输入、无假输出 |
| checker | `9x7` | 奇数宽高和高频能量 |
| random | `8x8` | 随机压力输入 |
| ramp | `17x15` | 大奇数尺寸和边界/地址 |

最近一次 N4 验收结果为：

```text
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0
$finish at simulation time 263895000 ps
```

N5.4c 9/7 line-stream 顶层复用同一组 fixed-point golden vector，允许输出按 `out_band` 交错；testbench 按 band-local counter 重排后比较：

```text
[PASS] tb_dwt_2d_97_vectors cases=4 checked=446 mismatches=0
$finish at simulation time 151415000 ps
```

### 16.5 DC 前端综合与 QoR gate

当前工程只要求 VCS + DC 前端仿真/综合，不做 P&R/CTS/STA signoff。9/7 N4 的综合入口：

```bash
make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n4_qor
make -C syn/dc synth_2d_97_line_stream check_no_ver318 check_2d_97_line_qor
```

`check_2d_97_n4_qor` 读取 `syn/reports/dwt_2d_97_syn_top.qor.rpt`，默认门限：

```text
critical path <= 5.50ns
cell area     <= 19030.00
```

最近一次 N4 验收结果：

```text
PASS: critical path=4.88ns slack=4.88ns cell_area=17857.91
```

最近一次 N5.4c 9/7 line-stream DC 验收结果：

```text
PASS: critical path=4.51ns slack=5.25ns cell_area=21177.59
```

## 17. 常见错误

1. **把 `LH` 和 `HL` 定义混淆**
   - 必须在文档和代码中固定含义。
   - 本文定义 `LH = row low + column high`，`HL = row high + column low`。
   - 如果对接外部库，先用 impulse 或简单边缘图确认该库的命名方向。

2. **右移负数时使用逻辑右移**
   - DWT 高频可能为负。
   - 必须使用算术右移。

3. **边界样本和软件模型不一致**
   - 这是 RTL 与 golden model 不匹配最常见原因。

4. **没有为多级 DWT 扩展位宽**
   - 多级分解会增加动态范围。
   - 位宽不足会导致溢出或重构失败。

5. **valid 信号没有跟随流水线对齐**
   - predict/update 引入多级延迟。
   - `valid`、`sof`、`eol`、`eof` 都要一起打拍延迟。

6. **奇数长度处理不完整**
   - 图像宽度和高度不一定都是偶数。
   - `ceil/floor` 的子带尺寸要在规格中写清楚。

7. **行列变换中间结果转置处理错误**
   - Frame-based 架构常需要按列读取中间数据。
   - 地址生成器必须单独验证。

8. **把无符号输入错误 sign-extend**
   - 原始像素应先 zero-extend 到 signed 工作位宽。
   - 高频子带为负不代表输入像素也按原位宽有符号解释。

9. **奇数尺寸 packed 偏移仍使用 `W/2`、`H/2`**
   - packed 右半区偏移应使用 `ceil(W/2)`。
   - packed 下半区偏移应使用 `ceil(H/2)`。

10. **9/7 负数乘法结果舍入规则不明确**
    - 简单加正偏置再右移会改变负数的舍入方向。
    - 必须在规格中固定 signed rounding 策略并同步 RTL/golden model。

11. **把四子带强行同拍输出**
    - line-based 或奇数尺寸场景下，四个子带不一定天然同拍对齐。
    - 更稳妥的是独立子带流或带 `out_band` 的单流输出。

12. **把 CSD 表达式只当代数等价而不做 bit-exact 验证**
    - CSD/NAF shift-add/sub 必须在完整乘积宽度下等价于 `x * coef_q14`。
    - 若先截断再移位、符号扩展不足或 rounding 位置提前，都会导致 RTL 与 fixed-point golden 不一致。

13. **9/7 RTL 误差目标混淆**
    - 当前 RTL 验收是与 Q2.14 fixed-point golden vector 逐点一致。
    - PSNR/SSIM 是浮点质量或压缩质量评估指标，不应替代 RTL bit-exact 回归。

## 18. 推荐实现里程碑

### Milestone 1：一维 5/3 DWT

目标：

- 支持固定长度一维输入。
- 输出 `L/H` 两路数据。
- 与 Python golden model 逐点一致。

验收：

```text
random input -> RTL DWT == golden DWT
```

### Milestone 2：一维 5/3 IDWT

目标：

- 实现逆变换。
- 完成无损重构。

验收：

```text
IDWT(DWT(x)) == x
```

### Milestone 3：二维 Frame-based 5/3 DWT

目标：

- 支持 `W x H` 图像。
- 行变换和列变换分阶段完成。
- 输出 `LL/LH/HL/HH`。

验收：

```text
RTL subbands == golden subbands
```

### Milestone 4：二维 Line-based 5/3 DWT

目标：

- 减少整帧缓存。
- 支持连续像素流。
- 支持 ready/valid 反压。

验收：

```text
连续多帧输入无丢样
输出与 frame-based golden model 一致
```

### Milestone 5：9/7 DWT 扩展

目标：

- 增加定点常数乘法。
- 支持有损压缩质量分析。
- 当前工程已完成 2D frame-based 9/7 Q2.14 fixed-point RTL，并通过 VCS golden vector 和 DC/Nangate45 前端综合。
- N4 已将常数乘法优化为串行 CSD accumulator。

验收：

```text
RTL fixed-point subbands == Q2.14 golden subbands
DC QoR gate PASS
PSNR/误差统计达到系统指标（用于后续图像质量评估）
```

当前 N4 验收命令：

```bash
python3 -m unittest discover -s sw
make -C sim clean run_2d_97_vectors
make -C syn/dc clean synth_2d_97 check_no_ver318 check_2d_97_n4_qor
```

### Milestone 6：frame memory / line buffer 资源优化

目标：

- 将 frame-based 版本中的大寄存器数组逐步替换为更接近 SRAM/line buffer 的结构。
- 保持 5/3、9/7 golden vector 回归一致。
- 继续使用 VCS + DC 前端验证记录面积/时序变化。
- 完整 line-based 版本允许 `out_band` 交错输出；testbench 按 band-local index 重排后与 golden 对齐，避免为了保持 `LL -> LH -> HL -> HH` packed 顺序而重新引入完整子带缓存。

验收：

```text
VCS vector regression PASS
DC QoR 无新增 violated constraints
面积/寄存器数量相对 frame-based 基线下降
```

当前 N5.1 已完成 line-based testbench 的输出顺序解耦：

```text
actual stream -> (out_band, out_data)
checker      -> band_count[out_band] and packed golden offset
```

该机制兼容当前 M1 packed 输出，也能验证后续完整 line-based RTL 的交错输出。

当前 N5.2a 已新增 5/3 单列纵向 line-buffer 单元 `dwt53_col_line_buffer`，用于把行方向输出后的某一列按 y 顺序继续做列方向 lifting。该单元验证的是完整 2D line-based 架构中最关键的数据相关关系：

```text
row-low column  -> dwt53_col_line_buffer -> LL/LH stream
row-high column -> dwt53_col_line_buffer -> HL/HH stream
```

单列处理时不保存整列数组，而是保留当前 low、等待下一 low 的 raw high、上一预测 high，以及最多 3 项输出队列：

```text
even row low arrives:
  first low: latch open_low
  later low: finish previous high predict, update previous low, output low/high

odd row high arrives:
  latch raw_high
  if this is final row: use open_low as right boundary, output low/high

odd height final low:
  use previous predicted high as replicated high boundary, output tail low
```

该模块已覆盖 `N=1..6` 的短列边界测试，包含偶数长度、奇数长度和负数样本；DC/Nangate45 前端综合无 `VER-318`，critical path 为 2.19ns，cell area 为 1380.806024。

当前 N5.2b1 已在单列处理器之上实现 `dwt53_col_line_array`。该阵列把 `MAX_COLS` 个单列 processor 组合成一个可接入 2D 顶层的纵向处理块：

```text
in_col + in_data
  -> route to one dwt53_col_line_buffer
  -> per-column low/high output
  -> arbiter emits out_data/out_band/out_x/out_y
```

阵列通过 `cfg_base_band` 复用同一数据通路：

| 输入路径 | `cfg_base_band` | low 输出 | high 输出 |
|---|---:|---|---|
| row-low columns | 0 | `LL` | `LH` |
| row-high columns | 2 | `HL` | `HH` |

N5.2b1 已通过 VCS 两类路径自检，DC/Nangate45 前端综合无 `VER-318`，critical path 为 2.42ns，cell area 为 5425.868090。阵列 arbiter 采用 `(is_high, out_y, out_x)` 优先级，保证单一路径内各子带按 row-major 顺序输出。

当前 N5.2b2 已新增独立 5/3 full line-stream 顶层 `dwt_2d_53_line_stream`。它把行方向 5/3 lifting 的当前行结果直接送入两个 `dwt53_col_line_array`：

```text
input row
  -> row_in_mem
  -> row split/predict/update
  -> row_l_cur[x] -> low column array  -> LL/LH stream
  -> row_h_cur[x] -> high column array -> HL/HH stream
```

该顶层不再包含 M1 中的 `row_l_mem/row_h_mem` 全帧行变换结果数组，也不再包含 `ll_mem/lh_mem/hl_mem/hh_mem` 最终子带数组；只保留当前行输入缓存、当前行 row-low/row-high 缓存，以及 column array 内部每列所需的小状态。由于输出可能在输入尚未结束时产生，line vector testbench 已改为输入驱动和输出监控并行执行，并继续按 `out_band` 分带比较 packed golden。

N5.2b2 已通过 6 个 5/3 golden vector case 的 VCS 回归，`checked=764 mismatches=0`。DC/Nangate45 前端综合无 `VER-318`，critical path 为 2.94ns，setup slack 为 6.82ns，cell area 为 9703.946114，sequential cells 为 761。

当前 N5.2b3 已把默认 line-based 综合/仿真入口切换到新顶层，同时保留 M1 row-cache 作为 baseline：

| 命令 | 含义 |
|---|---|
| `make -C sim run_2d_line_vectors` | 默认 5/3 line-based VCS 回归，编译 `dwt_2d_53_line_stream`。 |
| `make -C sim run_2d_line_m1_vectors` | M1 row-cache baseline VCS 回归，编译旧 `dwt_2d_line`。 |
| `make -C syn/dc synth_2d_line` | 默认 5/3 line-based DC 综合，调用 `dwt_2d_53_line_stream_syn_top`。 |
| `make -C syn/dc synth_2d_line_m1` | M1 row-cache baseline DC 综合，调用 `dwt_2d_line_syn_top`。 |

这一步只切换工程默认入口，不删除旧 M1 RTL。当前 5x3 Nangate45 wrapper 的 DC 结果显示，full line-stream 默认入口为 `critical path=2.94ns`、`cell area=9703.946114`、`seq cells=761`；M1 baseline 为 `critical path=2.79ns`、`cell area=11162.157955`、`seq cells=1169`。后续可继续把 9/7 frame-based/N4 CSD 数据通路推进到 line-based 架构。

当前 N5.3 已新增 9/7 单列 column processor `dwt97_col_line_buffer`。它接收一列样本，按 split 后 low/high 序列执行与 frame-based 9/7 相同的 P1/U1/P2/U2/scale：

```text
column samples
  -> split low/high
  -> P1/U1/P2/U2 with edge-repeat on split sequences
  -> scale low by K, high by K_INV
  -> out_data/out_is_high/out_index
```

该模块沿用 N4 的 CSD/NAF signed digit 表和 serial accumulator，不引入通用乘法器；Q2.14 rounding 位置和 `sw/dwt97_model.py` 保持一致。VCS directed test 覆盖长度 1 到 6 和一个混合符号长度 8 case，共 29 个输出点，结果与 Python golden 一致。DC wrapper 同样使用 `MAX_LEN=8`，Nangate45 前端综合结果为 `critical path=4.57ns`、`cell area=4618.558106`、`seq cells=374`，无 violated constraints 和 `VER-318`。该模块作为 9/7 纵向 line-based 的单列核心单元，已在 N5.4b 中被封装到多列 array。

当前 N5.4b 已新增 9/7 多列 column array `dwt97_col_line_array`。它内部实例化多个 `dwt97_col_line_buffer`，通过 `in_col` 把 row-major 输入样本路由到对应列，并按 `(out_is_high, out_y, out_x)` 仲裁输出，保持每个子带内部 row-major 顺序。`cfg_base_band=0` 时列低频/高频输出映射到 `LL/LH`，`cfg_base_band=2` 时映射到 `HL/HH`。VCS directed test 覆盖 `LL/LH`、`HL/HH` 两类路径和长度 8 混合符号 case，共 46 个输出点，结果与 Python golden 一致；DC/Nangate45 前端综合结果为 `critical path=4.62ns`、`cell area=13997.718319`、`seq cells=1128`，无 violated constraints 和 `VER-318`。

当前 N5.4c 已新增完整 2D 9/7 line-stream 顶层 `dwt_2d_97_line_stream`。该顶层只缓存当前输入行 `row_in_mem` 和当前行的 `row_l_cur/row_h_cur`，行方向执行 Q2.14 P1/U1/P2/U2/scale 后，将 row-low 流送入 `cfg_base_band=0` 的 9/7 column array，将 row-high 流送入 `cfg_base_band=2` 的 9/7 column array。它不再保存 9/7 frame-based 顶层中的完整 `image_mem/row_l_mem/row_h_mem/ll/lh/hl/hh` 数组；列方向仍由每个 `dwt97_col_line_buffer` 保存单列 low/high 序列和 CSD 状态。VCS vector regression 复用 4 个 9/7 golden case，共 446 个输出点，结果与 Q2.14 golden 一致；DC/Nangate45 前端综合结果为 `critical path=4.51ns`、`cell area=21177.59`，无 violated constraints 和 `VER-318`。

当前 N5.4 已新增 QoR gate：`check_2d_53_line_qor` 检查 5/3 full line-stream top，`check_dwt97_col_line_qor` 检查 9/7 单列 processor，`check_dwt97_col_line_array_qor` 检查 9/7 多列 column array，`check_2d_97_line_qor` 检查 9/7 full line-stream top，`check_n5_line_qor` 聚合 5/3 line、9/7 column、9/7 column array、9/7 line 和既有 9/7 N4 frame gate。这样后续每次改动 line-based 或 9/7 CSD 路径时，都能同时守住功能和前端 QoR 红线。

### Milestone 7：9/7 MCM/adder graph 深化优化

目标：

- 在 N4 串行 CSD 基线上探索 MCM、adder graph 或更细 pipeline。
- 比较吞吐、延迟、cell area、critical path 的折中。

验收：

```text
CSD/MCM 乘积与普通常数乘 bit-exact
VCS 9/7 vector regression PASS
DC QoR 记录并优于选定基线
```

## 19. 建议参数默认值

第一版可采用：

| 参数 | 默认值 |
|---|---:|
| 小波类型 | CDF 5/3 |
| 模式 | 2D DWT |
| 分解级数 | 1 |
| 输入位宽 | 8 bit |
| 内部位宽 | 12 bit |
| 输出位宽 | 12 bit |
| 边界策略 | symmetric extension |
| 输出方式 | 四子带独立流或带 `out_band` 的单流 |
| 架构 | frame-based 起步，line-based 优化 |
| 接口 | ready/valid |

当前 9/7 frame-based 前端验证默认参数：

| 参数 | 当前值 |
|---|---:|
| 小波类型 | CDF 9/7 |
| 定点格式 | Q2.14 coefficients |
| 输入位宽 | 16 bit |
| 输出位宽 | 16 bit |
| 内部计算位宽 | `OUT_W + 6` |
| 乘法实现 | serial CSD accumulator |
| 综合库 | Nangate45 |
| 综合目标 | VCS + DC 前端验证 |

如果目标平台是 FPGA，第一版应避免复杂 DDR 调度，可以先使用片上 BRAM 或小尺寸图像做验证，例如：

```text
64 x 64
128 x 128
256 x 256
```

## 20. 总结

DWT 的硬件实现关键不在数学公式本身，而在数据流、缓存、边界和定点规则。工程上建议先实现 CDF 5/3 lifting，因为它不需要乘法器，资源小，容易做到逐点无损重构。完成一维正反变换后，再扩展到二维行列分离结构，最后根据实时性和存储预算选择 frame-based 或 line-based 架构。

推荐最终实现路径：

```text
1D 5/3 DWT
  -> 1D 5/3 IDWT
  -> 2D frame-based 5/3 DWT
  -> 2D line-based 5/3 DWT
  -> multi-level DWT
  -> 2D frame-based 9/7 fixed-point DWT
  -> 9/7 CSD/NAF 常系数乘法优化
  -> 5/3 与 9/7 full line-stream，允许 out_band 交错输出
  -> frame memory / line buffer / SRAM wrapper 资源优化
  -> MCM / adder graph / 更细 pipeline 深化优化
```

当前工程已经推进到 `2D frame-based 9/7 fixed-point DWT + N4 serial CSD accumulator + N5.4c 9/7 full line-stream 顶层`，并完成软件 golden、VCS vector regression 和 DC/Nangate45 前端综合 QoR gate。N5 已完成完整 line-based 流式主线：N5.1 已完成 line testbench 的 `out_band` 交错输出重排比较，N5.2a 已完成 5/3 单列纵向 line-buffer processor，N5.2b1 已完成 5/3 多列 column array，N5.2b2 已完成独立 5/3 full line-stream 顶层 `dwt_2d_53_line_stream` 的 VCS/DC 前端验证，N5.2b3 已把默认 5/3 line-based 入口切换到 full line-stream 并保留 M1 baseline，N5.3/N5.4/N5.4b 已完成 9/7 单列 column processor、多列 column array 和 N5 QoR gate，N5.4c 已完成 9/7 full line-stream 顶层。下一阶段重点是 memory wrapper/SRAM 边界、列缓存面积优化，以及常系数乘法吞吐/面积/时序折中。

只要边界策略、舍入规则和子带顺序在规格阶段固定，DWT 是一个非常适合作为硬件算法项目的模块：计算规则清晰、流水线友好、结果可视化明显，也能自然扩展到图像压缩、去噪、边缘检测和 AI 前处理链路。
