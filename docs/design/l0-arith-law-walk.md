# L0 arith 律游走 → mlir-mutator 设计（l0-arith-law-walk）

状态：提案（2026-12-18）。原型：mlir-mutator-lab `scratch`（18 条律 + 单步/多步推导 + Z/2^n 求值器，71 断言 + 5 条 QuickCheck 性质全绿）。目标仓库：mlir-mutator（`lib/Strategies/` 策略 pass + `tools/mutator-opt` lit 驱动）。

## 1. 闭环契约

与 lab 侧相同的闭环，落在真实 MLIR 上：

- **确定性**：同 `(input, seed)` 产生相同的应用轨迹与相同的输出 IR。
- **合法性**：输出可被 MLIR parser 重新读入并通过 verify（原型性质："输出 parse + verify"）。
- **soundness**：每次律应用保持 `Z/2^n` 语义等值（原型性质："求值器离线抽检等价"）；C++ 侧不做在线求值，由 unittests 用 APInt 求值器抽检（`APInt` 就是 `Z/2^n` 的原生实现）。

## 2. 原型构件 → C++ 构件映射

| 原型（Haskell, lab） | C++（mlir-mutator） | 说明 |
|---|---|---|
| `Expr w` GADT 类型化项 | 真实 arith op 树 | 不需要类型化中间表示；op 树即项，宽度检查由 op 语义承担 |
| `lawPositions`（律×位置枚举，前序递归） | `ModuleOp::walk` 收集 `(律, Operation*)` 候选池 | walk 顺序确定 → 候选池顺序确定 → 确定性前提 |
| 结构相等 `b == b'`（树形 SSA，同值副本） | **MLIR `Value` 相等** | 真实 SSA 允许 multi-use，消去律直接匹配同一 `Value`，比原型更自然（原型用同值副本模拟） |
| `lawApply :: Expr w -> Maybe (Expr w)` | 每律一个 matcher+rewriter（`OpBuilder` 创建替换 op） | 逐律手写，见 §3；**不复用** MLIR canonicalizer（无 seed 控制、范围超集，见 §6 非目标） |
| 种子选候选（SplitMix64） | `std::mt19937 rng(rngSeed)` + 候选池均匀抽取 | 沿用 Bitflip 模式（shuffle 一次后 pop）；**非目标**：与 Haskell 轨迹跨语言一致（PRNG 不同，见 §6） |
| `deriveChain`（步数预算，无候选即停） | pass 内循环 `max-steps` 次，候选池空即停 | 见 §4 pass 规格 |
| `verifyInvariants` 失败即还原（Bitflip 先例） | `op->verifyInvariants()` 失败 → 还原 + `numRestores++` | 律 sound，还原应恒为 0；保留护栏 |
| `evalExpr`（Z/2^n 求值器） | unittests 内 APInt 求值器（离线抽检） | `APInt` 原生就是模 2^n 包装算术 |
| 71 断言 + 5 QC 性质 | lit 用例（确定性）+ unittests（等价抽检） | 见 §5 |

## 3. 律表 → C++ 规格（18 条）

原型律表：`mlir-mutator-lab/src/Arith/Laws.hs`。逐条 C++ 形态（`a`/`b`/`x`/`y` 为 `Value`，`c` 为 `IntegerAttr` 常量）：

| 律 | matcher | rewriter | 出处 | 缩项 |
|---|---|---|---|---|
| add-zero | `addi(x, c=0)` | x | `AddIOp::fold` | ✓ |
| sub-self | `subi(x, x)`（Value 相等） | constant 0 | `SubIOp::fold` | ✓ |
| sub-zero | `subi(x, c=0)` | x | `SubIOp::fold` | ✓ |
| mul-one | `muli(x, c=1)` | x | `MulIOp::fold` | ✓ |
| mul-zero | `muli(x, c=0)` | c=0 | `MulIOp::fold` | ✓ |
| add-comm | `addi(a, b)` | `addi(b, a)` | `Commutative` trait | ✗ |
| mul-comm | `muli(a, b)` | `muli(b, a)` | `Commutative` trait | ✗ |
| add-sub-cancel-l | `addi(subi(a, b), b)`（b 同 Value） | a | `AddIOp::fold` | ✓ |
| add-sub-cancel-r | `addi(b, subi(a, b))` | a | `AddIOp::fold` | ✓ |
| sub-add-cancel-l | `subi(addi(a, b), b)` | a | `SubIOp::fold` | ✓ |
| sub-add-cancel-r | `subi(addi(a, b), a)` | b | `SubIOp::fold` | ✓ |
| sub-sub-cancel | `subi(a, subi(a, b))` | b | `SubIOp::fold` | ✓ |
| add-mul-neg-r | `addi(x, muli(c=-1, y))` | `subi(x, y)` | `AddIMulNegativeOneRHS` pattern | ✓ |
| add-mul-neg-l | `addi(muli(c=-1, y), x)` | `subi(x, y)` | `AddIMulNegativeOneLHS` | ✓ |
| mul-const-merge | `muli(muli(x, c1), c2)` | `muli(x, c1*c2)`（APInt 包装） | `MulIMulIConstant` | ✓ |
| trunc-trunc | `trunci(trunci(x))` | `trunci(x)`（直达最窄） | 纯代数 | ✓ |
| ext-ext | `extsi(extsi(x))` | `extsi(x)`（直达最宽） | 纯代数 | ✓ |
| trunc-of-ext | `trunci(extsi(x))`，bits(dst) ≤ bits(src) | `trunci(x)`；相等时直接 x | 纯代数 | ✓ |

实现形态：单文件 `lib/Strategies/ArithLawWalk.cpp`，每律一个 `matchAndRewrite` 式的小函数或 `TypeSwitch` 分支；不改 `include/mlir/...`，不注册新 dialect。

## 4. Pass 规格

```tablegen
def MutatorArithLawWalkPass : Pass<"mutator-arith-law-walk", "ModuleOp"> {
  let summary = "Apply seeded arith law rewrites (L0 law-walk prototype)";
  let statistics = [attempts / hits / restores 同现有策略];
  let options = [
    Option<"rngSeed", "rng-seed", "unsigned", "0", "Seed for the mutation RNG">,
    Option<"maxSteps", "max-steps", "unsigned", "1", "Max law applications per run">,
  ];
}
```

算法（每步）：

1. **收池**：确定性 walk 全模块，对每个 arith op 依律表序尝试各律 matcher，命中则入池（`(律, op)`），同 op 多律全收；池按 walk 序排列。
2. **抽取**：`mt19937` 均匀抽一个候选。
3. **改写**：rewriter 用 `OpBuilder` 在原 op 位置创建替换 op，`replaceOp`；结果 op 跑 `verifyInvariants`，失败则删除替换、还原原 op（`restores++`，L0 预期恒 0）。
4. **计数与续行**：`attempts++`/`hits++`；循环至 `maxSteps` 或池空。

确定性要点：池序由 walk 序决定（固定）；抽取仅由 seed 决定；不改写顺序无关状态。溢出标志：携带 `overflow<nsw/nuw>` 的 op **跳过**（律只在 mod 2^n 语义下 sound；nsw 语义不同，L0 保守跳过，后续可改成"改写时丢弃标志"）。

## 5. 测试计划

- **lit（`test/Mutator/`）**：与 lab 的 18 对 fixture 1:1 移植——每律一个单候选输入（消除 seed 依赖）+ `RUN: mutator-opt --pass-pipeline 'mutator-arith-law-walk{rng-seed=42}' %s | FileCheck %s`；另加一条多候选确定性用例：同一 RUN 里跑两遍同 seed `diff` 相等。
- **unittests**：手建小型 IR（覆盖 18 律命中形态），APInt 求值器断言改写前后等值——对应 lab 的 `eval (derive t) == eval t`。
- **统计冒烟**：`attempts ≥ hits`、`restores == 0`。

## 6. 非目标（L0 明确不做）

- 不复用/触发 MLIR canonicalizer（`applyPatternsGreedily`）：无 seed 控制、改写范围超集，破坏确定性契约。
- 不追求与 Haskell 原型的**轨迹**跨语言一致（PRNG 与候选序不同）；一致的是**契约性质**（确定性、合法性、等值）。求值器离线抽检即可对账。
- 不接 FuzzerAdapter/Seed 方言/Population（既有 L1+ 集成面）。
- 不处理 `nsw/nuw` op（跳过）；不做 tensor 等其他方言。

## 7. 里程碑

1. pass 骨架（Passes.td + 空实现 + lit 冒烟）
2. 基础六律 + 单候选 lit 用例
3. 消去五律（Value 相等）+ 负一/常数合并
4. 交换两律 + 转换塌缩三律
5. unittests APInt 等价抽检 + 确定性双跑用例 + 统计冒烟

## 8. 遗留问题

- `mutator-opt` 现有 `--mutate` 管线如何与新 pass 组合（单跑 or 并入 pipeline）；`--max-steps` 默认值（建议 1，与 Bitflip"一次成功提交"语义对齐）。
- 消去律在 multi-use SSA 下的命中频率高于原型（原型树形需同值副本），lit 用例的输入形态建议与原型 fixture 保持一致以便对照，pass 行为以 Value 相等为准。
