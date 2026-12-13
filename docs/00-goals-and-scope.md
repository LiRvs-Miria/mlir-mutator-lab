# 00 —— 目标、需求与范围

本文档是本仓库的顶层契约：为什么存在、必须做什么、禁止做什么、与
mlir-mutator 的关系如何。其余一切（`../README.md`、`../ROADMAP.md`、
`docs/design/*`）都从它派生。此处记录的定位决策只能通过显式决策修改，
不能漂移。

## 1. 背景

mlir-mutator 是语义导向的 MLIR 变异基础设施：变异应该沿语义一致性
走——遵守 verifier 的规则保持合法，按操作自身的代数保持有意义——而
不是搬运字节。今天它从 bit flip 出发，便宜且安全。规划中的策略
（arith、splice、havoc）与分析 pass（coverage、策略选择、report）
如果用朴素的命令式逻辑实现，会在不知不觉中丢失可靠性：每次合并都是
临场拍板，每次合法性检查都是没有证明过的 if。

能扩展的机制是代数的：

| mutator 的需求 | 代数结构 |
|---|---|
| 程序的类型正确合成 | 范畴：对象 = 类型，态射 = 程序 |
| 保语义的 `arith` 变换 | `Z/2^n` 上的环/半环等式 |
| dominance 与副作用合法性 | 偏序、单调映射 |
| 保语义变异 | 等式理论中的随机游走 |
| havoc | 受控地违反一条具名律 |
| 数据流式分析 | join-semilattice + 单调 transfer（Knaster–Tarski） |

C++ 表达不了"由构造合法"（没有 GADT，没有对程序形状的类型级约束）：
在那里，合法性只能是事后过滤器。Haskell 可以。所以这套代数的设计
媒介是 Haskell，交付到 mlir-mutator 的产物是**经过验证的设计**——
原型加机器检查过的律——移植为 C++ 策略 pass，其性质在 lit test 中
复现。

### 1.1 动机案例：上游 bug #248386

2026-12，mlir-opt-fuzzer × mlir-mutator 的属性 bitflip 在上游打出
[llvm/llvm-project#248386](https://github.com/llvm/llvm-project/issues/248386)
（修复：[#248800](https://github.com/llvm/llvm-project/pull/248800)）。
变异产出的 `shard.sharding` 本身合法——`sharded_dims_offsets` 以动态
值承载，verifier 无法检查序；随后 `canonicalize` 的常量折叠把动态
offsets 物化为静态 `[0, 9, 2]`，违反"非递减"这条序不变量，折叠结果
成了无法通过自家 verifier 的非法 IR（按 fold 的合同应折叠到
`ub.poison`）。

这是本仓库要形式化的 bug 类的第一个实证样本，对应 §1 映射表的
三行：

- **观察**：一个语义改写（fold）违反了一条具名的序/代数律——
  此类 bug 在上游真实存在且可复现；
- **防御（P2/P3）**：律与序结构在项表示上显式化，合法变换由构造
  保律保序——预防此类 bug；
- **攻击（havoc）**：受控地违反一条具名律——正是定向生成此类
  bug 的形式化。

上游观察、移植防御、变异攻击是同一个代数的三个面。

## 2. 目标，按优先级

- **G1 —— 经过验证的变异策略设计（主要）。** 对 mlir-mutator 的每个
  策略或分析：在此建模为类型化项代数/序结构，验证其律，交付一份设计
  文档供 C++ pass 实现，性质在 lit test 中复现。
- **G2 —— 离线 campaign 分析（sidecar 线）。** 面向 campaign 文本
  产物的批处理 CLI 工具：corpus 分诊、report 分析、策略审计。面向
  人，永不进热循环。
- **G3 —— 手艺与理论练习（从属）。** 本仓库同时是作者在代数、范畴
  论和 Haskell 工程手艺（CI、发布、haddock、版本纪律）上的工作场。

**冲突规则：** 当一个决策在工具目标和练习目标之间给出不同答案时，
工具优先。练习价值从工具所需的选项中获取——反之不行。例：JSON 输出
用 Aeson，而不是为了练 parser combinator 手搓一个解析器。

## 3. 范围边界（本仓库不是什么）

1. **不是执行引擎。** 绝不在 campaign 中途做任何决策；fuzzing 热循环
   属于 mlir-mutator 的 MLIR pass。
2. **不链接 MLIR。** 文本是唯一契约。需要读 MLIR dialect 的地方，本
   仓库自带该 dialect 子集的部分解析器。
3. **不是通用 MLIR 工具。** 不做 Haskell 版 `mlir-opt`；不为上游做
   dialect 基础设施。
4. **不是通用 fuzzer 工具。** corpus/coverage 机制的范围限定在
   mlir-mutator 的产物，不泛化到其他 fuzzer。
5. **不是为代数而代数的库。** 通用结构（semilattice、semiring）只
   在有具体消费者（某个策略设计或某个 sidecar 工具）使用时才存在。

## 4. 与 mlir-mutator 的集成契约

构造上就是松耦合；四个接触面，无链接、无 FFI（GHC 的 runtime 和
仅有的 C ABI 使链接进 C++ pass 在设计上就不可行，不是被遗漏）：

| # | 方向 | 通道 | 消费者 |
|---|---|---|---|
| 1 | lab → mutator | 设计文档（`docs/design/`），被 mutator 的 issue 引用；性质复现为 lit test | 策略/分析 pass（ROADMAP：闭环 L0 起） |
| 2 | mutator → lab | campaign 文本产物（seed corpus、`report` dialect 文本） | sidecar CLI 工具（v0–v2） |
| 3 | lab → mutator CI | `Z/2^n` 求值器作为变异输出的差分测试 oracle | 离线批检查，可选，钉住版本 |
| 4 | mutator → lab | `mutator-opt` 的文本进/出 | 解析器子集以此形态为目标 |

注：mlir-mutator 自己的 report-transforms pass 拥有热路径内的去重与
聚合；sidecar 线只服务离线的、面向人的工作流。

移植按**闭环**交付（见 ROADMAP「交付结构：闭环优先」）：首个闭环在
P2 律表最小可用时启动，不等能力层（P1–P3）全部完成；上一环闭合前
不开下一环的 lab 侧工作。此为显式定位决策（2026-12-13），不得漂移。

## 5. 用户

当前：仅作者本人，同时是设计者和唯一操作者。对其他 mlir-mutator
用户的公共价值是愿景，不得驱动过早的泛化：在出现第二个调用者之前，
不做 API 稳定性承诺。

## 6. 成功标准

- **G1：** mlir-mutator 使用的一个策略/分析引用了 lab 的设计文档，其
  C++ 实现在 lit test 中复现原型的性质（ROADMAP，闭环 L0 的移植侧）。
- **G2：** 一份来自真实 campaign 产物的分诊/审计报告，让人的下一步
  动作发生改变（corpus 缩小、脆弱 seed 被标记、过时策略被否决）。
- **G3：** 发布仪式每个里程碑都跑通——changelog、版本 bump、CI 全绿、
  Haddock 上 Hackage、发布上传——不需要别人提醒。

## 7. 文档地图

| 文档 | 角色 |
|---|---|
| 本文件 | 目标、需求、范围、冲突规则 |
| `../ROADMAP.md` | 里程碑、验收标准、依赖 |
| `../README.md` | 定位速览与设计规则 |
| `docs/design/*.md` | 逐里程碑设计（P1 起） |
| `docs/dev/*.md` | 逐里程碑实施记录与证据 |
