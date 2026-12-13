# 实施记录：P1 —— arith 子集的类型化项代数

状态：完成，3 × 1000 性质测试全绿，零警告
设计文档：`docs/design/p1-typed-term-algebra.md`

## 1. 落地内容

| 模块 | 职责 |
|---|---|
| `Arith.Types` | `Width`、单例 `SWidth`、`KnownWidth`、`withKnownWidth`、无字典 `SomeWidth`、`geqWidth` |
| `Arith.Expr` | `Expr` GADT、全函数 + 带检查的 smart constructor、`ArithError`、范围过滤的 `shrinkExpr`、手写 `Eq`/`Show` |
| `Arith.Print` | 后序 SSA 线性化（`State Int`），`printExpr` / `printSomeExpr` |
| `Arith.Parse` | 两相解析器（megaparsec 原始行 → `resolve` fold）、`SomeExpr`、`ParseFailure` |
| `test/Spec.hs` | 生成器 + `Arbitrary` 实例 + 三条性质 |

构建：`cabal build all`；测试：`cabal test all`（GHC 9.10.3、
cabal-install 3.16.1.0、`GHC2021` + 经 cabal 的 `OverloadedStrings`）。

## 2. 值得记住的决策

- **无字典 `SomeWidth`。** `mkExtSI` 从 `resultWidth a` 拿到源宽度的
  裸见证，还要把它装进 `IllegalExtend`。带字典的存在类型在那里根本
  构造不出来。消费者调用 `withKnownWidth` 即可从见证人恢复字典——
  这总是可行的。
- **`resultWidth`，而不是"源宽度"。** 对转换 op 而言，类型索引（值
  宽度）与构造子的第一个宽度字段不同。`resultWidth :: Expr w ->
  SWidth w` 返回索引；GADT 初稿里有个 `sourceWidth` 返回字段宽度的
  函数，对 `ExtSI`/`TruncI` 是类型错误的，那是第一个有实质内容的
  编译错误。
- **手写 `Eq`/`Show`。** 这个 GADT 上 stock deriving 非法：对
  `ExtSI`/`TruncI`，字段宽度与结果索引不匹配，派生的等值无法比较
  字段。`Eq` 经 `geqWidth` 比较转换的源宽度（不等 ⇒ 不等），`Show`
  是结构化的。
- **`OverloadedStrings` 放 cabal 层**（`default-extensions`），不是
  每文件 pragma：parser 和 printer 里全是 `Text` 字面量，而光
  `GHC2021` 会让它们保持 `String`。
- **两相解析器。** 语法（`RawLine`，megaparsec，逐行、
  `errorBundlePretty` 报告）与消解完全分离——后者是普通 `foldM`——
  作用域与合法性错误是 `ScopeFailure`，永远不会是 parse error。

## 3. 性质抓到的 bug（战报）

### B1 —— 合法性不变量检查错了位置（真 bug）

`resolve` 先处理前 *n−1* 行，然后在处理最后一行**之前**检查"每个
活跃定义必须是最后一个 id"。但最后一行自己的引用恰在那个时刻要消费
定义——被最后一行消费的定义在检查点仍然活着，却被当成死值拒绝了。

最小失败项（打印形态）：

```
%0 = arith.constant 7 : i8
%1 = arith.extsi %0 : i8 to i32
%2 = arith.constant 1 : i32
%3 = arith.addi %1, %2 : i32
```

前三行处理后环境是 `{%1, %2}`；两者都被 `%3` 消费，而 `%3` 还没跑。
检查把 `%1` 当成"从未使用"拒绝了。注意 `%0` 在同一检查点活着只是
因为它早被消费了——检查的结论取决于它**在哪里**跑，这正是坏味道。

修复：处理**全部**行，然后断言最终环境恰为 `{lastId: 结果}`。
单次使用、重复定义、use-before-def 仍留在 `step` 里、在引用时刻
报错。

一个从单 op 项（`%0 = arith.constant 42 : i32`）开始的手写测试套件
对 bug 版本会全绿：没有 init 行，检查是空转。bug 只在"早期定义被
最后一行消费"的形状上显形——随机生成立刻就会产生这种形状。

### B2 —— 收缩风暴（让 B1 看起来像死机）

B1 让 roundtrip 失败后，QuickCheck 进入收缩，而初版 `shrinkExpr`
埋了两颗雷：

1. 常量候选里有 `v - 1`：从满量程 `i64` 常量（≈ -9.2e18）走向合法
   区间要 ~9e9 次迭代，每次都要重跑 print+parse；
2. 二元 op 的操作数做笛卡尔积收缩
   （`[AddI a' b' | a' <- shrink a, b' <- shrink b]`）：随深度指数
   增长。

叠加：~70 分钟纯 CPU，无输出——看起来像死机。

修复：删掉 `v - 1`；只保留折半 + 小常数、范围过滤；操作数按单维
收缩。现在收缩有界，并能给出最小反例。

## 4. 工具链备忘（复现环境用）

- ghcup 配 USTC 镜像：`~/.ghcup/config.yaml` 把
  `downloads.haskell.org`、`raw.githubusercontent.com`、`github.com`
  映射到 `mirrors.ustc.edu.cn`；注意 USTC 对 bindist URL 会拒绝
  curl 默认 UA（403）——export `GHCUP_CURL_OPTS='-A curl/8'`。
- `~/.cabal/config` 把 Hackage repository 指到
  `https://mirrors.ustc.edu.cn/hackage/`。
- 系统依赖：`libgmp-dev`（GHC bindist 链接 `-lgmp`）。

## 5. 验证

```
$ cabal test all
+++ OK, passed 1000 tests.   （roundtrip，字节稳定）
+++ OK, passed 1000 tests.   （trunci 宽度律）
+++ OK, passed 1000 tests.   （extsi 宽度律）
Test suite mutator-lab-test: PASS
```

生成器按 QuickCheck 的 `sized` 缩放；转换出现在操作数位置、源由
构造合法。收缩带范围过滤、单维方向，已验证在满量程 `i64` 常量上
终止。

## 6. 已知缺口（带入 P2）

- 还没有求值器：P1 的项是结构不是计算；`Z/2^n` oracle 与
  `eval (derive t) == eval t` 属于 P2。
- 无共享；多次使用的操作数被门禁拒绝。
- `i1`、`index`、浮点、带符号性的 op 按设计缺席。
- `Arbitrary SomeExpr` 实例住在测试套件里（orphan，
  `-Wno-orphans`）：在出现非测试消费者之前可以接受，届时移到专用
  newtype 后面或独立的生成器模块。
