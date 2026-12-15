module Main (main) where

import MLIR.Mutator.Lab
import System.Exit (exitFailure)

expectRight :: (Show a, Eq a) => String -> Either String a -> a -> IO ()
expectRight name result expected =
  case result of
    Left err -> do
      putStrLn ("FAIL: " ++ name ++ ": " ++ err)
      exitFailure
    Right actual
      | actual == expected -> putStrLn ("PASS: " ++ name)
      | otherwise -> do
          putStrLn
            ( "FAIL: "
                ++ name
                ++ ": expected "
                ++ show expected
                ++ ", got "
                ++ show actual
            )
          exitFailure

expectLeft :: Show a => String -> Either String a -> IO ()
expectLeft name result =
  case result of
    Left _ -> putStrLn ("PASS: " ++ name)
    Right actual -> do
      putStrLn ("FAIL: " ++ name ++ ": expected failure, got " ++ show actual)
      exitFailure

main :: IO ()
main = do
  basic <- parseModuleFile "tests/cases/basic.mlir"
  expectRight
    "basic.mlir"
    (mapLeft show basic)
    (Module (SomeExpr SW8 (ConstI SW8 7)))

  add <- parseModuleFile "tests/cases/add.mlir"
  expectRight
    "add.mlir"
    (mapLeft show add)
    ( Module
        ( SomeExpr
            SW8
            (AddI SW8 (ConstI SW8 (-7)) (ConstI SW8 1))
        )
    )

  expectLeft
    "操作数宽度不匹配被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant 7 : i8\n  %1 = arith.constant 1 : i32\n  %2 = arith.addi %0, %1 : i32\n}\n"
        )
    )

  expectLeft
    "同一操作数重复使用被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant 7 : i8\n  %1 = arith.addi %0, %0 : i8\n}\n"
        )
    )

  where
    mapLeft f = either (Left . f) Right
