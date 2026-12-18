module Main (main) where

import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Lab
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  path <- case args of
    [p] -> pure p
    _ -> die "usage: mlir-mutator-lab <file.mlir>"
  result <- parseModuleFile path
  case result of
    Left err -> die (T.unpack err)
    Right se -> TIO.putStrLn (printModule se)
