module Main (main) where

import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Lab
import System.Environment (getArgs)
import System.Exit (die)
import System.IO (hPutStrLn, stderr)

usage :: String
usage = "usage: mlir-mutator-lab <file.mlir> [seed] [steps]"

main :: IO ()
main = do
  args <- getArgs
  case args of
    [p] -> showParsed p
    [p, s, k] -> do
      seed <- readInt s
      steps <- readInt k
      mutate p seed steps
    _ -> die usage

readInt :: String -> IO Int
readInt s = case reads s of
  [(n, "")] -> pure n
  _ -> die ("不是整数: " ++ s)

-- | 只解析并打印（恒等闭环）。
showParsed :: FilePath -> IO ()
showParsed p = do
  result <- parseModuleFile p
  case result of
    Left err -> die (T.unpack err)
    Right se -> TIO.putStrLn (printModule se)

-- | 闭环：解析 → 随机律链 → 打印终态 MLIR（步骤轨迹走 stderr）。
mutate :: FilePath -> Int -> Int -> IO ()
mutate p seed steps = do
  result <- parseModuleFile p
  case result of
    Left err -> die (T.unpack err)
    Right se -> do
      let chain = deriveChain seed steps se
      mapM_
        ( \(i, (law, _, _)) ->
            hPutStrLn stderr ("step " ++ show i ++ ": " ++ T.unpack law)
        )
        (zip [1 :: Int ..] chain)
      case reverse chain of
        (_, _, final) : _ -> TIO.putStrLn (printModule final)
        [] -> TIO.putStrLn (printModule se)
