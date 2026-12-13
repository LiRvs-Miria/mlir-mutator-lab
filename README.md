# mlir-mutator-lab

[mlir-mutator](https://github.com/LiRvs-Miria/mlir-mutator) 的变异代数实验室。

完整的需求、目标与范围：[`docs/00-goals-and-scope.md`](docs/00-goals-and-scope.md)。

mlir-mutator 是语义导向的：变异应该沿着语义一致性走，而不是搬运字节。当策略从 bitflip 成长到 arith / splice / havoc，"合法 IR"必须从**事后过滤**变成**构造性质**。这需要代数：

- 类型化项合成——对象是类型，程序是态射，变异合法即合成仍然良定义；
- 等式律——`arith` canonicalization 就是 `Z/2^n` 上的环/半环恒等式；保语义变异是在等式理论中的随机游走，havoc 是**受控**的破律；
- 序结构——SSA dominance 与 side-effect 顺序都是偏序，合法 splice 是保序映射。

本仓库在这一切成为 C++ pass **之前**完成代数工作：类型化项代数、经性质测试验证的等式推导、原型 mutator，然后以设计文档与经过验证的算法的形式移植。本仓库的产物永不向上游发布——它们是设计载具；上游缺的轮子是 mutator 域的轮子，落地在 mlir-mutator 里。

仓库同时保有一顶下游帽子：**离线分析**（corpus 分诊、report 分析、策略审计），以批处理 CLI 工具的形态存在。

## 设计规则

1. **永不进热循环。** lab 负责设计；mlir-mutator 负责执行；sidecar 事后分析——全部是纯 CLI 工具。
2. **不链接 MLIR。** 文本是唯一契约。需要读 MLIR dialect 的地方，本仓库自带该 dialect 子集的部分解析器。
3. **能由构造合法就由构造，否则靠律。** 类型系统放行的变异即合法；保语义推导必须携带它的方程，且方程必须是可测试的性质——测不了的律不是律。
4. **移植，不复刻。** 原型对齐 MLIR 语义（verifier 规则、`DataFlowSolver` 的 join / 单调 transfer 合同），结论可以机械地翻译成 C++。

## 为什么是 Haskell

C++ 没有 GADT，"由构造合法"无法表达——MLIR verifier 只能事后拒绝。本实验室利用类型化项代数，让生成非法 IR **不可表示**。同一批律验证之后，移植到 C++ 就是普通的守卫逻辑。

## 状态

设计阶段。计划与验收标准见 [`ROADMAP.md`](ROADMAP.md)。
