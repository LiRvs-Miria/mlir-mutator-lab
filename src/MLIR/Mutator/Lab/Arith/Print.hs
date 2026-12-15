module MLIR.Mutator.Lab.Arith.Print
  ( printExpr
  , printSomeExpr
  , printModule
  ) where

import Control.Monad.Trans.State.Strict (State, get, put, runState)
import Data.Text (Text)
import Data.Text qualified as T

import MLIR.Mutator.Lab.Arith.Expr
import MLIR.Mutator.Lab.Arith.Types
import MLIR.Mutator.Lab.Syntax (Module (..))

-- | 发出一个新的 SSA 名字，并把对应的 op 行追加到行列表。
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

-- | 确定性打印：每个子项一行，SSA 名字按后序分配，结果在最后一行。
printExpr :: KnownWidth w => Expr w -> Text
printExpr e = T.intercalate "\n" ls
  where
    ((_, ls), _) = runState (emit e) 0

printSomeExpr :: SomeExpr -> Text
printSomeExpr (SomeExpr w e) = withKnownWidth w (printExpr e)

-- | 打印完整的 module 包装。
printModule :: Module -> Text
printModule (Module se) =
  "module {\n"
    <> T.unlines ["  " <> line | line <- T.lines (printSomeExpr se)]
    <> "}\n"
