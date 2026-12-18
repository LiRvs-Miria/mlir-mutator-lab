{-# LANGUAGE GADTs #-}

-- | 通用 MLIR 模块解析骨架：module 语法、SSA 消解、行脚手架。
-- 本模块对具体方言零知识：op 的名字与行内格式由 'OpTable' 注入。
module Parser
  ( P
  , sc
  , lexeme
  , symbol
  , OpParser
  , OpTable
  , ResolveEnv (..)
  , emptyEnv
  , consumeOperand
  , insertResult
  , pSsaName
  , parseModuleWith
  , parseModuleFileWith
  ) where

import Control.Monad (when)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as M
import Data.Set (Set)
import Data.Set qualified as S
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Void (Void)
import Text.Megaparsec
import Text.Megaparsec.Char
import Text.Megaparsec.Char.Lexer qualified as L

import Arith.Expr

type P = Parsec Void Text

sc :: P ()
sc = L.space space1 empty empty

lexeme :: P a -> P a
lexeme = L.lexeme sc

symbol :: Text -> P Text
symbol = L.symbol sc

-- | 一个 op 的行内解析器：op 名已由通用层查表匹配，条目负责剩余语法，
-- 通过 'consumeOperand' 取操作数，返回 (产物, 消费后的环境)。
type OpParser = ResolveEnv -> P (SomeExpr, ResolveEnv)

-- | 方言注册表：op 全名（如 @arith.addi@）→ 条目。
type OpTable = Map Text OpParser

-- | 解析期环境：仍存活（未被消费）的定义，以及出现过的全部定义名。
data ResolveEnv = ResolveEnv
  { live :: Map Text SomeExpr
  , defined :: Set Text
  }

emptyEnv :: ResolveEnv
emptyEnv = ResolveEnv M.empty S.empty

pModule :: OpTable -> P SomeExpr
pModule table = do
  _ <- symbol "module"
  _ <- symbol "{"
  env <- pLines table emptyEnv
  _ <- symbol "}"
  case M.toList (live env) of
    [(_, result)] -> pure result
    _ -> fail "存在未使用的值或共享使用（仅支持树形 SSA）"

-- | 逐行解析并消解 SSA 名字；每行结束后更新存活定义环境。
pLines :: OpTable -> ResolveEnv -> P ResolveEnv
pLines table env = do
  mEnd <- optional (lookAhead (char '}'))
  case mEnd of
    Just _ -> pure env
    Nothing -> pOp table env >>= pLines table

pOp :: OpTable -> ResolveEnv -> P ResolveEnv
pOp table env = do
  result <- pSsaName
  when (S.member result (defined env)) $
    fail (T.unpack ("重复定义 " <> result))
  _ <- symbol "="
  opName <- pOpName
  entry <- case M.lookup opName table of
    Just e -> pure e
    Nothing -> fail (T.unpack ("未知 op " <> opName))
  (se, env1) <- entry env
  pure (insertResult result se env1)

pSsaName :: P Text
pSsaName = lexeme $ do
  _ <- char '%'
  digits <- some digitChar
  pure ("%" <> T.pack digits)

-- | op 全名：字母、数字、下划线、点（如 @arith.addi@）。
pOpName :: P Text
pOpName = lexeme $ T.pack <$> some (alphaNumChar <|> char '_' <|> char '.')

-- | 取出并消费一个 SSA 定义的引用（每个定义只允许使用一次）。
consumeOperand :: ResolveEnv -> Text -> P (SomeExpr, ResolveEnv)
consumeOperand env name =
  case M.lookup name (live env) of
    Nothing -> fail (T.unpack (name <> " 未定义或已被消费"))
    Just se ->
      pure (se, env {live = M.delete name (live env)})

insertResult :: Text -> SomeExpr -> ResolveEnv -> ResolveEnv
insertResult name se env =
  env
    { live = M.insert name se (live env)
    , defined = S.insert name (defined env)
    }

-- | 用给定方言表从文本解析一个模块。
parseModuleWith :: OpTable -> Text -> Either Text SomeExpr
parseModuleWith table src =
  case runParser (sc *> pModule table <* eof) "<input>" src of
    Left err -> Left (T.pack (errorBundlePretty err))
    Right m -> Right m

-- | 用给定方言表读取文件并解析。
parseModuleFileWith :: OpTable -> FilePath -> IO (Either Text SomeExpr)
parseModuleFileWith table path = parseModuleWith table <$> TIO.readFile path
