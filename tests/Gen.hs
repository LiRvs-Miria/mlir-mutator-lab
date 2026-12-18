{-# LANGUAGE GADTs #-}

-- | QuickCheck 生成器与收缩器：宽度多态的类型化 arith 项。
--
-- 生成器只产合法项，不变量在构造点直接保证：
--
--   * 常量落在声明宽度的有符号范围内；
--   * 二元 op 同宽由类型保证，直接用 GADT 构造器；
--   * extsi\/trunci 按源\/目标位宽比较分流，同宽（非法）退回二元 op。
--
-- 内部函数显式穿 'SWidth' 参数而不走 'KnownWidth' 约束，避免字典
-- 歧义；字典只在最外层打包 'SomeExpr' 时恢复一次。
module Gen
  ( genSomeExpr
  , shrinkSomeExpr
  , genSomeWidth
  , genSomeWidthPair
  ) where

import Test.QuickCheck

import MLIR.Mutator.Lab.Arith.Expr
import MLIR.Mutator.Lab.Arith.Types

-- | 随机选一个支持的位宽。
genSomeWidth :: Gen SomeWidth
genSomeWidth = elements allWidths

-- | 随机选一对位宽（用于 extsi \/ trunci 方向性质）。
genSomeWidthPair :: Gen (SomeWidth, SomeWidth)
genSomeWidthPair = (,) <$> genSomeWidth <*> genSomeWidth

-- | 生成任意类型化项；规模由 QuickCheck 的 size 控制，封顶防止爆炸。
genSomeExpr :: Gen SomeExpr
genSomeExpr = sized $ \n -> do
  SomeWidth w <- genSomeWidth
  withKnownWidth w (SomeExpr w <$> genExprAt w (min n 4))

-- | 以给定目标宽度自顶向下生成：常量与二元 op 同宽，宽度转换先随机
-- 选一个严格不同宽的源宽度，向其生成子项再转换。
genExprAt :: SWidth w -> Int -> Gen (Expr w)
genExprAt w n
  | n <= 0 = genConst w
  | otherwise =
      frequency
        [ (2, genConst w)
        , (6, genBin w n)
        , (2, genConv w n)
        ]

genConst :: SWidth w -> Gen (Expr w)
genConst w = do
  let (lo, hi) = constRange w
  ConstI w <$> choose (lo, hi)

genBin :: SWidth w -> Int -> Gen (Expr w)
genBin w n = do
  a <- genExprAt w (n `div` 2)
  b <- genExprAt w (n `div` 2)
  op <- elements [AddI w, SubI w, MulI w]
  pure (op a b)

genConv :: SWidth w -> Int -> Gen (Expr w)
genConv w n = do
  sw <- genSomeWidth
  case sw of
    SomeWidth x
      | widthBits x == widthBits w -> genBin w n
      | widthBits x < widthBits w -> do
          a <- genExprAt x (n - 1)
          pure (ExtSI x a w)
      | otherwise -> do
          a <- genExprAt x (n - 1)
          pure (TruncI x a w)

-- | 结构化收缩：常量向 0 收缩（QuickCheck 的 shrink 保持 |v| 不增，
-- 缩后仍在声明范围内）；子项递归收缩；二元 op 可收缩为任一操作数。
-- 收缩只重排\/缩小子项，不改变节点类型，因此宽度始终保持。
shrinkSomeExpr :: SomeExpr -> [SomeExpr]
shrinkSomeExpr (SomeExpr w e) = withKnownWidth w [SomeExpr w e' | e' <- shrinkExpr e]

shrinkExpr :: Expr w -> [Expr w]
shrinkExpr e = case e of
  ConstI w v -> [ConstI w v' | v' <- shrink v]
  AddI w a b -> shrBin (AddI w) a b
  SubI w a b -> shrBin (SubI w) a b
  MulI w a b -> shrBin (MulI w) a b
  ExtSI w a w' -> [ExtSI w a' w' | a' <- shrinkExpr a]
  TruncI w a w' -> [TruncI w a' w' | a' <- shrinkExpr a]

shrBin :: (Expr w -> Expr w -> Expr w) -> Expr w -> Expr w -> [Expr w]
shrBin op a b =
  [op a' b | a' <- shrinkExpr a]
    ++ [op a b' | b' <- shrinkExpr b]
    ++ [a, b]
