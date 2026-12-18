module Arith.Print
  ( printExpr
  , printSomeExpr
  , printModule
  ) where

import Data.Text (Text)
import Data.Text qualified as T

import Arith.Expr
import Arith.Types

-- | 发射子项：计数器穿线，返回 (新计数器, 已按序的行, 结果 SSA 名)。
-- 第 i 个被发射的子项叫 @%i@（后序）。
emit :: Int -> Expr w -> (Int, [Text], Text)
emit i (ConstI w v) =
  let n = nm i
   in (i + 1, [n <> " = arith.constant " <> T.pack (show v) <> " : " <> widthText w], n)
emit i (AddI w a b) = bin i "arith.addi" (widthText w) a b
emit i (SubI w a b) = bin i "arith.subi" (widthText w) a b
emit i (MulI w a b) = bin i "arith.muli" (widthText w) a b
emit i (ExtSI w a w') = conv i "arith.extsi" (widthText w) a (widthText w')
emit i (TruncI w a w') = conv i "arith.trunci" (widthText w) a (widthText w')

bin :: Int -> Text -> Text -> Expr w -> Expr w -> (Int, [Text], Text)
bin i op ty a b =
  let (i1, la, na) = emit i a
      (i2, lb, nb) = emit i1 b
      n = nm i2
   in (i2 + 1, la ++ lb ++ [n <> " = " <> op <> " " <> na <> ", " <> nb <> " : " <> ty], n)

conv :: Int -> Text -> Text -> Expr w -> Text -> (Int, [Text], Text)
conv i op ty a ty' =
  let (i1, la, na) = emit i a
      n = nm i1
   in (i1 + 1, la ++ [n <> " = " <> op <> " " <> na <> " : " <> ty <> " to " <> ty'], n)

nm :: Int -> Text
nm i = "%" <> T.pack (show i)

-- | 确定性打印：每个子项一行，SSA 名字按后序分配，结果在最后一行。
printExpr :: Expr w -> Text
printExpr e = T.intercalate "\n" ls
  where
    (_, ls, _) = emit 0 e

printSomeExpr :: SomeExpr -> Text
printSomeExpr (SomeExpr _ e) = printExpr e

-- | 打印完整的 module 包装。
printModule :: SomeExpr -> Text
printModule se =
  "module {\n"
    <> T.unlines ["  " <> line | line <- T.lines (printSomeExpr se)]
    <> "}\n"
