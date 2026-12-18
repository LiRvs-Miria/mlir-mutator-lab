module Main (main) where

import Data.Text (Text)
import Data.Text qualified as T
import Gen (genSomeExpr, genSomeWidthPair, shrinkSomeExpr)
import MLIR.Mutator.Lab
import System.Exit (exitFailure)
import Test.QuickCheck
  ( Property
  , conjoin
  , forAll
  , forAllShrink
  , isSuccess
  , maxSuccess
  , property
  , quickCheckWithResult
  , stdArgs
  , (===)
  )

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

-- | 构造期错误在测试里视为致命（smart constructor 用法本身写错）。
mustRight :: Either ArithError (Expr w) -> Expr w
mustRight (Left err) = error (T.unpack (renderArithError err))
mustRight (Right e) = e

-- | 运行一条 QuickCheck 性质；失败即退出非零。
runProp :: String -> Property -> IO ()
runProp name p = do
  r <- quickCheckWithResult stdArgs {maxSuccess = 1000} p
  if isSuccess r
    then putStrLn ("PASS: " ++ name)
    else do
      putStrLn ("FAIL: " ++ name)
      exitFailure

-- | 在给定目标宽度下调用 smart constructor（宽度作为值传入并在其上
-- 恢复字典，目标宽度经签名结果类型强制统一，避免字典歧义）。
tryExtSI :: Expr w -> SWidth w' -> Either ArithError (Expr w')
tryExtSI a w' = withKnownWidth w' (mkExtSI a)

tryTruncI :: Expr w -> SWidth w' -> Either ArithError (Expr w')
tryTruncI a w' = withKnownWidth w' (mkTruncI a)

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
    (Module (SomeExpr SW16 (ExtSI SW8 (ConstI SW8 7) SW16)))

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

  -- extsi / trunci 解析
  expectRight
    "extsi 解析"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant -7 : i8\n  %1 = arith.extsi %0 : i8 to i32\n}\n"
        )
    )
    (Module (SomeExpr SW32 (ExtSI SW8 (ConstI SW8 (-7)) SW32)))

  expectLeft
    "extsi 同宽被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant -7 : i8\n  %1 = arith.extsi %0 : i8 to i8\n}\n"
        )
    )

  expectLeft
    "trunci 变宽被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant 7 : i8\n  %1 = arith.trunci %0 : i8 to i16\n}\n"
        )
    )

  expectLeft
    "extsi 声明源宽度不匹配被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant -7 : i8\n  %1 = arith.extsi %0 : i16 to i32\n}\n"
        )
    )

  expectLeft
    "trunci 未知目标宽度被拒绝"
    ( mapLeft
        show
        ( parseModule
            "module {\n  %0 = arith.constant 300 : i32\n  %1 = arith.trunci %0 : i32 to i12\n}\n"
        )
    )

  -- 含 trunci + extsi 的模块：确定性打印与往返
  case
    parseModule
      "module {\n  %0 = arith.constant 300 : i32\n  %1 = arith.trunci %0 : i32 to i8\n  %2 = arith.extsi %1 : i8 to i16\n}\n"
    of
    Left err -> do
      putStrLn ("FAIL: 转换链解析失败: " ++ show err)
      exitFailure
    Right m -> do
      let printed :: Text
          printed =
            "module {\n"
              <> "  %0 = arith.constant 300 : i32\n"
              <> "  %1 = arith.trunci %0 : i32 to i8\n"
              <> "  %2 = arith.extsi %1 : i8 to i16\n"
              <> "}\n"
      expectRight "转换链打印确定性" (Right (printModule m)) printed
      case parseModule (printModule m) of
        Right m' | m' == m -> putStrLn "PASS: 转换链打印往返"
        Right m' -> do
          putStrLn ("FAIL: 转换链打印往返: got " ++ show m')
          exitFailure
        Left err -> do
          putStrLn ("FAIL: 转换链打印往返解析失败: " ++ show err)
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

  -- Z/2^n 求值器：单元语义
  expectTrue "eval i8 (-7) = 249" (evalExpr (ConstI SW8 (-7)) == 249)
  expectTrue
    "eval addi 127+1 回绕为 128"
    (evalExpr (mkAddI (ConstI SW8 127) (ConstI SW8 1)) == 128)
  expectTrue
    "eval subi 0-1 = 255"
    (evalExpr (mkSubI (ConstI SW8 0) (ConstI SW8 1)) == 255)
  expectTrue
    "eval muli 16*16 回绕为 0"
    (evalExpr (mkMulI (ConstI SW8 16) (ConstI SW8 16)) == 0)
  expectTrue
    "eval extsi i8 (-1) -> i32 = 2^32-1"
    ( evalExpr (mustRight (mkExtSI (ConstI SW8 (-1)) :: Either ArithError (Expr W32)))
        == 2 ^ (32 :: Int) - 1
    )
  expectTrue
    "eval extsi i8 5 -> i16 数值不变"
    (evalExpr (mustRight (mkExtSI (ConstI SW8 5) :: Either ArithError (Expr W16))) == 5)
  expectTrue
    "eval trunci i32 300 -> i8 = 44"
    (evalExpr (mustRight (mkTruncI (ConstI SW32 300) :: Either ArithError (Expr W8))) == 44)
  expectTrue
    "eval trunci i32 (-1) -> i8 = 255"
    (evalExpr (mustRight (mkTruncI (ConstI SW32 (-1)) :: Either ArithError (Expr W8))) == 255)

  -- 含 extsi/trunci 的项：200（i16）截断到 i8 再符号扩展到 i32，乘 1。
  let convTerm :: Expr W32
      convTerm =
        let t = mustRight (mkTruncI (mkAddI (ConstI SW16 200) (ConstI SW16 0)) :: Either ArithError (Expr W8))
            e = mustRight (mkExtSI t :: Either ArithError (Expr W32))
         in mkMulI e (ConstI SW32 1)
  expectTrue "eval convTerm = 2^32-56" (evalExpr convTerm == 2 ^ (32 :: Int) - 56)
  expectTrue
    "eval (derive t) == eval t (convTerm, seed 0..63)"
    ( and
        [ case deriveOnce s convTerm of
            Nothing -> False
            Just d -> evalExpr (derivationResult d) == evalExpr convTerm
        | s <- [0 .. 63]
        ]
    )

  -- 等价性质：单步推导在 Z/2^n 中保持求值结果。
  evalTargets <-
    traverse
      ( \p -> do
          r <- parseModuleFile p
          case r of
            Left err -> do
              putStrLn ("FAIL: eval 输入解析失败 " ++ p ++ ": " ++ show err)
              exitFailure
            Right m -> pure (p, m)
      )
      ["tests/cases/basic.mlir", "tests/cases/add.mlir", "tests/cases/derive-multi.mlir"]
  mapM_
    ( \(p, m) ->
        expectTrue
          ("eval (derive t) == eval t (" ++ p ++ ", seed 0..63)")
          ( and
              [ case deriveModuleOnce s m of
                  Nothing -> True
                  Just (_, _, m') -> evalModule m' == evalModule m
              | s <- [0 .. 63]
              ]
          )
    )
    evalTargets

  -- QuickCheck 性质：4 条 × 1000
  runProp
    "QC roundtrip：printModule ∘ parseModule = id"
    ( forAllShrink genSomeExpr shrinkSomeExpr $ \se ->
        parseModule (printModule (Module se)) === Right (Module se)
    )
  runProp
    "QC eval (derive t) == eval t"
    ( forAllShrink genSomeExpr shrinkSomeExpr $ \se ->
        conjoin
          [ case deriveSome s se of
              Nothing -> property True
              Just (_, _, se') -> evalSomeExpr se' === evalSomeExpr se
          | s <- [0 .. 20 :: Int]
          ]
    )
  runProp
    "QC extsi 方向律：仅严格变宽可构造"
    ( forAll genSomeWidthPair $ \(SomeWidth ws, SomeWidth wd) ->
        let c = ConstI ws 0
         in case tryExtSI c wd of
              Right _ -> widthBits wd > widthBits ws
              Left _ -> widthBits wd <= widthBits ws
    )
  runProp
    "QC trunci 方向律：仅严格变窄可构造"
    ( forAll genSomeWidthPair $ \(SomeWidth ws, SomeWidth wd) ->
        let c = ConstI ws 0
         in case tryTruncI c wd of
              Right _ -> widthBits wd < widthBits ws
              Left _ -> widthBits wd >= widthBits ws
    )

  where
    mapLeft f = either (Left . f) Right
