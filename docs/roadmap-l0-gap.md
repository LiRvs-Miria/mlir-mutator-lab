# L0 / P1 差距对照

状态基准：`scratch` 分支（提交 `11b8d0a` + 2026-12-18 工作区改动：求值器与 extsi/trunci 解析）。

## 已有能力

| 能力 | 模块 | 状态 |
|---|---|---|
| 宽度类型与单例 | `Arith.Types` | 已完成：`Width`、`SWidth`、`KnownWidth`、`withKnownWidth`、`SomeWidth`、`geqWidth`、`parseWidthText` |
| 类型化项表示 | `Arith.Expr` | 已完成：`Expr w` GADT、`SomeExpr`、六种 op 构造、smart constructor、`ArithError`、手写 `Eq`/`Show` |
| 确定性打印器 | `Arith.Print` | 已完成：`printExpr`、`printSomeExpr`、`printModule`，后序 SSA 命名，支持全部六种 op |
| 最小律表 | `Arith.Laws` | 已完成：5 条根节点恒等/吸收律，附 MLIR 出处；`tests/cases/law-*.mlir` 与期望文件做读入校验 |
| 单步推导生成器 | `Arith.Derive` | 已完成：`deriveOnce` / `deriveSome` / `deriveModuleOnce`，按种子随机选可应用律与位置，路径用 `Step` 表示 |
| 模块解析与 SSA 消解 | `Parser`、`Syntax` | 已完成：支持全部六种 op（`constant` / `addi` / `subi` / `muli` / `extsi` / `trunci`）；含重复定义/未定义/单次使用检查、宽度匹配、转换方向与常量范围检查；解析结束只保留最终 `SomeExpr` |
| 命令行入口 | `app/Main.hs` | 读入 `.mlir` 文件并解析，当前打印 Haskell 的 `Module` 调试形式 |
| 测试 | `tests/Spec.hs`、`tests/cases/` | 36 条固定测试通过：basic、add、宽度不匹配、重复使用、打印确定性、打印往返、extsi/trunci 解析与拒绝路径、转换链打印往返、5 条律的 MLIR 输入/期望校验、5 条单步推导测试、求值器单元语义与等价性质扫描 |
| Z/2^n 求值器 + 等价性质 | `Arith.Eval` 已实现：`evalExpr` / `evalSomeExpr` / `evalModule`，规范代表元 [0,2^n)；固定用例 + seed 0..63 扫描验证 `eval (derive t) == eval t` | 全量性质（任意生成项）待 QuickCheck 接入 |

## L0 lab 侧差距

| L0 要求 | 当前状态 | 还缺什么 |
|---|---|---|
| 项编码 + 往返性质（P1） | 编码、打印器与全部 op 解析已完成；固定用例往返通过 | 没有 QuickCheck 生成器/性质测试 |
| parser/printer，在 seed 子集上字节稳定（P1） | 解析器与打印器均支持全部六种 op；extsi/trunci 宽度方向检查已在解析路径验证 | 未做字节稳定性质的全子集扫描（待 QuickCheck） |
| `cabal test` CI 全绿 | 本地 36 条固定测试通过 | CI workflow 未恢复；当前不是 QuickCheck 3 × 1000 |
| 最小律表 | `Arith.Laws` 已加入 5 条根节点律：`add-zero`、`sub-self`、`sub-zero`、`mul-one`、`mul-zero`，均附 MLIR 出处；`tests/cases/law-*.mlir` 与对应的 `.expected.mlir` 读入校验 | 已接入 `Arith.Derive` 的单步推导；多步推导链属于 L1 |
| 单步推导生成器 | `Arith.Derive` 已实现：`deriveOnce` / `deriveSome` / `deriveModuleOnce`，按种子先选可应用律再选可应用位置（根或子项路径） | 多步推导链和统计入口属于 L1 |
| `Z/2^n` 迷你求值器 + 等价性质 | `Arith.Eval` 已实现；固定用例 + seed 0..63 扫描通过 `eval (derive t) == eval t` | 任意项上的全量性质待 QuickCheck |

## L0 移植侧差距（闭合条件，全部未开始）

- [ ] 设计文档 `docs/design/l0-arith-law-walk.md`：律游走结构、律表、到 mlir-mutator arith 策略 pass 的映射
- [ ] mlir-mutator 开 issue 引用该文档
- [ ] C++ 实现落地，lit test 复现原型性质：同 `(input, seed)` 确定性、输出 parse + verify、求值器离线抽检等价

## 其他缺口

- **错误分类**：当前所有解析/语义错误都走 `ParseErrorBundle` / `Text`，原 P1 设计区分 `SyntaxFailure`、`ScopeFailure` 与 `ArithError`。
- **属性测试**：没有 `Arbitrary SomeExpr`，没有 QuickCheck roundtrip / extsi 律 / trunci 律。
- **工程与文档**：`scratch` 分支没有 README、CHANGELOG、CI 配置。
- **移植侧**：上述三条闭合条件完全未开始。

## 建议推进顺序

1. 增加 QuickCheck 生成器与性质：roundtrip、extsi 宽度律、trunci 宽度律、`eval (derive t) == eval t` 全量性质。
2. 恢复/建立 CI 与测试入口。
3. 编写 `docs/design/l0-arith-law-walk.md`，推进 mlir-mutator issue 与 C++/lit test 闭合。
