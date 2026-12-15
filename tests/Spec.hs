module Main (main) where

import Data.Text (Text)
import Data.Text qualified as T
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

expectTrue :: String -> Bool -> IO ()
expectTrue name ok =
  if ok
    then putStrLn ("PASS: " ++ name)
    else do
      putStrLn ("FAIL: " ++ name)
      exitFailure

expectLeft :: Show a => String -> Either String a -> IO ()
expectLeft name result =
  case result of
    Left _ -> putStrLn ("PASS: " ++ name)
    Right actual -> do
      putStrLn ("FAIL: " ++ name ++ ": expected failure, got " ++ show actual)
      exitFailure

applyLawToSome :: Law -> SomeExpr -> Maybe SomeExpr
applyLawToSome law (SomeExpr w e) = SomeExpr w <$> lawApply law e

lawCases :: [(Text, FilePath, FilePath)]
lawCases =
  [ ( "add-zero"
    , "tests/cases/law-add-zero.mlir"
    , "tests/cases/law-add-zero.expected.mlir"
    )
  , ( "sub-self"
    , "tests/cases/law-sub-self.mlir"
    , "tests/cases/law-sub-self.expected.mlir"
    )
  , ( "sub-zero"
    , "tests/cases/law-sub-zero.mlir"
    , "tests/cases/law-sub-zero.expected.mlir"
    )
  , ( "mul-one"
    , "tests/cases/law-mul-one.mlir"
    , "tests/cases/law-mul-one.expected.mlir"
    )
  , ( "mul-zero"
    , "tests/cases/law-mul-zero.mlir"
    , "tests/cases/law-mul-zero.expected.mlir"
    )
  ]

runLawCase :: (Text, FilePath, FilePath) -> IO ()
runLawCase (lawNameText, inputPath, expectedPath) = do
  inputResult <- parseModuleFile inputPath
  expectedResult <- parseModuleFile expectedPath
  case (inputResult, expectedResult) of
    (Left err, _) -> do
      putStrLn ("FAIL: 律 " ++ T.unpack lawNameText ++ " 输入解析失败: " ++ show err)
      exitFailure
    (_, Left err) -> do
      putStrLn ("FAIL: 律 " ++ T.unpack lawNameText ++ " 期望解析失败: " ++ show err)
      exitFailure
    (Right (Module input), Right (Module expected)) ->
      case findLaw lawNameText of
        Nothing -> do
          putStrLn ("FAIL: 找不到律 " ++ T.unpack lawNameText)
          exitFailure
        Just law ->
          case applyLawToSome law input of
            Nothing -> do
              putStrLn ("FAIL: 律 " ++ T.unpack lawNameText ++ " 未匹配")
              exitFailure
            Just actual
              | actual == expected ->
                  putStrLn ("PASS: 律 " ++ T.unpack lawNameText ++ " (MLIR)")
              | otherwise -> do
                  putStrLn
                    ( "FAIL: 律 "
                        ++ T.unpack lawNameText
                        ++ ": expected "
                        ++ show expected
                        ++ ", got "
                        ++ show actual
                    )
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

  parsedAdd <- parseModuleFile "tests/cases/add.mlir"
  case parsedAdd of
    Left err -> do
      putStrLn ("FAIL: printer: " ++ show err)
      exitFailure
    Right m -> do
      let printed :: Text
          printed =
            "module {\n"
              <> "  %0 = arith.constant -7 : i8\n"
              <> "  %1 = arith.constant 1 : i8\n"
              <> "  %2 = arith.addi %0, %1 : i8\n"
              <> "}\n"
      if printModule m == printed
        then putStrLn "PASS: printModule 确定性输出"
        else do
          putStrLn "FAIL: printModule 确定性输出"
          exitFailure
      case parseModule (printModule m) of
        Right m' | m' == m -> putStrLn "PASS: printModule 往返"
        Right m' -> do
          putStrLn ("FAIL: printModule 往返: got " ++ show m')
          exitFailure
        Left err -> do
          putStrLn ("FAIL: printModule 往返解析失败: " ++ show err)
          exitFailure

  mapM_ runLawCase lawCases

  deriveInput <- parseModuleFile "tests/cases/derive-multi.mlir"
  case deriveInput of
    Left err -> do
      putStrLn ("FAIL: 单步推导输入解析失败: " ++ show err)
      exitFailure
    Right m -> do
      expectTrue "单步推导可复现" (deriveModuleOnce 0 m == deriveModuleOnce 0 m)
      case deriveModuleOnce 0 m of
        Nothing -> expectTrue "单步推导 seed 0 有结果" False
        Just (law, pos, Module r) ->
          expectTrue
            "单步推导 seed 0 命中根节点 mul-one"
            ( law == "mul-one"
                && pos == []
                && printModule (Module r)
                  == ( "module {\n"
                         <> "  %0 = arith.constant 5 : i8\n"
                         <> "  %1 = arith.constant 0 : i8\n"
                         <> "  %2 = arith.addi %0, %1 : i8\n"
                         <> "}\n"
                     )
            )
      case deriveModuleOnce 2 m of
        Nothing -> expectTrue "单步推导 seed 2 有结果" False
        Just (law, pos, Module r) ->
          expectTrue
            "单步推导 seed 2 命中子节点 add-zero"
            ( law == "add-zero"
                && pos == [GoLeft]
                && printModule (Module r)
                  == ( "module {\n"
                         <> "  %0 = arith.constant 5 : i8\n"
                         <> "  %1 = arith.constant 1 : i8\n"
                         <> "  %2 = arith.muli %0, %1 : i8\n"
                         <> "}\n"
                     )
            )
      let reachableLaws = [law | s <- [0 .. 5], Just (law, _, _) <- [deriveModuleOnce s m]]
      expectTrue
        "不同种子可命中不同律"
        ("mul-one" `elem` reachableLaws && "add-zero" `elem` reachableLaws)

  basicForDerive <- parseModuleFile "tests/cases/basic.mlir"
  case basicForDerive of
    Right bm -> expectTrue "无可应用律时返回 Nothing" (deriveModuleOnce 0 bm == Nothing)
    Left err -> do
      putStrLn ("FAIL: basic.mlir 解析失败: " ++ show err)
      exitFailure

  where
    mapLeft f = either (Left . f) Right
