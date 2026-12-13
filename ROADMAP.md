# ROADMAP

派生自 [`docs/00-goals-and-scope.md`](docs/00-goals-and-scope.md) 的目标契约。

## 交付结构：闭环优先

组织单位是**闭环（L）**：一次 lab 侧能力切片 + 一次移植侧落地。
移植侧落地的定义（与 00-goals §4 接触面 1 一致）：设计文档进入
`docs/design/`、被 mlir-mutator issue 引用、其性质在 C++ 实现的
lit test 中复现。

**闭环串行：上一环闭合前，不开下一环的 lab 侧工作。** 桥接
（lab → 设计文档 → C++ pass → lit test）是本仓库全部价值的兑换点，
先通桥、再加深；lab 侧能力领先移植侧是债务，不是进度。

能力层 P1–P3 是闭环从中取材的库存（见文末），不是交付单位。
sidecar 线独立成环，与 lab 线互不阻塞。

## L0 —— 最小可移植闭环（当前焦点）

验证 lab → 设计文档 → C++ pass → lit test 的流水线端到端走通。

*移植目标：mlir-mutator 的 arith 策略切片（律游走）。*

lab 侧（从 P1 取全部现状、从 P2 取最小切片）：

- [x] 项编码 + 往返性质（P1）
- [x] parser/printer，在 seed 子集上字节稳定（P1）
- [ ] `cabal test` CI 全绿（本地已绿：3 × 1000；待首次推送）
- [ ] 最小律表：3–5 条恒等/吸收律（如 `addi(x, 0) = x`、
      `muli(x, 1) = x`、`subi(x, x) = 0`），每条标注它来自 MLIR
      哪条 canonicalization（P2 切片）
- [ ] 单步推导生成器：随机选律、随机选可应用位置，带种子可复现
      （P2 切片）
- [ ] `Z/2^n` 迷你求值器 + 性质 `eval (derive t) == eval t`，进入
      常规测试（P2 切片）

移植侧（闭合条件，缺一不可）：

- [ ] 设计文档 `docs/design/l0-arith-law-walk.md`：律游走结构、
      律表、到 mlir-mutator arith 策略 pass 的映射
- [ ] mlir-mutator 开 issue 引用该文档
- [ ] C++ 实现落地，lit test 复现原型性质：同 `(input, seed)`
      确定性、输出 parse + verify、求值器离线抽检等价

**闭合判定：** 移植侧三条全绿。律表不够用不是在 L0 内扩律表的理由，
那是 L1 的输入。

## L1 —— 律表扩展与推导加深

*依赖：L0 闭合。*

- 扩律：重结合、`muli(x, 2^k) → shift`、比较/谓词相关律等（P2 余量），
  出处标注纪律同 L0
- 多步推导链；推导深度与等价率的统计入口（供策略审计）
- 移植增量：扩充 L0 设计文档或追加文档，mlir-mutator 侧同一 issue
  或新 issue 承接，lit test 扩充

## L2 —— 序结构：dominance 与 splice

*依赖：L0 闭合。*
*动机案例：上游 bug
[#248386](https://github.com/llvm/llvm-project/issues/248386)——
`canonicalize` 违反"非递减"序不变量，详见
[`docs/00-goals-and-scope.md`](docs/00-goals-and-scope.md) §1.1。*

- dominance / 副作用顺序作为项表示上的偏序；反对称/传递性质（P3）
- 保序 splice 生成器：无法产出违反序不变量的程序；朴素 splice 的
  反例保留为回归测试（P3）
- 移植：splice 策略设计文档 + lit test

## L3 —— havoc：受控破律（规划）

*依赖：L1 闭合；mlir-mutator 侧确认 havoc 策略需求后启动。*

- 违反一条具名律的改写，被违反的律作为可报告属性携带
- 价值锚点：#248386 类 bug 的定向生成——合法 IR 中的隐性律违反，
  由下游 pass 的折叠/化简暴露
- 移植：havoc 策略设计文档 + lit test

## Sidecar 线 —— 离线 campaign 分析

面向 campaign 文本的批处理 CLI 工具；与 in-loop 功能的重叠是有意且
有界的：mlir-mutator 的 report-transforms pass 拥有热路径内的去重与
聚合，这些工具只服务人工批处理工作流。每环独立闭合：工具发布即闭合。

### v0 —— corpus 分诊（无依赖；今天就能跑 seed 文本）

- 浅层 tokenizer → 每个 seed 的特征集（op、dialect、类型、属性种类）
- 特征集格：极大 seed 的反链标记被支配的冗余输入；贪心 set cover 给
  出保特征并集的最小 corpus；单覆盖特征标记脆弱 seed
- [ ] `mlir-mutator-lab triage CORPUS [-o REPORT]`，markdown / JSON 输出

### v1 —— report 分析

*依赖：mlir-mutator 的 `report` dialect。*

- `report` dialect 子集的部分解析器
- 溯源半环聚合：seed × strategy → findings
- crash 聚类交叉表；跨 report 分片的可合并（幺半群）折叠

### v2 —— 策略审计

*依赖：mlir-mutator 的 `population` dialect 与 coverage-analysis pass。*

- 对策略 pass 决策的离线复核；永不进热路径
- 热带（min,+）半环：到新覆盖特征的最短推导链

## 能力层库存（P1–P3）

闭环从这里取材；设计文档按能力层命名，供闭环引用。状态：

### P1 —— arith 子集的类型化项代数

*设计：`docs/design/p1-typed-term-algebra.md` · 实施记录：
`docs/dev/p1-implementation-notes.md`*

- [x] 项编码 + 往返性质
- [x] parser/printer，在 seed 子集上字节稳定

### P2 —— 等式推导引擎

- 最小切片（恒等/吸收律、单步推导、求值器与等价性质）→ L0 消化
- 余量：重结合、乘二变移位、比较/谓词相关律 → L1

### P3 —— 序结构：dominance 与副作用

- 序编码 + 反对称/传递性质 → L2
- 保序 splice 生成器 → L2
- 朴素 splice 的反例保留为回归测试 → L2

## 工程仪式（每个闭环）

- CHANGELOG 条目、版本号 bump、CI 全绿（haskell-actions/setup 的
  GHC）、Haddock 在 Hackage 上正常渲染、发布上传。发布仪式是交付物
  的一部分，不是事后杂务。
