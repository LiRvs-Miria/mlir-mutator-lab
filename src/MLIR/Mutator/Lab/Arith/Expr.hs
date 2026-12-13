{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | The typed term algebra for the arith subset.
--
-- Design intent (README rule 3, "legal by construction where possible,
-- by law otherwise"):
--
--   * Binary ops are same-width /by construction/: 'mkAddI' is total,
--     there is no way to feed it mismatched operands.
--   * Conversions change width, so they carry a checked invariant:
--     'mkExtSI' requires a strictly wider target, 'mkTruncI' a strictly
--     narrower one — mirroring the arith verifier.
--   * Constants carry a range invariant: the decimal literal must fit
--     the signed range of the width, mirroring @arith.constant@.
module MLIR.Mutator.Lab.Arith.Expr
  ( Expr (..)
  , mkConstI
  , mkAddI
  , mkSubI
  , mkMulI
  , mkExtSI
  , mkTruncI
  , constRange
  , shrinkExpr
  , ArithError (..)
  , renderArithError
  ) where

import MLIR.Mutator.Lab.Arith.Types
import Data.Type.Equality ((:~:) (Refl))
import Data.Text (Text)
import Data.Text qualified as T

-- | A typed arith term; the type index is the result bit-width.
data Expr (w :: Width) where
  ConstI :: SWidth w -> Integer -> Expr w
  AddI :: SWidth w -> Expr w -> Expr w -> Expr w
  SubI :: SWidth w -> Expr w -> Expr w -> Expr w
  MulI :: SWidth w -> Expr w -> Expr w -> Expr w
  -- | Signed extension: source width @w@, result width @w'@.
  ExtSI :: SWidth w -> Expr w -> SWidth w' -> Expr w'
  -- | Truncation: source width @w@, result width @w'@.
  TruncI :: SWidth w -> Expr w -> SWidth w' -> Expr w'

-- | Structural equality; the width witnesses are equated by the type
-- index, so they are not compared here.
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
      showParen (d > 10) (showString "AddI " . showsPrec 11 a . showChar ' ' . showsPrec 11 b)
    SubI _ a b ->
      showParen (d > 10) (showString "SubI " . showsPrec 11 a . showChar ' ' . showsPrec 11 b)
    MulI _ a b ->
      showParen (d > 10) (showString "MulI " . showsPrec 11 a . showChar ' ' . showsPrec 11 b)
    ExtSI _ a _ -> showParen (d > 10) (showString "ExtSI " . showsPrec 11 a)
    TruncI _ a _ -> showParen (d > 10) (showString "TruncI " . showsPrec 11 a)

-- | Signed range of a width, matching MLIR's check on decimal
-- @arith.constant@ literals: [-2^(b-1), 2^b - 1].
constRange :: SWidth w -> (Integer, Integer)
constRange w =
  let b = toInteger (widthBits w)
   in (-(2 ^ (b - 1)), 2 ^ b - 1)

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
    "extsi " <> widthText w <> " to " <> widthText w'
      <> ": target must be strictly wider"
  IllegalTrunc (SomeWidth w) (SomeWidth w') ->
    "trunci " <> widthText w <> " to " <> widthText w'
      <> ": target must be strictly narrower"

-- | @arith.constant@ with the range invariant.
mkConstI :: KnownWidth w => Integer -> Either ArithError (Expr w)
mkConstI v =
  let w = sWidth
      (lo, hi) = constRange w
   in if lo <= v && v <= hi
        then Right (ConstI w v)
        else Left (ConstOutOfRange (SomeWidth w) v)

-- | @arith.addi@ — total: same-width operands are enforced by the type.
mkAddI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkAddI = AddI sWidth

-- | @arith.subi@ — total, same-width by construction.
mkSubI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkSubI = SubI sWidth

-- | @arith.muli@ — total, same-width by construction.
mkMulI :: KnownWidth w => Expr w -> Expr w -> Expr w
mkMulI = MulI sWidth

-- | @arith.extsi@ — target must be strictly wider than the source.
mkExtSI :: KnownWidth w' => Expr w -> Either ArithError (Expr w')
mkExtSI a =
  let w' = sWidth
      w = resultWidth a
   in if widthBits w < widthBits w'
        then Right (ExtSI w a w')
        else Left (IllegalExtend (SomeWidth w) (SomeWidth w'))

-- | @arith.trunci@ — target must be strictly narrower than the source.
mkTruncI :: KnownWidth w' => Expr w -> Either ArithError (Expr w')
mkTruncI a =
  let w' = sWidth
      w = resultWidth a
   in if widthBits w' < widthBits w
        then Right (TruncI w a w')
        else Left (IllegalTrunc (SomeWidth w) (SomeWidth w'))

-- | The width of the value a term evaluates to — its type index.
resultWidth :: Expr w -> SWidth w
resultWidth (ConstI w _) = w
resultWidth (AddI w _ _) = w
resultWidth (SubI w _ _) = w
resultWidth (MulI w _ _) = w
resultWidth (ExtSI _ _ w') = w'
resultWidth (TruncI _ _ w') = w'

-- | Structural shrinking for QuickCheck: shrink toward children and
-- smaller constants. (The Arbitrary instance itself lives in the test
-- suite; this stays framework-free.)
shrinkExpr :: Expr w -> [Expr w]
shrinkExpr (ConstI w v) =
  [ ConstI w v'
  | v' <- [v `div` 2, 0, 1, -1, 42, -42]
  , v' /= v
  , lo <= v' && v' <= hi
  ]
  where
    (lo, hi) = constRange w
shrinkExpr (AddI w a b) =
  [a, b]
    ++ [AddI w a' b | a' <- shrinkExpr a]
    ++ [AddI w a b' | b' <- shrinkExpr b]
shrinkExpr (SubI w a b) =
  [a, b]
    ++ [SubI w a' b | a' <- shrinkExpr a]
    ++ [SubI w a b' | b' <- shrinkExpr b]
shrinkExpr (MulI w a b) =
  [a, b]
    ++ [MulI w a' b | a' <- shrinkExpr a]
    ++ [MulI w a b' | b' <- shrinkExpr b]
shrinkExpr (ExtSI w a w') =
  [ExtSI w a' w' | a' <- shrinkExpr a]
shrinkExpr (TruncI w a w') =
  [TruncI w a' w' | a' <- shrinkExpr a]
