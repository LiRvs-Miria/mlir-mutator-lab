{-# LANGUAGE GADTs #-}
{-# LANGUAGE RankNTypes #-}

module Arith.Laws
  ( Law (..)
  , minimalLaws
  , findLaw
  ) where

import Data.Text (Text)
import Data.Type.Equality ((:~:) (Refl))

import Arith.Expr
import Arith.Types

-- | 一条等式律：名字 + 在项根部尝试应用一次；结果宽度与输入相同。
data Law = Law
  { lawName :: Text
  , lawApply :: forall w. Expr w -> Maybe (Expr w)
  }

-- | L0 的最小律表（恒等/吸收律）。
minimalLaws :: [Law]
minimalLaws =
  [ Law
      { lawName = "add-zero"
      -- addi(x, 0) -> x；出处 MLIR arith::AddIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          AddI _ x (ConstI _ 0) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "sub-self"
      -- subi(x, x) -> 0；出处 MLIR arith::SubIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          SubI w x y
            | x == y -> Just (ConstI w 0)
          _ -> Nothing
      }
  , Law
      { lawName = "sub-zero"
      -- subi(x, 0) -> x；出处 MLIR arith::SubIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          SubI _ x (ConstI _ 0) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "mul-one"
      -- muli(x, 1) -> x；出处 MLIR arith::MulIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          MulI _ x (ConstI _ 1) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "mul-zero"
      -- muli(x, 0) -> 0；出处 MLIR arith::MulIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          MulI _ _ y@(ConstI _ 0) -> Just y
          _ -> Nothing
      }
  , Law
      { lawName = "add-comm"
      -- addi(a, b) -> addi(b, a)；不缩项（打破合流，步数预算承重）。
      -- 出处 MLIR arith::AddIOp 带 Commutative trait (ArithOps.td)
      , lawApply = \e -> case e of
          AddI w a b -> Just (AddI w b a)
          _ -> Nothing
      }
  , Law
      { lawName = "add-sub-cancel-l"
      -- addi(subi(a, b), b) -> a；出处 MLIR arith::AddIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          AddI _ (SubI _ a b) b' | b == b' -> Just a
          _ -> Nothing
      }
  , Law
      { lawName = "add-sub-cancel-r"
      -- addi(b, subi(a, b)) -> a；出处 MLIR arith::AddIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          AddI _ b' (SubI _ a b) | b == b' -> Just a
          _ -> Nothing
      }
  , Law
      { lawName = "sub-add-cancel-l"
      -- subi(addi(a, b), b) -> a；出处 MLIR arith::SubIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          SubI _ (AddI _ a b) b' | b == b' -> Just a
          _ -> Nothing
      }
  , Law
      { lawName = "sub-add-cancel-r"
      -- subi(addi(a, b), a) -> b；出处 MLIR arith::SubIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          SubI _ (AddI _ a b) a' | a == a' -> Just b
          _ -> Nothing
      }
  , Law
      { lawName = "sub-sub-cancel"
      -- subi(a, subi(a, b)) -> b；出处 MLIR arith::SubIOp::fold (ArithOps.cpp)
      , lawApply = \e -> case e of
          SubI _ a (SubI _ a' b) | a == a' -> Just b
          _ -> Nothing
      }
  , Law
      { lawName = "add-mul-neg-r"
      -- addi(x, muli(-1, y)) -> subi(x, y)；出处 MLIR AddIMulNegativeOneRHS
      -- canonicalization pattern (ArithOps.cpp)
      , lawApply = \e -> case e of
          AddI w x (MulI _ (ConstI _ (-1)) y) -> Just (SubI w x y)
          _ -> Nothing
      }
  , Law
      { lawName = "add-mul-neg-l"
      -- addi(muli(-1, y), x) -> subi(x, y)；出处 MLIR AddIMulNegativeOneLHS
      , lawApply = \e -> case e of
          AddI w (MulI _ (ConstI _ (-1)) y) x -> Just (SubI w x y)
          _ -> Nothing
      }
  , Law
      { lawName = "mul-const-merge"
      -- muli(muli(x, c1), c2) -> muli(x, c1*c2 mod 2^n)；常数回绕进声明
      -- 宽度的有符号范围。出处 MLIR MulIMulIConstant canonicalization
      , lawApply = \e -> case e of
          MulI w (MulI _ x (ConstI _ c1)) (ConstI _ c2) ->
            Just (mulConstMerge x w c1 c2)
          _ -> Nothing
      }
  , Law
      { lawName = "mul-comm"
      -- muli(a, b) -> muli(b, a)；不缩项。出处 MLIR arith::MulIOp
      -- Commutative trait (ArithOps.td)
      , lawApply = \e -> case e of
          MulI w a b -> Just (MulI w b a)
          _ -> Nothing
      }
  , Law
      { lawName = "trunc-trunc"
      -- trunci(trunci(x)) -> trunci(x)；纯代数（连续截断取最窄）
      , lawApply = \e -> case e of
          TruncI _ (TruncI _ x _) w3 -> Just (TruncI (resultWidth x) x w3)
          _ -> Nothing
      }
  , Law
      { lawName = "ext-ext"
      -- extsi(extsi(x)) -> extsi(x)；纯代数（连续符号扩展取最宽）
      , lawApply = \e -> case e of
          ExtSI _ (ExtSI _ x _) w2 -> Just (ExtSI (resultWidth x) x w2)
          _ -> Nothing
      }
  , Law
      { lawName = "trunc-of-ext"
      -- trunci(extsi(x)) -> trunci(x)（目标位宽 ≤ 源位宽；位宽相等时
      -- 退化为恒等）；纯代数
      , lawApply = \e -> case e of
          TruncI _ (ExtSI wsrc x _) w3 -> truncOfExt x wsrc w3
          _ -> Nothing
      }
  ]

-- | 常数乘积回绕进 n 位宽的有符号范围。
mulConstMerge :: Expr w -> SWidth w -> Integer -> Integer -> Expr w
mulConstMerge x w c1 c2 =
  let n = toInteger (widthBits w)
      v = (c1 * c2) `mod` 2 ^ n
      half = 2 ^ (n - 1)
      sv = if v >= half then v - 2 ^ n else v
   in MulI w x (ConstI w sv)

-- | trunci(extsi(x)) 的塌缩：目标 ≤ 源时低位不变故值不变；位宽相等时
-- 退化为恒等返回 @x@ 本身。
truncOfExt :: Expr wsrc -> SWidth wsrc -> SWidth w3 -> Maybe (Expr w3)
truncOfExt x wsrc w3
  | widthBits w3 <= widthBits wsrc =
      case geqWidth w3 wsrc of
        Just Refl -> Just x
        Nothing -> Just (TruncI wsrc x w3)
  | otherwise = Nothing

-- | 按名字查找律。
findLaw :: Text -> Maybe Law
findLaw name = case [l | l <- minimalLaws, lawName l == name] of
  (l : _) -> Just l
  [] -> Nothing
