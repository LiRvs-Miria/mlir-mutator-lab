{-# LANGUAGE RankNTypes #-}

module Arith.Laws
  ( Law (..)
  , minimalLaws
  , findLaw
  ) where

import Data.Text (Text)

import Arith.Expr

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
  ]

-- | 按名字查找律。
findLaw :: Text -> Maybe Law
findLaw name = case [l | l <- minimalLaws, lawName l == name] of
  (l : _) -> Just l
  [] -> Nothing
