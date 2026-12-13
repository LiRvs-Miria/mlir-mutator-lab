# 修订历史

## 0.0.0.0 —— 未发布

- 计划重构：ROADMAP 改为闭环交付（L0 最小可移植闭环 → L1 律表扩展
  → L2 序结构/splice → L3 havoc）；P1–P3 降为能力层库存；00-goals
  §4 记录该定位决策，G1 的验收改指闭环 L0 移植侧。
- 00-goals 新增 §1.1 动机案例：上游 bug #248386（canonicalize 违反
  "非递减"序不变量）作为观察/防御/攻击三面共享的实证样本。
- 项目脚手架：README、ROADMAP、目标与范围契约、CI workflow。
- P1：arith 子集的类型化项代数（GADT）、确定性 SSA 打印/解析、
  三条性质测试（roundtrip、trunci 律、extsi 律）× 1000 随机测试全绿。
- 过程战报：性质测试抓到解析器死值检查错位（B1）；收缩器指数爆炸与
  线性递减陷阱修复（B2）。详见 `docs/dev/p1-implementation-notes.md`。
