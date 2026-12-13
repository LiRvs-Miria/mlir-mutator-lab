-- | Deterministic SSA linearization: a typed term tree prints as an
-- op stream where every subterm becomes one op line, names are
-- assigned in post-order (@%0@, @%1@, ...), and the last line's result
-- is the value of the whole term.
--
-- The printer never emits sharing: the op stream is always a tree in
-- SSA clothing, which is what makes parse . print byte-stable.
module MLIR.Mutator.Lab.Arith.Print
  ( printExpr
  , printSomeExpr
  ) where

import Control.Monad.Trans.State.Strict (State, get, put, runState)
import Data.Text (Text)
import Data.Text qualified as T

import MLIR.Mutator.Lab.Arith.Expr (Expr (..))
import MLIR.Mutator.Lab.Arith.Parse (SomeExpr (..))
import MLIR.Mutator.Lab.Arith.Types

-- | Emit one fresh SSA name and prepend its op line to the
-- accumulated (reversed) stream.
fresh :: (Text -> (Text, [Text])) -> State Int (Text, [Text])
fresh k = do
  i <- get
  put (i + 1)
  let n = "%" <> T.pack (show i)
      (line, earlier) = k n
  pure (n, earlier ++ [line])

emit :: Expr w -> State Int (Text, [Text])
emit (ConstI w v) =
  fresh $ \n ->
    (n <> " = arith.constant " <> T.pack (show v) <> " : " <> widthText w, [])
emit (AddI w a b) = emitBin "arith.addi" w a b
emit (SubI w a b) = emitBin "arith.subi" w a b
emit (MulI w a b) = emitBin "arith.muli" w a b
emit (ExtSI w a w') = emitConv "arith.extsi" w a w'
emit (TruncI w a w') = emitConv "arith.trunci" w a w'

emitBin :: Text -> SWidth w -> Expr w -> Expr w -> State Int (Text, [Text])
emitBin op w a b = do
  (na, la) <- emit a
  (nb, lb) <- emit b
  fresh $ \n ->
    ( n <> " = " <> op <> " " <> na <> ", " <> nb <> " : " <> widthText w
    , la ++ lb
    )

emitConv :: Text -> SWidth w -> Expr w -> SWidth w' -> State Int (Text, [Text])
emitConv op w a w' = do
  (na, la) <- emit a
  fresh $ \n ->
    ( n <> " = " <> op <> " " <> na <> " : " <> widthText w
        <> " to "
        <> widthText w'
    , la
    )

-- | Multi-line op stream; the result value is the last line's name.
printExpr :: KnownWidth w => Expr w -> Text
printExpr e = T.intercalate "\n" ls
  where
    ((_, ls), _) = runState (emit e) 0

printSomeExpr :: SomeExpr -> Text
printSomeExpr (SomeExpr w e) = withKnownWidth w (printExpr e)
