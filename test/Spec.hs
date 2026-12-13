{-# OPTIONS_GHC -Wno-orphans #-}
-- | P1 acceptance properties (ROADMAP, lab lane P1):
--
--   * roundtrip: parse . print is byte-stable
--   * width laws: conversions accept exactly the width moves the
--     arith verifier accepts
module Main (main) where

import Data.Either (isRight)
import Data.Text qualified as T
import Test.QuickCheck

import MLIR.Mutator.Lab

-- ---------------------------------------------------------------------------
-- Generation

instance Arbitrary SomeExpr where
  arbitrary = sized genSomeExpr
  shrink (SomeExpr w e) = withKnownWidth w (map (SomeExpr w) (shrinkExpr e))

genSomeExpr :: Int -> Gen SomeExpr
genSomeExpr n = do
  SomeWidth w <- genSWidth
  withKnownWidth w (SomeExpr w <$> genExpr n w)

genSWidth :: Gen SomeWidth
genSWidth = elements allWidths

-- | Zero constant at exactly the given width (the witness pins the
-- type that @mkConstI@ alone cannot infer).
zeroAt :: KnownWidth w => SWidth w -> Either ArithError (Expr w)
zeroAt _ = mkConstI 0

genExpr :: KnownWidth w => Int -> SWidth w -> Gen (Expr w)
genExpr n w
  | n <= 1 = leafGen
  | otherwise = frequency [(2, leafGen), (6, binGen)]
  where
    leafGen = ConstI w <$> chooseInteger (constRange w)
    binGen = do
      op <- elements [mkAddI, mkSubI, mkMulI]
      a <- genOperand (n `div` 2) w
      b <- genOperand (n `div` 2) w
      pure (op a b)

-- | An operand of width @w@: either a direct subterm, or a legal
-- conversion from a different source width — conversion ops thus
-- appear at realistic operand positions, and the whole term stays at
-- the target width.
genOperand :: KnownWidth w => Int -> SWidth w -> Gen (Expr w)
genOperand n w
  | n <= 1 = leafGen
  | null srcs = leafGen
  | otherwise = frequency [(3, leafGen), (2, convGen)]
  where
    leafGen = ConstI w <$> chooseInteger (constRange w)
    srcs =
      [ sw
      | sw@(SomeWidth w0) <- allWidths
      , let (b0, b1) = (widthBits w0, widthBits w)
      , b0 < b1 || b0 > b1
      ]
    convGen = do
      SomeWidth w0 <- elements srcs
      withKnownWidth w0 $ do
        inner <- genExpr (n `div` 2) w0
        pure $ case if widthBits w0 < widthBits w then mkExtSI inner else mkTruncI inner of
          Right e -> e
          -- unreachable: sources are legal by construction
          Left _ -> ConstI w 0

-- ---------------------------------------------------------------------------
-- P1 properties

-- | parse . print is byte-stable, and the parse succeeds: the printer
-- only emits terms inside the legality gate.
prop_roundtrip :: SomeExpr -> Property
prop_roundtrip se =
  let s = printSomeExpr se
   in case parseExprStream s of
        Right se' ->
          counterexample
            (T.unpack ("--- printed:\n" <> s <> "\n--- parsed back:\n" <> printSomeExpr se'))
            (printSomeExpr se' === s)
        Left err -> counterexample (show err) False

allPairs :: [(SomeWidth, SomeWidth)]
allPairs = [(sw, sw') | sw <- allWidths, sw' <- allWidths]

bitsOf :: SomeWidth -> Int
bitsOf (SomeWidth w) = widthBits w

-- | Conversion application on a fixed zero term, on existential widths.
-- Returns the converted term so the target width stays pinned.
attemptConv :: SomeWidth -> SomeWidth -> Bool -> Either ArithError SomeExpr
attemptConv (SomeWidth ws) (SomeWidth wd) up =
  withKnownWidth ws $ case zeroAt ws of
    Left err -> Left err
    Right e ->
      withKnownWidth wd $ case up of
        True -> SomeExpr wd <$> mkExtSI e
        False -> SomeExpr wd <$> mkTruncI e

-- | trunci accepts exactly the strictly-narrower moves; the rejection
-- is precisely IllegalTrunc.
prop_truncWidthLaw :: Property
prop_truncWidthLaw = forAll (elements allPairs) $ \(sw, sw') ->
  let expected = bitsOf sw' < bitsOf sw
      res = attemptConv sw sw' False
      got = isRight res
      errOk = case res of
        Left e -> e == IllegalTrunc sw sw'
        Right _ -> True
   in (got === expected) .&&. errOk

-- | extsi accepts exactly the strictly-wider moves.
prop_extWidthLaw :: Property
prop_extWidthLaw = forAll (elements allPairs) $ \(sw, sw') ->
  let expected = bitsOf sw' > bitsOf sw
      res = attemptConv sw sw' True
      got = isRight res
      errOk = case res of
        Left e -> e == IllegalExtend sw sw'
        Right _ -> True
   in (got === expected) .&&. errOk

main :: IO ()
main = do
  let big = stdArgs { maxSuccess = 1000 }
  quickCheckWith big prop_roundtrip
  quickCheckWith big prop_truncWidthLaw
  quickCheckWith big prop_extWidthLaw
