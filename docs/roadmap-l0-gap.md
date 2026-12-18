# L0 / P1 差距对照

状态基准：`scratch` 分支（提交 `11b8d0a` + 2026-12-18 工作区改动：求值器与 extsi/trunci 解析）。

## 已有能力

| 能力 | 模块 | 状态 |
|---|---|---|
| 宽度类型与单例 | `Arith.Types` | 已完成：`Width`、`SWidth`、`KnownWidth`、`withKnownWidth`、`SomeWidth`、`geqWidth`、`parseWidthText` |
| 类型化项表示 | `Arith.Expr` | 已完成：`Expr w` GADT、`SomeExpr`、六种 op 构造、smart constructor、`ArithError`、手写 `Eq`/`Show` |
| 确定性打印器 | `Arith.Print` | 已完成：`printExpr`、`printSomeExpr`、`printModule`，后序 SSA 命名，支持全部六种 op |
| 最小律表 | `Arith.Laws` | 已完成：18 条律（出处见源码注释）；`tests/cases/laws/` 下每律一对 `.mlir`/`.expected.mlir` 做读入校验，用例表由律表自动推导 |
| 单步推导生成器 | `Arith.Derive` | 已完成：`deriveOnce` / `deriveSome`，候选（律×位置）展平后按种子选一个，路径用 `Step` 表示 |
| 模块解析与 SSA 消解 | `Parser`（通用骨架）+ `Arith.Parser`（方言表） | 通用层对方言零知识，op 由 `OpTable` 注入；arith 六 op 支持、含重复定义/未定义/单次使用检查、宽度匹配、转换方向与常量范围检查；解析结束只保留最终 `SomeExpr` |
| 命令行入口 | `app/Main.hs` | 读入 `.mlir` 文件并解析，打印 MLIR 文本 |
| 测试 | `tests/Spec.hs`、`tests/Gen.hs`、`tests/cases/` | 71 条固定断言通过；QuickCheck 生成器（含收缩）与 5 条性质 ×1000 通过：roundtrip、`eval (derive t) == eval t`、extsi/trunci 方向律、`eval (chain t) == eval t` |
| Z/2^n 求值器 + 等价性质 | `Arith.Eval` 已实现：`evalExpr` / `evalSomeExpr`，规范代表元 [0,2^n)；固定用例 + seed 扫描 + QuickCheck 全量性质均验证 `eval (derive t) == eval t` | — |

## L0 lab 侧差距

| L0 要求 | 当前状态 | 还缺什么 |
|---|---|---|
| 项编码 + 往返性质（P1） | 编码、打印器、全部 op 解析完成；QuickCheck roundtrip 性质 ×1000 通过（`tests/Gen.hs` 生成器 + 收缩器） | — |
| parser/printer，在 seed 子集上字节稳定（P1） | 六种 op 全支持；roundtrip 性质覆盖确定性 | — |
| `cabal test` CI 全绿 | 本地 36 条固定测试 + 4 条 QuickCheck ×1000 全绿 | CI workflow 未恢复 |
| 最小律表 | 18 条根节点律（含 2 条不缩项交换律、3 条转换塌缩）接入单步与多步推导；soundness 由 `eval (derive t) == eval t` 与 `eval (chain t) == eval t` 性质在随机项上实证 | — |
| 单步推导生成器 | `Arith.Derive` 已实现：`deriveOnce` / `deriveSome` + `deriveChain` 多步闭环（步数预算兜底） | 统计入口属于 L1 |
| `Z/2^n` 迷你求值器 + 等价性质 | `Arith.Eval` 已实现；任意生成项上的等价性质 ×1000 通过 | — |

## L0 移植侧差距（闭合条件，全部未开始）

- [ ] 设计文档 `docs/design/l0-arith-law-walk.md`：律游走结构、律表、到 mlir-mutator arith 策略 pass 的映射
- [ ] mlir-mutator 开 issue 引用该文档
- [ ] C++ 实现落地，lit test 复现原型性质：同 `(input, seed)` 确定性、输出 parse + verify、求值器离线抽检等价

## 其他缺口

- **错误分类**：当前所有解析/语义错误都走 `ParseErrorBundle` / `Text`，原 P1 设计区分 `SyntaxFailure`、`ScopeFailure` 与 `ArithError`。
- **工程与文档**：`scratch` 分支没有 README、CHANGELOG、CI 配置。
- **移植侧**：三条闭合条件完全未开始。

## 建议推进顺序

1. 恢复/建立 CI 与测试入口。
2. 编写 `docs/design/l0-arith-law-walk.md`，推进 mlir-mutator issue 与 C++/lit test 闭合。
