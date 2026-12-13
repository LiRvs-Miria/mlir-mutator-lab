# 设计：P1 —— arith 子集的类型化项代数

状态：已实现（见 `docs/dev/p1-implementation-notes.md`）
范围：lab 线，阶段 P1
依赖：无

## 1. 目标

在 mlir-mutator 的变异策略以 C++ 存在之前，给它一个类型化的、经律
检查的项表示。P1 交付表示及其合法性门禁；P2 在其上加等式推导；P3
加序结构。

指导规则（README 规则 3）：*能由构造合法就由构造，否则靠律。* 下面
的每个合法性决策都明确放在这条线的某一侧。

## 2. 子集

| 维度 | 包含 | 推迟 |
|---|---|---|
| 类型 | `i8`、`i16`、`i32`、`i64` | `i1`、`index`、浮点、向量 |
| op | `arith.constant`、`arith.addi`、`arith.subi`、`arith.muli`、`arith.extsi`、`arith.trunci` | 其余全部 |
| 形状 | 树形 SSA——每个定义**恰好被用一次** | 共享 / DAG |
| 符号性 | 无符号 op，`Z/2^n` 语义（P2 才可执行） | 带符号的比较 op |

子集随策略需要生长；这里没有任何设计阻碍后续加 op。

## 3. 类型层设计

- `Width` = `W8 | W16 | W32 | W64`，提升到类型级；`SWidth w` 是其
  单例，`KnownWidth w` 是字典类。
- `withKnownWidth :: SWidth w -> (KnownWidth w => a) -> a` 从任意
  见证人恢复字典。
- `SomeWidth` 携带见证人但**不携带字典**（`forall w. SomeWidth
  (SWidth w)`）；消费者用 `withKnownWidth` 恢复。理由：几个 smart
  constructor 手里只有裸见证（从 `resultWidth` 拿到的 `SWidth w`），
  却要把它装进错误值；带字典的 `SomeWidth` 在那里根本构造不出来。
- `geqWidth :: SWidth a -> SWidth b -> Maybe (a :~: b)` 提供类型
  等值证明，用于比较或解包存在量词打包的不同宽度的项。

## 4. 项及其不变量

`Expr w` —— 类型索引是该项**求值结果**的宽度。

| 构造子 | 不变量 | 强制方式 |
|---|---|---|
| `ConstI w v` | 带符号十进制范围 `[-2^(b-1), 2^b - 1]`，对齐 `arith.constant` 的检查 | 律（smart ctor `mkConstI`） |
| `AddI/SubI/MulI w a b` | 操作数与结果同宽 | **由构造**：`mkAddI` 等是全函数 |
| `ExtSI w a w'` | 目标严格宽于源，对齐 `arith.extsi` | 律（`mkExtSI`，错误 `IllegalExtend`） |
| `TruncI w a w'` | 目标严格窄于源 | 律（`mkTruncI`，错误 `IllegalTrunc`） |

注意这个设计暴露出的 GADT 细节：二元 op 的源宽度就是类型索引；
转换 op 不是。所以 `resultWidth :: Expr w -> SWidth w` 返回的是索引
（值宽度），而 `Eq` 必须先用 `geqWidth` 比较转换的**源**宽度才能比较
孩子。stock deriving 产生不了这些实例——它们是手写的。

## 5. 打印：确定性 SSA 线性化

`printExpr` 每个子项输出一行 op，名字按后序分配（`%0`、`%1`、...）；
整个项的结果是最后一行的名字。两个性质使它成为门禁的不动点：

1. 打印器从不输出共享，所以每个打印出来的流都是一棵树；
2. 命名是确定性的，所以 `parse . print . parse . print` 字节稳定。

示例：

```
%0 = arith.constant 7 : i8
%1 = arith.extsi %0 : i8 to i32
%2 = arith.constant 1 : i32
%3 = arith.addi %1, %2 : i32
```

## 6. 解析：语法层 + 合法性门禁

解析分两相，语法错误与合法性错误从不混淆：

1. **原始语法**（`RawLine`）：每种行形一个 megaparsec 解析器，不涉及
   作用域。
2. **消解**（`resolve`）：对所有行做单次 fold，环境是活跃（未消费）
   定义集；引用即删除，同一 id 的第二次引用失败；**最后一行**处理完
   之后，环境必须恰好是 `{lastId: 结果}`——其他任何情况都是死值或
   共享使用。

消解层通过生成器使用的同一批 smart constructor 复查每条不变量：
文本中的非法范围、非法宽度移动会被当作 `ScopeFailure` 拒绝，而不是
被静默接受。推论：**一个能打印并能解析回去的项，必然通过了子集的
完整合法性门禁。** roundtrip 性质断言的就是这句话。

错误分类：`ArithError`（合法性：`ConstOutOfRange`、`IllegalExtend`、
`IllegalTrunc`）vs `ParseFailure`（`SyntaxFailure` 来自 megaparsec
bundle，`ScopeFailure` 来自消解层）。

## 7. 性质（P1 的验收）

| 性质 | 陈述 | 防守对象 |
|---|---|---|
| roundtrip | `parse(print(t))` 成功且重打印字节相同 | printer/parser 漂移、绕过门禁 |
| trunci 律 | `mkTruncI` 恰好接受严格变窄的移动；拒绝恰好是 `IllegalTrunc` | 不变量相对 arith verifier 的漂移 |
| extsi 律 | 同上，严格变宽 / `IllegalExtend` | 同上 |

生成器纪律：转换出现在操作数位置（真实 MLIR 形状）；源由构造合法；
整个项保持在目标宽度内。

## 8. 非目标（P1）

- 共享/DAG 形状：设计上排除（树形 SSA）；若某策略需要多次使用的值
  再回来重审。
- 带符号性的 op、比较 op：P2+。
- `eval`：P2 定义 `Z/2^n` 求值器及其等价性质；P1 的项是结构，不是
  计算。

## 9. 移植注记（前向到闭环）

- "构造/律"的划分直接映射到 C++："由构造"变成类型和全函数 builder；
  "由律"变成 verifier 式检查加 lit test 复刻 QuickCheck 性质。
- parse/print 门禁变成：mutator 输出必须能在消费者的 registry 里
  往返（mlir-mutator M1 验收，"每个输出都能在消费者的 registry 下
  解析"）。
