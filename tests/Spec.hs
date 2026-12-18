module Main (main) where

import Data.Text (Text)
import Data.Text qualified as T
import Gen (genSomeExpr, genSomeWidthPair, shrinkSomeExpr)
import Lab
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
  , ( "add-comm"
    , "tests/cases/law-add-comm.mlir"
    , "tests/cases/law-add-comm.expected.mlir"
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
    (Right input, Right expected) ->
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
    (SomeExpr SW16 (ExtSI SW8 (ConstI SW8 7) SW16))

  add <- parseModuleFile "tests/cases/add.mlir"
  expectRight
    "add.mlir"
    (mapLeft show add)
    ( SomeExpr
        SW8
        (AddI SW8 (ConstI SW8 (-7)) (ConstI SW8 1))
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
    (SomeExpr SW32 (ExtSI SW8 (ConstI SW8 (-7)) SW32))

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
      expectTrue "单步推导可复现" (deriveSome 0 m == deriveSome 0 m)
      -- 逐 seed 与律语义对账，不钉死种子→律映射（律表增删不必重算断言）：
      -- mul-one → 根部缩项；add-zero → [GoLeft] 缩项；add-comm → [GoLeft] 翻转
      let expectedFor law = case law of
            "mul-one" ->
              Just
                ( SomeExpr SW8 (AddI SW8 (ConstI SW8 5) (ConstI SW8 0))
                , []
                )
            "add-zero" ->
              Just
                ( SomeExpr SW8 (MulI SW8 (ConstI SW8 5) (ConstI SW8 1))
                , [GoLeft]
                )
            "add-comm" ->
              Just
                ( SomeExpr SW8 (MulI SW8 (AddI SW8 (ConstI SW8 0) (ConstI SW8 5)) (ConstI SW8 1))
                , [GoLeft]
                )
            _ -> Nothing
      mapM_
        ( \s -> case deriveSome s m of
            Nothing -> expectTrue ("单步推导 seed " ++ show s ++ " 有结果") False
            Just (law, pos, r) -> case expectedFor law of
              Just (er, epos) ->
                expectTrue
                  ("单步推导 seed " ++ show s ++ " 与律 " ++ T.unpack law ++ " 语义一致")
                  (r == er && pos == epos)
              Nothing -> expectTrue ("未知律 " ++ T.unpack law) False
        )
        [0 .. 9 :: Int]
      let reachableLaws = [law | s <- [0 .. 9], Just (law, _, _) <- [deriveSome s m]]
      expectTrue
        "不同种子可命中不同律"
        ("mul-one" `elem` reachableLaws && "add-zero" `elem` reachableLaws)

  basicForDerive <- parseModuleFile "tests/cases/basic.mlir"
  case basicForDerive of
    Right bm -> expectTrue "无可应用律时返回 Nothing" (deriveSome 0 bm == Nothing)
    Left err -> do
      putStrLn ("FAIL: basic.mlir 解析失败: " ++ show err)
      exitFailure

  -- Z/2^n 求值器：单元语义
  expectTrue "eval i8 (-7) = 249" (evalExpr (ConstI SW8 (-7)) == 249)
  expectTrue
    "eval addi 127+1 回绕为 128"
    (evalExpr (AddI SW8 (ConstI SW8 127) (ConstI SW8 1)) == 128)
  expectTrue
    "eval subi 0-1 = 255"
    (evalExpr (SubI SW8 (ConstI SW8 0) (ConstI SW8 1)) == 255)
  expectTrue
    "eval muli 16*16 回绕为 0"
    (evalExpr (MulI SW8 (ConstI SW8 16) (ConstI SW8 16)) == 0)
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
        let t = mustRight (mkTruncI (AddI SW16 (ConstI SW16 200) (ConstI SW16 0)) :: Either ArithError (Expr W8))
            e = mustRight (mkExtSI t :: Either ArithError (Expr W32))
         in MulI SW32 e (ConstI SW32 1)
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
              [ case deriveSome s m of
                  Nothing -> True
                  Just (_, _, m') -> evalSomeExpr m' == evalSomeExpr m
              | s <- [0 .. 63]
              ]
          )
    )
    evalTargets

  -- 闭环：解析 → 随机律链 → 打印 → 再解析 → 求值不变
  closedInput <- parseModuleFile "tests/cases/derive-multi.mlir"
  case closedInput of
    Left err -> do
      putStrLn ("FAIL: 闭环输入解析失败: " ++ show err)
      exitFailure
    Right m0 -> do
      let chain = deriveChain 42 10 m0
          final = case reverse chain of
            (_, _, f) : _ -> f
            [] -> m0
          reparsed = parseModule (printModule final)
      expectTrue
        "闭环：链非空（add-comm 不缩项，预算可跑满）"
        (not (null chain))
      expectTrue "闭环：同 seed 确定性" (deriveChain 42 10 m0 == deriveChain 42 10 m0)
      case reparsed of
        Right m1 ->
          expectTrue
            "闭环：终态打印可重解析且求值不变"
            (evalSomeExpr m1 == evalSomeExpr m0)
        Left err -> do
          putStrLn ("FAIL: 闭环终态重解析失败: " ++ show err)
          exitFailure

  -- QuickCheck 性质：5 条 × 1000
  runProp
    "QC roundtrip：printModule ∘ parseModule = id"
    ( forAllShrink genSomeExpr shrinkSomeExpr $ \se ->
        parseModule (printModule se) === Right se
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
  runProp
    "QC eval (chain t) == eval t"
    ( forAll genSomeExpr $ \se ->
        conjoin
          [ case reverse (deriveChain s 20 se) of
              [] -> property True
              (_, _, f) : _ -> evalSomeExpr f === evalSomeExpr se
          | s <- [0 .. 5 :: Int]
          ]
    )

  where
    mapLeft f = either (Left . f) Right
