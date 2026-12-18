{-# LANGUAGE GADTs #-}

module MLIR.Mutator.Lab.Parser
  ( parseModule
  , parseModuleFile
  ) where

import Control.Monad (when)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as M
import Data.Set (Set)
import Data.Set qualified as S
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Type.Equality ((:~:) (Refl))
import Data.Void (Void)
import Text.Megaparsec
import Text.Megaparsec.Char
import Text.Megaparsec.Char.Lexer qualified as L

import MLIR.Mutator.Lab.Arith.Expr
import MLIR.Mutator.Lab.Arith.Types
import MLIR.Mutator.Lab.Syntax

type P = Parsec Void Text

sc :: P ()
sc = L.space space1 empty empty

lexeme :: P a -> P a
lexeme = L.lexeme sc

symbol :: Text -> P Text
symbol = L.symbol sc

-- | 解析期环境：仍存活（未被消费）的定义，以及出现过的全部定义名。
data ResolveEnv = ResolveEnv
  { live :: Map Text SomeExpr
  , defined :: Set Text
  }

emptyEnv :: ResolveEnv
emptyEnv = ResolveEnv M.empty S.empty

pModule :: P Module
pModule = do
  _ <- symbol "module"
  _ <- symbol "{"
  env <- pLines emptyEnv
  _ <- symbol "}"
  case M.toList (live env) of
    [(_, result)] -> pure (Module result)
    _ -> fail "存在未使用的值或共享使用（仅支持树形 SSA）"

-- | 逐行解析并消解 SSA 名字；每行结束后更新存活定义环境。
pLines :: ResolveEnv -> P ResolveEnv
pLines env = do
  mEnd <- optional (lookAhead (char '}'))
  case mEnd of
    Just _ -> pure env
    Nothing -> pOp env >>= pLines

pOp :: ResolveEnv -> P ResolveEnv
pOp env = do
  result <- pSsaName
  when (S.member result (defined env)) $
    fail (T.unpack ("重复定义 " <> result))
  _ <- symbol "="
  _ <- symbol "arith."
  op <- choice [symbol "constant", symbol "addi", symbol "subi", symbol "muli", symbol "extsi", symbol "trunci"]
  case op of
    "constant" -> do
      value <- lexeme (L.signed sc L.decimal)
      _ <- symbol ":"
      tyText <- lexeme pIntTypeText
      se <- buildConst value tyText
      pure (insertResult result se env)
    "addi" -> pBinOp env result op
    "subi" -> pBinOp env result op
    "muli" -> pBinOp env result op
    _ -> do
      -- extsi / trunci：%a : iSrc to iDst
      a <- pSsaName
      _ <- symbol ":"
      srcTy <- lexeme pIntTypeText
      _ <- symbol "to"
      dstTy <- lexeme pIntTypeText
      (seA, env1) <- consumeOperand env a
      se <- buildConv op seA srcTy dstTy
      pure (insertResult result se env1)

pBinOp :: ResolveEnv -> Text -> Text -> P ResolveEnv
pBinOp env result op = do
  a <- pSsaName
  _ <- symbol ","
  b <- pSsaName
  _ <- symbol ":"
  tyText <- lexeme pIntTypeText
  (seA, env1) <- consumeOperand env a
  (seB, env2) <- consumeOperand env1 b
  se <- buildBin op seA seB tyText
  pure (insertResult result se env2)

pSsaName :: P Text
pSsaName = lexeme $ do
  _ <- char '%'
  digits <- some digitChar
  pure ("%" <> T.pack digits)

pIntTypeText :: P Text
pIntTypeText = lexeme $ do
  _ <- char 'i'
  bits <- some digitChar
  pure ("i" <> T.pack bits)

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

-- | 检查操作数宽度与声明宽度一致，并恢复对应的类型化项。
operandAs :: SomeExpr -> SWidth w -> Either Text (Expr w)
operandAs (SomeExpr wx ex) wy =
  case geqWidth wx wy of
    Just Refl -> Right ex
    Nothing ->
      Left
        ( "操作数宽度 "
            <> widthText wx
            <> " 与声明宽度 "
            <> widthText wy
            <> " 不匹配"
        )

buildConst :: Integer -> Text -> P SomeExpr
buildConst value tyText =
  case parseWidthText tyText of
    Nothing -> fail (T.unpack ("未知类型 " <> tyText))
    Just (SomeWidth w) -> withKnownWidth w $
      case mkConstI value of
        Left err -> fail (T.unpack (renderArithError err))
        Right expr -> pure (SomeExpr w expr)

buildBin :: Text -> SomeExpr -> SomeExpr -> Text -> P SomeExpr
buildBin op a b tyText =
  case parseWidthText tyText of
    Nothing -> fail (T.unpack ("未知类型 " <> tyText))
    Just (SomeWidth w) -> withKnownWidth w $ do
      ea <- either (fail . T.unpack) pure (operandAs a w)
      eb <- either (fail . T.unpack) pure (operandAs b w)
      case op of
        "addi" -> pure (SomeExpr w (mkAddI ea eb))
        "subi" -> pure (SomeExpr w (mkSubI ea eb))
        "muli" -> pure (SomeExpr w (mkMulI ea eb))
        _ -> fail ("未知操作 arith." <> T.unpack op)

-- | 构造 @extsi@ / @trunci@：操作数宽度必须与声明源宽度一致，
-- 目标宽度方向由 smart constructor 检查（严格变宽 \/ 严格变窄）。
buildConv :: Text -> SomeExpr -> Text -> Text -> P SomeExpr
buildConv op a srcTyText dstTyText =
  case parseWidthText srcTyText of
    Nothing -> fail (T.unpack ("未知类型 " <> srcTyText))
    Just (SomeWidth wSrc) ->
      case parseWidthText dstTyText of
        Nothing -> fail (T.unpack ("未知类型 " <> dstTyText))
        Just (SomeWidth wDst) -> withKnownWidth wDst $ do
          ea <- either (fail . T.unpack) pure (operandAs a wSrc)
          let report = fail . T.unpack . renderArithError
          case op of
            "extsi" -> either report (pure . SomeExpr wDst) (mkExtSI ea)
            "trunci" -> either report (pure . SomeExpr wDst) (mkTruncI ea)
            _ -> fail ("未知操作 arith." <> T.unpack op)

-- | 从文本解析一个模块。
parseModule :: Text -> Either Text Module
parseModule src =
  case runParser (sc *> pModule <* eof) "<input>" src of
    Left err -> Left (T.pack (errorBundlePretty err))
    Right m -> Right m

-- | 读取文件并解析为模块。
parseModuleFile :: FilePath -> IO (Either Text Module)
parseModuleFile path = parseModule <$> TIO.readFile path
