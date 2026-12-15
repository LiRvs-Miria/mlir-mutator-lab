{-# LANGUAGE RankNTypes #-}

module MLIR.Mutator.Lab.Arith.Laws
  ( Law (..)
  , minimalLaws
  , findLaw
  ) where

import Data.Text (Text)

import MLIR.Mutator.Lab.Arith.Expr

-- | 一条等式律：名字、说明、MLIR 出处，以及在项根部尝试应用一次。
data Law = Law
  { lawName :: Text
  , lawDescription :: Text
  , lawSource :: Text
  , lawApply :: forall w. Expr w -> Maybe (Expr w)
  }

-- | L0 的最小律表（恒等/吸收律），保持结果宽度不变。
minimalLaws :: [Law]
minimalLaws =
  [ Law
      { lawName = "add-zero"
      , lawDescription = "addi(x, 0) -> x"
      , lawSource = "MLIR arith::AddIOp::fold (ArithOps.cpp)"
      , lawApply = \e -> case e of
          AddI _ x (ConstI _ 0) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "sub-self"
      , lawDescription = "subi(x, x) -> 0"
      , lawSource = "MLIR arith::SubIOp::fold (ArithOps.cpp)"
      , lawApply = \e -> case e of
          SubI w x y
            | x == y -> Just (ConstI w 0)
          _ -> Nothing
      }
  , Law
      { lawName = "sub-zero"
      , lawDescription = "subi(x, 0) -> x"
      , lawSource = "MLIR arith::SubIOp::fold (ArithOps.cpp)"
      , lawApply = \e -> case e of
          SubI _ x (ConstI _ 0) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "mul-one"
      , lawDescription = "muli(x, 1) -> x"
      , lawSource = "MLIR arith::MulIOp::fold (ArithOps.cpp)"
      , lawApply = \e -> case e of
          MulI _ x (ConstI _ 1) -> Just x
          _ -> Nothing
      }
  , Law
      { lawName = "mul-zero"
      , lawDescription = "muli(x, 0) -> 0"
      , lawSource = "MLIR arith::MulIOp::fold (ArithOps.cpp)"
      , lawApply = \e -> case e of
          MulI _ _ y@(ConstI _ 0) -> Just y
          _ -> Nothing
      }
  ]

-- | 按名字查找律。
findLaw :: Text -> Maybe Law
findLaw name = case [l | l <- minimalLaws, lawName l == name] of
  (l : _) -> Just l
  [] -> Nothing
