{-# LANGUAGE GADTs #-}

-- | arith 方言的 op 注册表与类型化项构造。
-- 通用解析骨架见 "Parser"；本模块只提供 arith 的枚举与格式。
module Arith.Parser
  ( arithOps
  , parseModule
  , parseModuleFile
  ) where

import Data.Map.Strict qualified as M
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Type.Equality ((:~:) (Refl))
import Text.Megaparsec (some)
import Text.Megaparsec.Char (char, digitChar)
import Text.Megaparsec.Char.Lexer qualified as L

import Arith.Expr
import Arith.Types
import Parser

data BinOp = AddOp | SubOp | MulOp

data ConvOp = ExtOp | TruncOp

-- | arith 的 op 注册表。
arithOps :: OpTable
arithOps =
  M.fromList
    [ ("arith.constant", constOp)
    , ("arith.addi", binOp AddOp)
    , ("arith.subi", binOp SubOp)
    , ("arith.muli", binOp MulOp)
    , ("arith.extsi", convOp ExtOp)
    , ("arith.trunci", convOp TruncOp)
    ]

constOp :: OpParser
constOp env = do
  value <- lexeme (L.signed sc L.decimal)
  _ <- symbol ":"
  tyText <- lexeme pIntTypeText
  se <- buildConst value tyText
  pure (se, env)

binOp :: BinOp -> OpParser
binOp op env = do
  a <- pSsaName
  _ <- symbol ","
  b <- pSsaName
  _ <- symbol ":"
  tyText <- lexeme pIntTypeText
  (seA, env1) <- consumeOperand env a
  (seB, env2) <- consumeOperand env1 b
  se <- buildBin op seA seB tyText
  pure (se, env2)

convOp :: ConvOp -> OpParser
convOp op env = do
  a <- pSsaName
  _ <- symbol ":"
  srcTy <- lexeme pIntTypeText
  _ <- symbol "to"
  dstTy <- lexeme pIntTypeText
  (seA, env1) <- consumeOperand env a
  se <- buildConv op seA srcTy dstTy
  pure (se, env1)

pIntTypeText :: P Text
pIntTypeText = lexeme $ do
  _ <- char 'i'
  bits <- some digitChar
  pure ("i" <> T.pack bits)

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

buildBin :: BinOp -> SomeExpr -> SomeExpr -> Text -> P SomeExpr
buildBin op a b tyText =
  case parseWidthText tyText of
    Nothing -> fail (T.unpack ("未知类型 " <> tyText))
    Just (SomeWidth w) -> withKnownWidth w $ do
      ea <- either (fail . T.unpack) pure (operandAs a w)
      eb <- either (fail . T.unpack) pure (operandAs b w)
      pure $ case op of
        AddOp -> SomeExpr w (AddI w ea eb)
        SubOp -> SomeExpr w (SubI w ea eb)
        MulOp -> SomeExpr w (MulI w ea eb)

-- | 目标宽度方向由 smart constructor 检查（严格变宽 \/ 严格变窄）。
buildConv :: ConvOp -> SomeExpr -> Text -> Text -> P SomeExpr
buildConv op a srcTyText dstTyText =
  case parseWidthText srcTyText of
    Nothing -> fail (T.unpack ("未知类型 " <> srcTyText))
    Just (SomeWidth wSrc) ->
      case parseWidthText dstTyText of
        Nothing -> fail (T.unpack ("未知类型 " <> dstTyText))
        Just (SomeWidth wDst) -> withKnownWidth wDst $ do
          ea <- either (fail . T.unpack) pure (operandAs a wSrc)
          case op of
            ExtOp -> report wDst (mkExtSI ea)
            TruncOp -> report wDst (mkTruncI ea)
  where
    report wDst = either (fail . T.unpack . renderArithError) (pure . SomeExpr wDst)

-- | 用 arith 方言表解析一个模块。
parseModule :: Text -> Either Text SomeExpr
parseModule = parseModuleWith arithOps

-- | 用 arith 方言表读取文件并解析。
parseModuleFile :: FilePath -> IO (Either Text SomeExpr)
parseModuleFile = parseModuleFileWith arithOps
