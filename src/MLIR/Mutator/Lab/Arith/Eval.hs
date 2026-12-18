{-# LANGUAGE GADTs #-}

-- | @Z/2^n@ 迷你求值器：把类型化项解释为对应位宽的模 @2^n@ 环元素。
--
-- 元素用 'Integer' 的规范代表元表示：@[0, 2^n)@。语义对齐 MLIR arith
-- 的二进制补码包装算术：
--
--   * 'ConstI' 按声明宽度取模（常量字面量本身已带符号范围检查）；
--   * @addi@ \/ @subi@ \/ @muli@ 是 @Z/2^n@ 上的环运算；
--   * @extsi@ 先按源宽度读成有符号数，再取目标宽度的规范代表元；
--   * @trunci@ 直接对目标宽度取模。
module MLIR.Mutator.Lab.Arith.Eval
  ( evalExpr
  , evalSomeExpr
  , evalModule
  ) where

import MLIR.Mutator.Lab.Arith.Expr
import MLIR.Mutator.Lab.Arith.Types
import MLIR.Mutator.Lab.Syntax (Module (..))

-- | 宽度 @n@ 对应的模数 @2^n@。
modulus :: SWidth w -> Integer
modulus w = 2 ^ toInteger (widthBits w)

-- | 把任意整数折进 @[0, 2^n)@。
wrap :: SWidth w -> Integer -> Integer
wrap w v = v `mod` modulus w

-- | 规范代表元 @[0, 2^n)@ 的补码有符号解释。
toSigned :: Int -> Integer -> Integer
toSigned bits u
  | u >= 2 ^ (bits - 1) = u - 2 ^ bits
  | otherwise = u

-- | 有符号值在该宽度下的规范代表元。
toUnsigned :: Int -> Integer -> Integer
toUnsigned bits v
  | v < 0 = v + 2 ^ bits
  | otherwise = v

-- | 在 @Z/2^n@ 中求值，@n@ 是项的结果位宽。
evalExpr :: Expr w -> Integer
evalExpr e = case e of
  ConstI w v -> wrap w v
  AddI w a b -> wrap w (evalExpr a + evalExpr b)
  SubI w a b -> wrap w (evalExpr a - evalExpr b)
  MulI w a b -> wrap w (evalExpr a * evalExpr b)
  ExtSI _ a w' ->
    let srcBits = widthBits (resultWidth a)
        dstBits = widthBits w'
     in toUnsigned dstBits (toSigned srcBits (evalExpr a))
  TruncI _ a w' -> evalExpr a `mod` modulus w'

-- | 在 @Z/2^n@ 中求值存在类型项。
evalSomeExpr :: SomeExpr -> Integer
evalSomeExpr (SomeExpr _ e) = evalExpr e

-- | 在 @Z/2^n@ 中求值模块结果。
evalModule :: Module -> Integer
evalModule (Module se) = evalSomeExpr se
