{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | arith 子集的类型化项代数。
module MLIR.Mutator.Lab.Arith.Expr
  ( Expr (..)
  , SomeExpr (..)
  , mkConstI
  , mkAddI
  , mkSubI
  , mkMulI
  , mkExtSI
  , mkTruncI
  , resultWidth
  , constRange
  , ArithError (..)
  , renderArithError
  ) where

import Data.Text (Text)
import Data.Text qualified as T
import Data.Type.Equality ((:~:) (Refl))

import MLIR.Mutator.Lab.Arith.Types

-- | 类型化的 arith 项；类型下标是结果位宽。
data Expr (w :: Width) where
  ConstI :: SWidth w -> Integer -> Expr w
  AddI :: SWidth w -> Expr w -> Expr w -> Expr w
  SubI :: SWidth w -> Expr w -> Expr w -> Expr w
  MulI :: SWidth w -> Expr w -> Expr w -> Expr w
  -- | 有符号扩展：源宽度 @w@，结果宽度 @w'@。
  ExtSI :: SWidth w -> Expr w -> SWidth w' -> Expr w'
  -- | 截断：源宽度 @w@，结果宽度 @w'@。
  TruncI :: SWidth w -> Expr w -> SWidth w' -> Expr w'

-- | 结构相等；转换的源宽度通过 'geqWidth' 比较。
instance Eq (Expr w) where
  ConstI _ a == ConstI _ b = a == b
  AddI _ a1 b1 == AddI _ a2 b2 = a1 == a2 && b1 == b2
  SubI _ a1 b1 == SubI _ a2 b2 = a1 == a2 && b1 == b2
  MulI _ a1 b1 == MulI _ a2 b2 = a1 == a2 && b1 == b2
  ExtSI wA a _ == ExtSI wA' a' _ =
    case geqWidth wA wA' of
      Just Refl -> a == a'
      Nothing -> False
  TruncI wA a _ == TruncI wA' a' _ =
    case geqWidth wA wA' of
      Just Refl -> a == a'
      Nothing -> False
  _ == _ = False

instance Show (Expr w) where
  showsPrec d e = case e of
    ConstI _ v -> showParen (d > 10) (showString "ConstI " . showsPrec 11 v)
    AddI _ a b ->
      showParen
        (d > 10)
        ( showString "AddI "
            . showsPrec 11 a
            . showChar ' '
            . showsPrec 11 b
        )
    SubI _ a b ->
      showParen
        (d > 10)
        ( showString "SubI "
            . showsPrec 11 a
            . showChar ' '
            . showsPrec 11 b
        )
    MulI _ a b ->
      showParen
        (d > 10)
        ( showString "MulI "
            . showsPrec 11 a
            . showChar ' '
            . showsPrec 11 b
        )
    ExtSI _ a _ -> showParen (d > 10) (showString "ExtSI " . showsPrec 11 a)
    TruncI _ a _ -> showParen (d > 10) (showString "TruncI " . showsPrec 11 a)

-- | 宽度的有符号范围，对齐 MLIR 对十进制常量的检查：
-- [-2^(b-1), 2^b - 1]。
constRange :: SWidth w -> (Integer, Integer)
constRange w =
  let b = toInteger (widthBits w)
   in (-(2 ^ (b - 1)), 2 ^ b - 1)

-- | smart constructor 返回的合法性错误。
data ArithError
  = ConstOutOfRange SomeWidth Integer
  | IllegalExtend SomeWidth SomeWidth
  | IllegalTrunc SomeWidth SomeWidth

deriving instance Eq ArithError

deriving instance Show ArithError

renderArithError :: ArithError -> Text
renderArithError e = case e of
  ConstOutOfRange (SomeWidth w) v ->
    T.pack (show v) <> " does not fit " <> widthText w
  IllegalExtend (SomeWidth w) (SomeWidth w') ->
    "extsi "
      <> widthText w
      <> " to "
      <> widthText w'
      <> ": target must be strictly wider"
  IllegalTrunc (SomeWidth w) (SomeWidth w') ->
    "trunci "
      <> widthText w
      <> " to "
      <> widthText w'
      <> ": target must be strictly narrower"

-- | 带符号范围不变量的 @arith.constant@。
mkConstI :: KnownWidth w => Integer -> Either ArithError (Expr w)
mkConstI v =
  let w = sWidth
      (lo, hi) = constRange w
   in if lo <= v && v <= hi
        then Right (ConstI w v)
        else Left (ConstOutOfRange (SomeWidth w) v)

-- | @arith.addi@ —— 全函数：同宽操作数由类型保证。
mkAddI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkAddI = AddI sWidth

-- | @arith.subi@ —— 全函数，同宽由构造保证。
mkSubI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkSubI = SubI sWidth

-- | @arith.muli@ —— 全函数，同宽由构造保证。
mkMulI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkMulI = MulI sWidth

-- | @arith.extsi@ —— 目标宽度必须严格宽于源宽度。
mkExtSI :: KnownWidth w' => Expr w -> Either ArithError (Expr w')
mkExtSI a =
  let w' = sWidth
      w = resultWidth a
   in if widthBits w < widthBits w'
        then Right (ExtSI w a w')
        else Left (IllegalExtend (SomeWidth w) (SomeWidth w'))

-- | @arith.trunci@ —— 目标宽度必须严格窄于源宽度。
mkTruncI :: KnownWidth w' => Expr w -> Either ArithError (Expr w')
mkTruncI a =
  let w' = sWidth
      w = resultWidth a
   in if widthBits w' < widthBits w
        then Right (TruncI w a w')
        else Left (IllegalTrunc (SomeWidth w) (SomeWidth w'))

-- | 宽度被隐藏的类型化项（存在类型）。
data SomeExpr where
  SomeExpr :: KnownWidth w => SWidth w -> Expr w -> SomeExpr

deriving instance Show SomeExpr

instance Eq SomeExpr where
  SomeExpr wa a == SomeExpr wb b =
    case geqWidth wa wb of
      Just Refl -> a == b
      Nothing -> False

-- | 项求值结果的宽度 —— 即它的类型下标。
resultWidth :: Expr w -> SWidth w
resultWidth (ConstI w _) = w
resultWidth (AddI w _ _) = w
resultWidth (SubI w _ _) = w
resultWidth (MulI w _ _) = w
resultWidth (ExtSI _ _ w') = w'
resultWidth (TruncI _ _ w') = w'
