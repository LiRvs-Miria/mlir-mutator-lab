module MLIR.Mutator.Lab.Syntax
  ( Module (..)
  , Op (..)
  , MlirType (..)
  , showType
  ) where

import Data.Text (Text)
import Data.Text qualified as T

-- | A minimal MLIR module holding a sequence of operations.
newtype Module = Module
  { moduleOps :: [Op]
  }
  deriving (Eq, Show)

-- | Operations supported by the minimal parser.
data Op
  = ConstOp
      { opResult :: Text
      , opValue :: Integer
      , opType :: MlirType
      }
  deriving (Eq, Show)

-- | Integer scalar types of the form @i8@, @i32@, etc.
newtype MlirType = IntType
  { typeBits :: Int
  }
  deriving (Eq, Show)

showType :: MlirType -> Text
showType (IntType bits) = "i" <> T.pack (show bits)
