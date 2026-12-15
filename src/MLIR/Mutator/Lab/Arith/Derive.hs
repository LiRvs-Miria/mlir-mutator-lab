{-# LANGUAGE GADTs #-}

module MLIR.Mutator.Lab.Arith.Derive
  ( Step (..)
  , Derivation (..)
  , deriveOnce
  , deriveSome
  , deriveModuleOnce
  ) where

import Data.Bits (shiftR, xor)
import Data.Text (Text)
import Data.Word (Word64)

import MLIR.Mutator.Lab.Arith.Expr
import MLIR.Mutator.Lab.Arith.Laws
import MLIR.Mutator.Lab.Syntax (Module (..))

-- | 从根到被重写子项的位置路径。
data Step = GoLeft | GoRight | GoChild
  deriving (Eq, Show)

-- | 单步推导结果：所用律、应用位置、重写后的项。
data Derivation w = Derivation
  { derivationLaw :: Text
  , derivationPosition :: [Step]
  , derivationResult :: Expr w
  }
  deriving (Eq, Show)

-- | 某条律在项中所有可应用位置，以及重写后的完整项。
lawPositions :: Law -> Expr w -> [([Step], Expr w)]
lawPositions law e =
  rootCandidates ++ childCandidates
  where
    rootCandidates = case lawApply law e of
      Just e' -> [([], e')]
      Nothing -> []

    childCandidates = case e of
      ConstI {} -> []
      AddI w a b -> descend (AddI w) a b
      SubI w a b -> descend (SubI w) a b
      MulI w a b -> descend (MulI w) a b
      ExtSI w a w' ->
        [ (GoChild : p, ExtSI w r w') | (p, r) <- lawPositions law a ]
      TruncI w a w' ->
        [ (GoChild : p, TruncI w r w') | (p, r) <- lawPositions law a ]

    descend op a b =
      [ (GoLeft : p, op r b) | (p, r) <- lawPositions law a ]
        ++ [ (GoRight : p, op a r) | (p, r) <- lawPositions law b ]

-- | 按种子从可应用律中随机选一条，再从其可应用位置中随机选一个。
-- 同 (seed, term) 始终产生相同结果。
deriveOnce :: Int -> Expr w -> Maybe (Derivation w)
deriveOnce seed e =
  case lawCandidates of
    [] -> Nothing
    _ ->
      let (lawIdx, gen1) = nextIndex (length lawCandidates) (Gen (fromIntegral seed))
          (law, positions) = lawCandidates !! lawIdx
          (posIdx, _) = nextIndex (length positions) gen1
          (pos, result) = positions !! posIdx
       in Just (Derivation (lawName law) pos result)
  where
    lawCandidates =
      [ (law, positions)
      | law <- minimalLaws
      , let positions = lawPositions law e
      , not (null positions)
      ]

-- | 对存在类型项做单步推导。
deriveSome :: Int -> SomeExpr -> Maybe (Text, [Step], SomeExpr)
deriveSome seed (SomeExpr w e) = do
  Derivation name pos result <- deriveOnce seed e
  pure (name, pos, SomeExpr w result)

-- | 对模块结果做单步推导。
deriveModuleOnce :: Int -> Module -> Maybe (Text, [Step], Module)
deriveModuleOnce seed (Module se) = do
  (name, pos, result) <- deriveSome seed se
  pure (name, pos, Module result)

-- 确定性伪随机数（SplitMix64）。
newtype Gen = Gen Word64

nextIndex :: Int -> Gen -> (Int, Gen)
nextIndex n (Gen s) =
  let s' = s + 0x9e3779b97f4a7c15
      z = mix64 s'
   in (fromIntegral (z `mod` fromIntegral n), Gen s')

mix64 :: Word64 -> Word64
mix64 z0 =
  let z1 = (z0 `xor` (z0 `shiftR` 30)) * 0xbf58476d1ce4e5b9
      z2 = (z1 `xor` (z1 `shiftR` 27)) * 0x94d049bb133111eb
   in z2 `xor` (z2 `shiftR` 31)
