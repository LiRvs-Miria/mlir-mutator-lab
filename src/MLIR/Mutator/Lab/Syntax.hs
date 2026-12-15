module MLIR.Mutator.Lab.Syntax
  ( Module (..)
  ) where

import MLIR.Mutator.Lab.Arith.Expr (SomeExpr)

-- | 最小 MLIR 模块：SSA 名字在解析时消解，只保留最终的类型化项。
newtype Module = Module
  { moduleResult :: SomeExpr
  }
  deriving (Eq, Show)
