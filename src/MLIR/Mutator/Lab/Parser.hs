module MLIR.Mutator.Lab.Parser
  ( parseModule
  , parseModuleFile
  ) where

import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Void (Void)
import Text.Megaparsec
import Text.Megaparsec.Char
import Text.Megaparsec.Char.Lexer qualified as L

import MLIR.Mutator.Lab.Syntax

type P = Parsec Void Text

sc :: P ()
sc = L.space space1 empty empty

lexeme :: P a -> P a
lexeme = L.lexeme sc

symbol :: Text -> P Text
symbol = L.symbol sc

pModule :: P Module
pModule = do
  _ <- symbol "module"
  ops <- between (symbol "{") (symbol "}") (many pOp)
  pure (Module ops)

pOp :: P Op
pOp = pConstOp

pConstOp :: P Op
pConstOp = do
  result <- pSsaName
  _ <- symbol "="
  _ <- symbol "arith.constant"
  value <- lexeme (L.signed sc L.decimal)
  _ <- symbol ":"
  ty <- lexeme pIntType
  pure (ConstOp result value ty)

pSsaName :: P Text
pSsaName = lexeme $ do
  _ <- char '%'
  digits <- some digitChar
  pure ("%" <> T.pack digits)

pIntType :: P MlirType
pIntType = do
  _ <- char 'i'
  bits <- some digitChar
  pure (IntType (read (T.unpack (T.pack bits))))

-- | Parse a module from text.
parseModule :: Text -> Either Text Module
parseModule src =
  case runParser (sc *> pModule <* eof) "<input>" src of
    Left err -> Left (T.pack (errorBundlePretty err))
    Right m -> Right m

-- | Read a file and parse it as a module.
parseModuleFile :: FilePath -> IO (Either Text Module)
parseModuleFile path = parseModule <$> TIO.readFile path
