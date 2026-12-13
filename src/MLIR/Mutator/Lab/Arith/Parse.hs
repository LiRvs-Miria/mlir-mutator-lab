{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | Parser for the printed form of 'Expr': one op per line, SSA names
-- in post-order (see "MLIR.Mutator.Lab.Arith.Print").
--
-- The parser re-checks every invariant the printer guarantees — range
-- on constants, width moves on conversions, single-use SSA names
-- (sharing is not representable in a tree) — via the same smart
-- constructors the generator uses. A mutant that prints and parses
-- back has therefore passed the full legality gate of this subset.
module MLIR.Mutator.Lab.Arith.Parse
  ( SomeExpr (..)
  , ParseFailure (..)
  , parseExprStream
  ) where

import Control.Monad (foldM, when)
import Data.Bifunctor (first)
import Data.Map.Strict qualified as M
import Data.Set qualified as S
import Data.Text (Text)
import Data.Text qualified as T
import Data.Type.Equality ((:~:) (Refl))
import Data.Void (Void)
import Text.Megaparsec (Parsec, choice, eof, runParser, some, try)
import Text.Megaparsec.Error (errorBundlePretty)
import Text.Megaparsec.Char (char, digitChar, hspace, string)
import Text.Megaparsec.Char.Lexer qualified as L

import MLIR.Mutator.Lab.Arith.Expr
  ( ArithError
  , Expr
  , mkAddI
  , mkConstI
  , mkExtSI
  , mkMulI
  , mkSubI
  , mkTruncI
  , renderArithError
  )
import MLIR.Mutator.Lab.Arith.Types
  ( KnownWidth (..)
  , SWidth
  , SomeWidth (..)
  , geqWidth
  , parseWidthText
  , withKnownWidth
  , widthText
  )

-- | A term whose width was recovered from the text.
data SomeExpr = forall w. KnownWidth w => SomeExpr (SWidth w) (Expr w)

deriving instance Show SomeExpr

data ParseFailure
  = SyntaxFailure Text
  | ScopeFailure Text
  deriving (Eq, Show)

render :: ArithError -> ParseFailure
render = ScopeFailure . renderArithError

-- | Parse a whole printed term.
parseExprStream :: Text -> Either ParseFailure SomeExpr
parseExprStream t = do
  let ls = filter (not . T.null . T.strip) (T.lines t)
  when (null ls) $ Left (ScopeFailure "empty term")
  raw <-
    traverse
      (\(n, l) -> first (syntaxAt n) (parseOne n l))
      (zip [1 :: Int ..] ls)
  resolve raw
  where
    syntaxAt n msg = SyntaxFailure ("line " <> T.pack (show n) <> ": " <> msg)

-- ---------------------------------------------------------------------------
-- Raw syntax (no scope resolution yet)

data RawLine
  = RConst Int Integer Text
  | RBin Int Text Int Int Text
  | RConv Int Text Int Text Text
  deriving (Eq, Show)

lineId :: RawLine -> Int
lineId l = case l of
  RConst i _ _ -> i
  RBin i _ _ _ _ -> i
  RConv i _ _ _ _ -> i

lineRefs :: RawLine -> [Int]
lineRefs l = case l of
  RConst {} -> []
  RBin _ _ a b _ -> [a, b]
  RConv _ _ a _ _ -> [a]

type P = Parsec Void Text

lexeme :: P a -> P a
lexeme p = p <* hspace

symbol :: Text -> P Text
symbol s = lexeme (string s)

pSSAId :: P Int
pSSAId = lexeme (char '%' *> L.decimal)

pInteger :: P Integer
pInteger = lexeme (L.signed hspace L.decimal)

pITypeText :: P Text
pITypeText = lexeme (char 'i' *> (T.pack . ('i' :) <$> some digitChar))

parseOne :: Int -> Text -> Either Text RawLine
parseOne n l =
  first
    (T.pack . errorBundlePretty)
    (runParser (pLine <* eof) ("line " <> show n) l)

pLine :: P RawLine
pLine = hspace *> choice [try pConst, try pBin, try pConv]

pConst :: P RawLine
pConst = do
  i <- pSSAId
  _ <- symbol "="
  _ <- symbol "arith.constant"
  v <- pInteger
  _ <- symbol ":"
  ty <- pITypeText
  pure (RConst i v ty)

pBin :: P RawLine
pBin = do
  i <- pSSAId
  _ <- symbol "="
  _ <- symbol "arith."
  op <- choice (map symbol ["addi", "subi", "muli"])
  a <- pSSAId
  _ <- symbol ","
  b <- pSSAId
  _ <- symbol ":"
  ty <- pITypeText
  pure (RBin i op a b ty)

pConv :: P RawLine
pConv = do
  i <- pSSAId
  _ <- symbol "="
  _ <- symbol "arith."
  op <- choice (map symbol ["extsi", "trunci"])
  a <- pSSAId
  _ <- symbol ":"
  tyS <- pITypeText
  _ <- symbol "to"
  tyD <- pITypeText
  pure (RConv i op a tyS tyD)

-- ---------------------------------------------------------------------------
-- Scope resolution and legality

-- | Environment: live defs (not yet consumed) and all ids ever defined.
type Env = (M.Map Int SomeExpr, S.Set Int)

resolve :: [RawLine] -> Either ParseFailure SomeExpr
resolve ls = do
  let lastI = lineId (last ls)
  (m', _) <- foldM step (M.empty, S.empty) ls
  -- after every line, exactly the result value must remain unconsumed;
  -- anything else is a dead value or shared use
  case M.toList m' of
    [(i, se)] | i == lastI -> pure se
    _ ->
      Left
        ( ScopeFailure
            "dead values or shared uses detected (tree-shaped SSA only)"
        )
  where
    step env@(m, defIds) ln = do
      let i = lineId ln
      when (S.member i defIds) $
        Left (ScopeFailure (T.pack ("duplicate definition %" <> show i)))
      operands <- traverse (lookupLive env) (lineRefs ln)
      (iBuilt, se) <- build ln operands
      when (iBuilt /= i) $
        Left (ScopeFailure "internal: builder id mismatch")
      let m1 = foldl (flip M.delete) m (lineRefs ln)
      pure (M.insert i se m1, S.insert i defIds)

lookupLive :: Env -> Int -> Either ParseFailure SomeExpr
lookupLive (m, _) n =
  maybe
    (Left (ScopeFailure (T.pack ("%" <> show n <> " is undefined or already consumed"))))
    Right
    (M.lookup n m)

-- | Parse a type text and pass the width (with its dictionary) to the
-- continuation.
withParsedWidth :: Text -> (forall ww. KnownWidth ww => SWidth ww -> Either ParseFailure a) -> Either ParseFailure a
withParsedWidth ty k = case parseWidthText ty of
  Nothing -> Left (ScopeFailure ("unknown type " <> ty))
  Just (SomeWidth w) -> withKnownWidth w (k w)

-- | Check the operand's width against the declared one and recover the
-- typed term.
operandAs :: SomeExpr -> SWidth w -> Either ParseFailure (Expr w)
operandAs (SomeExpr wx ex) wy =
  case geqWidth wx wy of
    Just Refl -> Right ex
    Nothing ->
      Left
        ( ScopeFailure
            ("operand type " <> widthText wx <> " does not match declared " <> widthText wy)
        )

build :: RawLine -> [SomeExpr] -> Either ParseFailure (Int, SomeExpr)
build (RConst i v ty) [] =
  withParsedWidth ty $ \w ->
    withKnownWidth w $ do
      e <- first render (mkConstI v)
      pure (i, SomeExpr w e)
build (RBin i opName _ _ ty) [ea, eb] =
  withParsedWidth ty $ \w -> do
    xa <- operandAs ea w
    xb <- operandAs eb w
    f <- case opName of
      "addi" -> Right mkAddI
      "subi" -> Right mkSubI
      "muli" -> Right mkMulI
      _ -> Left (ScopeFailure ("unknown binary op " <> opName))
    pure (i, SomeExpr w (f xa xb))
build (RConv i opName _ tyS tyD) [ea] =
  withParsedWidth tyS $ \ws -> do
    es <- operandAs ea ws
    withParsedWidth tyD $ \w' -> do
      mk <- case opName of
        "extsi" -> Right mkExtSI
        "trunci" -> Right mkTruncI
        _ -> Left (ScopeFailure ("unknown conversion op " <> opName))
      e <- first render (withKnownWidth w' (mk es))
      pure (i, SomeExpr w' e)
build ln ops =
  Left
    ( ScopeFailure
        ( "malformed line %"
            <> T.pack (show (lineId ln))
            <> " with "
            <> T.pack (show (length ops))
            <> " operands"
        )
    )
