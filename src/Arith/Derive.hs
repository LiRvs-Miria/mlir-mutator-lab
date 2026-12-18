{-# LANGUAGE GADTs #-}

module Arith.Derive
  ( Step (..)
  , Derivation (..)
  , lawPositions
  , deriveOnce
  , deriveSome
  , deriveChain
  ) where

import Data.Bits (shiftR, xor)
import Data.Text (Text)
import Data.Word (Word64)

import Arith.Expr
import Arith.Laws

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

-- | 全部 (律, 位置, 重写结果) 候选。
candidates :: Expr w -> [(Law, [Step], Expr w)]
candidates e =
  [ (law, pos, result)
  | law <- minimalLaws
  , (pos, result) <- lawPositions law e
  ]

-- | 按种子从候选中选一个。同 (seed, term) 总产生相同结果。
deriveOnce :: Int -> Expr w -> Maybe (Derivation w)
deriveOnce seed e =
  case candidates e of
    [] -> Nothing
    cs ->
      let (i, _) = nextIndex (length cs) (Gen (fromIntegral seed))
          (law, pos, result) = cs !! i
       in Just (Derivation (lawName law) pos result)

-- | 对存在类型项做单步推导。
deriveSome :: Int -> SomeExpr -> Maybe (Text, [Step], SomeExpr)
deriveSome seed (SomeExpr w e) = do
  Derivation name pos result <- deriveOnce seed e
  pure (name, pos, SomeExpr w result)

-- | 多步推导闭环：最多 steps 步，无可应用律即提前停止；第 i 步用
-- seed+i 作种子。除不缩项的 @add-comm@ 外各律严格缩项、自然终止，
-- 预算保证不缩项律存在时同样终止。每步保持 @Z/2^n@ 求值不变，
-- 故整条链等值。
deriveChain :: Int -> Int -> SomeExpr -> [(Text, [Step], SomeExpr)]
deriveChain seed steps se0 = go 0 steps se0 []
  where
    go _ 0 _ acc = reverse acc
    go i n cur acc =
      case deriveSome (seed + i) cur of
        Nothing -> reverse acc
        Just step@(_, _, next) -> go (i + 1) (n - 1) next (step : acc)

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
