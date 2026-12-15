{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | @arith@ 子集的宽度类型与单例见证。
module MLIR.Mutator.Lab.Arith.Types
  ( Width (..)
  , SWidth (..)
  , KnownWidth (..)
  , withKnownWidth
  , SomeWidth (..)
  , widthBits
  , widthText
  , sameWidth
  , geqWidth
  , parseWidthText
  , allWidths
  ) where

import Data.Text (Text)
import Data.Text qualified as T
import Data.Type.Equality ((:~:) (Refl))

-- | arith 子集支持的整数位宽。
data Width = W8 | W16 | W32 | W64
  deriving (Eq, Ord, Show, Bounded, Enum)

-- | 宽度类型在类型层的单例见证。
data SWidth (w :: Width) where
  SW8 :: SWidth 'W8
  SW16 :: SWidth 'W16
  SW32 :: SWidth 'W32
  SW64 :: SWidth 'W64

deriving instance Eq (SWidth w)

deriving instance Show (SWidth w)

-- | 把类字典从类型级宽度恢复出来。
class KnownWidth (w :: Width) where
  sWidth :: SWidth w

instance KnownWidth 'W8 where sWidth = SW8

instance KnownWidth 'W16 where sWidth = SW16

instance KnownWidth 'W32 where sWidth = SW32

instance KnownWidth 'W64 where sWidth = SW64

-- | 从运行时单例见证恢复 'KnownWidth'。
withKnownWidth :: SWidth w -> (KnownWidth w => a) -> a
withKnownWidth SW8 a = a
withKnownWidth SW16 a = a
withKnownWidth SW32 a = a
withKnownWidth SW64 a = a

-- | 打包单例见证但不携带字典的宽度（存在类型）。
data SomeWidth where
  SomeWidth :: SWidth w -> SomeWidth

deriving instance Show SomeWidth

instance Eq SomeWidth where
  SomeWidth a == SomeWidth b = sameWidth a b

-- | 总位宽。
widthBits :: SWidth w -> Int
widthBits SW8 = 8
widthBits SW16 = 16
widthBits SW32 = 32
widthBits SW64 = 64

-- | 该宽度的 MLIR 类型语法：@i8@、@i16@……
widthText :: SWidth w -> Text
widthText w = T.pack ("i" <> show (widthBits w))

-- | 运行时宽度相等判断。
sameWidth :: SWidth a -> SWidth b -> Bool
sameWidth SW8 SW8 = True
sameWidth SW16 SW16 = True
sameWidth SW32 SW32 = True
sameWidth SW64 SW64 = True
sameWidth _ _ = False

-- | 以类型级等式证明表示的宽度相等。
geqWidth :: SWidth a -> SWidth b -> Maybe (a :~: b)
geqWidth SW8 SW8 = Just Refl
geqWidth SW16 SW16 = Just Refl
geqWidth SW32 SW32 = Just Refl
geqWidth SW64 SW64 = Just Refl
geqWidth _ _ = Nothing

-- | 所有支持的宽度，打包形式。
allWidths :: [SomeWidth]
allWidths =
  [SomeWidth SW8, SomeWidth SW16, SomeWidth SW32, SomeWidth SW64]

-- | 解析 MLIR 整数类型语法 @i8@ / @i16@ / @i32@ / @i64@。
parseWidthText :: Text -> Maybe SomeWidth
parseWidthText t = case T.unpack t of
  "i8" -> Just (SomeWidth SW8)
  "i16" -> Just (SomeWidth SW16)
  "i32" -> Just (SomeWidth SW32)
  "i64" -> Just (SomeWidth SW64)
  _ -> Nothing
