{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Widths and singletons for the @arith@ subset.
--
-- P1 scope: scalars of width 8/16/32/64. @index@ and floats come later,
-- when a strategy needs them.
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

-- | Supported integer bit-widths of the arith subset.
data Width = W8 | W16 | W32 | W64
  deriving (Eq, Ord, Show, Bounded, Enum)

-- | Singleton witness for a width at the type level.
data SWidth (w :: Width) where
  SW8 :: SWidth 'W8
  SW16 :: SWidth 'W16
  SW32 :: SWidth 'W32
  SW64 :: SWidth 'W64

deriving instance Eq (SWidth w)

deriving instance Show (SWidth w)

-- | Bring the class dictionary back from an erased singleton.
class KnownWidth (w :: Width) where
  sWidth :: SWidth w

instance KnownWidth 'W8 where sWidth = SW8

instance KnownWidth 'W16 where sWidth = SW16

instance KnownWidth 'W32 where sWidth = SW32

instance KnownWidth 'W64 where sWidth = SW64

-- | Recover 'KnownWidth' from an existentially packed width.
withKnownWidth :: SWidth w -> (KnownWidth w => a) -> a
withKnownWidth SW8 a = a
withKnownWidth SW16 a = a
withKnownWidth SW32 a = a
withKnownWidth SW64 a = a

-- | Width with its singleton packed in, no dictionary — recover the
-- 'KnownWidth' dictionary anywhere via 'withKnownWidth'.
data SomeWidth = forall w. SomeWidth (SWidth w)

deriving instance Show SomeWidth

instance Eq SomeWidth where
  SomeWidth a == SomeWidth b = sameWidth a b

-- | Total bit width.
widthBits :: SWidth w -> Int
widthBits SW8 = 8
widthBits SW16 = 16
widthBits SW32 = 32
widthBits SW64 = 64

-- | The MLIR type syntax for this width: @i8@, @i32@, ...
widthText :: SWidth w -> Text
widthText w = T.pack ("i" <> show (widthBits w))

-- | Width equality across existentials.
sameWidth :: SWidth a -> SWidth b -> Bool
sameWidth SW8 SW8 = True
sameWidth SW16 SW16 = True
sameWidth SW32 SW32 = True
sameWidth SW64 SW64 = True
sameWidth _ _ = False

-- | Width equality as a type-level proof, for recovering typed terms
-- from existentially packed ones.
geqWidth :: SWidth a -> SWidth b -> Maybe (a :~: b)
geqWidth SW8 SW8 = Just Refl
geqWidth SW16 SW16 = Just Refl
geqWidth SW32 SW32 = Just Refl
geqWidth SW64 SW64 = Just Refl
geqWidth _ _ = Nothing

-- | Every width, packed.
allWidths :: [SomeWidth]
allWidths =
  [SomeWidth SW8, SomeWidth SW16, SomeWidth SW32, SomeWidth SW64]

-- | Parse MLIR type syntax @i8@ \/ @i16@ \/ @i32@ \/ @i64@.
parseWidthText :: Text -> Maybe SomeWidth
parseWidthText t = case T.unpack t of
  "i8" -> Just (SomeWidth SW8)
  "i16" -> Just (SomeWidth SW16)
  "i32" -> Just (SomeWidth SW32)
  "i64" -> Just (SomeWidth SW64)
  _ -> Nothing
