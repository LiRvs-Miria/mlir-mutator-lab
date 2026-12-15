module Main (main) where

import MLIR.Mutator.Lab
import System.Exit (exitFailure)

expected :: Module
expected = Module [ConstOp "%0" 7 (IntType 8)]

main :: IO ()
main = do
  result <- parseModuleFile "basic.mlir"
  case result of
    Left err -> do
      putStrLn ("FAIL: parse error: " ++ show err)
      exitFailure
    Right actual
      | actual == expected ->
          putStrLn "PASS: basic.mlir parsed to expected module"
      | otherwise -> do
          putStrLn ("FAIL: expected " ++ show expected ++ ", got " ++ show actual)
          exitFailure
