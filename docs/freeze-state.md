# 冻结状态（2026-12-15）

恢复工作时的入口文档。

## 冻结基准

- 分支：`scratch`（已推送到 `origin/scratch`）
- 最新提交：`11b8d0a 单步推导生成器`
- 代码状态：干净，无未提交的源码改动
- 详细差距对照：[`roadmap-l0-gap.md`](roadmap-l0-gap.md)

## 当前已实现

| 模块 | 文件 | 内容 |
|---|---|---|
| 宽度与单例 | `src/MLIR/Mutator/Lab/Arith/Types.hs` | `Width`、`SWidth`、`KnownWidth`、`withKnownWidth`、`SomeWidth`、`geqWidth`、`parseWidthText` |
| 类型化项 | `src/MLIR/Mutator/Lab/Arith/Expr.hs` | `Expr w` GADT、`SomeExpr`、六种 op 构造、smart constructor、`ArithError`、手写 `Eq`/`Show` |
| 确定性打印 | `src/MLIR/Mutator/Lab/Arith/Print.hs` | `printExpr`、`printSomeExpr`、`printModule`，后序 SSA 命名，支持六种 op |
| 最小律表 | `src/MLIR/Mutator/Lab/Arith/Laws.hs` | 5 条根节点律：`add-zero`、`sub-self`、`sub-zero`、`mul-one`、`mul-zero`，附 MLIR 出处 |
| 单步推导 | `src/MLIR/Mutator/Lab/Arith/Derive.hs` | `deriveOnce` / `deriveSome` / `deriveModuleOnce`，按种子选可应用律和位置 |
| Z/2^n 求值器 | `src/MLIR/Mutator/Lab/Arith/Eval.hs` | `evalExpr` / `evalSomeExpr` / `evalModule`，规范代表元 [0,2^n)，extsi 按补码符号扩展、trunci 取模 |
| 解析与 SSA 消解 | `src/MLIR/Mutator/Lab/Parser.hs`、`Syntax.hs` | 支持全部六种 op：`module`、`constant`、`addi`、`subi`、`muli`、`extsi`、`trunci`；重复定义/未定义/单次使用/宽度匹配/转换方向/常量范围检查；解析后只保留最终 `SomeExpr` |
| CLI | `app/Main.hs` | 读文件并解析，打印 Haskell `Module` 调试形式（未接 `printModule`） |
| 测试 | `tests/Spec.hs`、`tests/Gen.hs`、`tests/cases/` | 36 条固定测试 + 4 条 QuickCheck 性质（各 ×1000）：roundtrip、`eval (derive t) == eval t`、extsi/trunci 方向律；`Gen.hs` 提供生成器与结构化收缩器 |

## 验证命令

```bash
cabal build all
cabal test all --test-show-details=direct
cabal run mlir-mutator-lab -- tests/cases/basic.mlir
```

手动看律或推导可在 GHCi 中用 `cabal repl`，导入 `MLIR.Mutator.Lab`；注意多行 `let` 要用 `:{` ... `:}` 包起来。

## 恢复后的待办（按优先级）

1. **CI 与工程仪式**：恢复 workflow、README、CHANGELOG 等。
2. **移植侧闭环**：编写 `docs/design/l0-arith-law-walk.md`，在 mlir-mutator 开 issue 引用，落地 C++ 实现和 lit test。

> 已完成（2026-12-18）：`Z/2^n` 求值器与等价性质、`extsi`/`trunci` 解析、QuickCheck 生成器/收缩器与四条性质。

## 注意点

- 律表目前只在根节点模式上定义；任意位置由 `Derive` 的递归遍历处理。
- `deriveOnce` 只做单步；多步推导链和统计入口属于 L1。
- 当前解析错误统一为 Megaparsec 文本，未细分 `SyntaxFailure` / `ScopeFailure` / `ArithError`。
- 律是宽度多态的 `forall w. Expr w -> Maybe (Expr w)`，输入输出宽度相同。
- `SomeExpr` 是存在类型包装；`Module` 只保留最终结果，SSA 名字在解析时消解。
- 算子解析暂未扩展 `extsi`/`trunci`，但 `Expr` 表示和打印器已经支持它们。
